#include "bridge.h"

#include <engine/shared/config.h>
#include <game/client/gameclient.h>
#include <game/client/render.h>

#include <algorithm>
#include <cstring>
#include <string_view>

namespace tw
{
// 渐变与单色共用身体着色的冲突规则。保留一个高于所有 RGBA 值的标志。
static constexpr double GRADIENT_BODY = 4294967296.;

bool CBridge::LocalSkinName(const TwValue &Value, std::array<char, MAX_SKIN_LENGTH> &Name) const
{
	if(Value.type != TW_STRING || !Value.data || !Value.size || Value.size >= Name.size())
		return false;
	std::memcpy(Name.data(), Value.data, Value.size);
	Name[Value.size] = 0;
	return std::strlen(Name.data()) == Value.size && CSkin::IsValidName(Name.data()) &&
		(m_Game.m_GameInfo.m_AllowXSkins || !CSkins::IsSpecialSkin(Name.data()));
}

void CBridge::BeginWorld()
{
	m_ApplyCamera = false;
	m_WorldAspect = 0.f;
	m_CursorWorldScale = m_CursorHudScale = vec2(1.f, 1.f);
	m_OriginalCenter = m_Game.m_Camera.m_Center;
	m_WorldBasis = vec4(1.f, 0.f, 0.f, 1.f);
	if(!InWorld() || !m_Platform.Listening("camera.update"))
		return;
	auto &Camera = m_Game.m_Camera;
	SFrameCamera Frame;
	m_pCamera = &Frame;
	m_Platform.Emit("camera.update", {TwNumber(Camera.m_Center.x), TwNumber(Camera.m_Center.y), TwNumber(Camera.m_Zoom),
		TwBool(m_Game.m_Snap.m_SpecInfo.m_Active), TwNumber(m_FrameTime)}, &m_Context);
	m_pCamera = nullptr;
	const auto Target = Frame.m_Target.Resolve(m_Platform, {Camera.m_Center.x, Camera.m_Center.y});
	const auto Delta = Frame.m_Offset.Resolve(m_Platform, {0., 0.});
	const double Factor = Frame.m_Zoom.Resolve(m_Platform, 1.);
	m_WorldCenter = vec2(float(Target[0] + Delta[0]), float(Target[1] + Delta[1]));
	m_WorldZoom = Factor == 1. || !Camera.ZoomAllowed() ? Camera.m_Zoom : Camera.LimitZoom(Camera.m_Zoom * float(Factor));
	const auto Ratio = Frame.m_Aspect.Resolve(m_Platform, {0., 0.});
	m_WorldAspect = float(Ratio[0]);
	auto *pGraphics = m_Game.Graphics();
	const float Aspect = m_WorldAspect > 0.f ? m_WorldAspect : pGraphics->ScreenAspect();
	if(m_WorldAspect > 0.f)
	{
		// 复用原版可视范围的上限，不能只用宽高比相除，否则宽屏时准星会偏离画笔落点。
		vec2 Native, World;
		pGraphics->CalcScreenParams(pGraphics->ScreenAspect(), 1.f, &Native.x, &Native.y);
		pGraphics->CalcScreenParams(Aspect, 1.f, &World.x, &World.y);
		m_CursorHudScale = Native / World;
		if(Ratio[1] != 0.)
			m_CursorWorldScale = World / Native;
	}
	const float Roll = float(Frame.m_Roll.Resolve(m_Platform, 0.));
	if(Roll != 0.f)
	{
		const float C = std::cos(Roll), S = std::sin(Roll);
		// 将旋转后的可见区域限制在原来的地图裁剪范围内，避免边缘出现空洞。
		const float Scale = std::abs(C) + std::abs(S) * std::max(Aspect, 1.f / Aspect);
		m_WorldBasis = vec4(C, -S / Aspect, S * Aspect, C) * Scale;
	}
	m_ApplyCamera = m_WorldAspect > 0.f || Roll != 0.f || m_WorldCenter != Camera.m_Center || m_WorldZoom != Camera.m_Zoom;
}

vec2 CBridge::ProjectCursor(vec2 Position, vec2 Center) const
{
	// 仅移动准星的绘制位置。鼠标输入、瞄准向量和 HUD 尺寸继续用原版数据。
	if(m_WorldBasis == vec4(1.f, 0.f, 0.f, 1.f))
		return m_WorldAspect > 0.f ? Center + (Position - Center) * m_CursorWorldScale * m_CursorHudScale : Position;
	const vec2 Delta = (Position - m_WorldCenter) * m_CursorWorldScale;
	const float Aspect = m_WorldAspect > 0.f ? m_WorldAspect : m_Game.Graphics()->ScreenAspect();
	const float C = m_WorldBasis.x, S = m_WorldBasis.z / Aspect;
	return Center + vec2(C * Delta.x - S * Delta.y, S * Delta.x + C * Delta.y) * m_CursorHudScale;
}

float CBridge::PausedOpacity(int Id) const
{
	if(!m_ApplyingLook || Id < 0 || Id >= MAX_CLIENTS || !m_aLooks[Id].m_Used)
		return 1.f;
	return float(m_aLooks[Id].m_aValues[PAUSED_OPACITY].Resolve(m_Platform, 1.));
}

void CBridge::PrepareLooks()
{
	m_OutlineMasks.Reclaim(m_Game.Graphics());
	m_ApplyingLook = false;
	if(!InWorld() || !m_Platform.Listening("render.players"))
		return;
	for(auto &Look : m_aLooks)
	{
		if(!Look.m_Used)
			continue;
		for(auto &Property : Look.m_aValues)
			Property.Clear();
		Look.m_LocalSkin.Clear();
		Look.m_Contour.Clear();
		Look.m_Gradient.Clear();
		Look.m_Used = false;
	}
	m_ChangingLook = true;
	m_Platform.Emit("render.players", {}, &m_Context);
	m_ChangingLook = false;
	m_ApplyingLook = true;
}

CBridge::SLook CBridge::ApplyLook(int Id, CTeeRenderInfo &Info, float &Alpha)
{
	SLook Result;
	if(!m_ApplyingLook || Id < 0 || Id >= MAX_CLIENTS || !m_aLooks[Id].m_Used)
		return Result;
	const auto Get = [&](EProperty Prop, double Default = -1.) { return m_aLooks[Id].m_aValues[Prop].Resolve(m_Platform, Default); };
	const int Skin = int(Get(SKIN));
	// 只缓存本帧的名称。原版异步装载完成前和资源回收之后都使用原皮肤。
	if(Skin == MAX_CLIENTS)
	{
		const auto Name = m_aLooks[Id].m_LocalSkin.Resolve(m_Platform, {});
		if(Name.front())
		{
			if(const auto *pSkin = m_Game.m_Skins.RequestLocalSkin(Name.data()))
				Info.Apply(pSkin);
		}
	}
	else if(Skin >= 0 && Skin < MAX_CLIENTS && m_Game.m_aClients[Skin].m_Active && m_Game.m_aClients[Skin].m_pSkinInfo)
	{
		const int Flags = Info.m_TeeRenderFlags;
		const bool Jump = Info.m_GotAirJump;
		Info = m_Game.m_aClients[Skin].m_RenderInfo;
		Info.m_TeeRenderFlags = Flags;
		Info.m_GotAirJump = Jump;
	}
	const auto Tint = [&](int Part, ColorRGBA TintColor) {
		auto &Sixup = Info.m_aSixup[g_Config.m_ClDummy];
		Sixup.m_aUseCustomColors[Part] = true;
		Sixup.m_aColors[Part] = TintColor;
		Info.m_CustomColoredSkin = true;
	};
	const auto &Style = m_aLooks[Id];
	auto &Paint = Result.m_Paint;
	Paint.m_Eyes = float(Get(EYES, 1.));
	Paint.m_FlipBody = Get(FLIP_BODY, 0.) == 1.;
	const auto Edge = Style.m_Contour.Resolve(m_Platform, {});
	if(Edge[3] > 0.)
	{
		const auto &Sixup = Info.m_aSixup[g_Config.m_ClDummy];
		const bool Seven = Sixup.PartTexture(protocol7::SKINPART_BODY).IsValid();
		Paint.m_BodyMask = m_OutlineMasks.Use(m_Game.Graphics(), Seven ? Sixup.m_aOriginalTextures[protocol7::SKINPART_BODY] : Info.m_OriginalRenderSkin.m_Body);
		Paint.m_FeetMask = m_OutlineMasks.Use(m_Game.Graphics(), Seven ? Sixup.m_aOriginalTextures[protocol7::SKINPART_FEET] : Info.m_OriginalRenderSkin.m_Feet);
		Paint.m_Width = float(Edge[3]);
		Paint.m_Edge = {Color(Edge[0]), Color(Edge[1]), float(Edge[2])};
	}
	double Body = Get(BODY);
	if(Body == GRADIENT_BODY)
	{
		const auto Shade = Style.m_Gradient.Resolve(m_Platform, {-1., -1., 0.});
		Paint.m_Colored = Shade[0] >= 0.;
		if(Paint.m_Colored)
			Paint.m_Body = {Color(Shade[0]), Color(Shade[1]), float(Shade[2])};
		Body = Paint.m_Colored ? 4294967295. : -1.;
	}
	if(Body >= 0.)
	{
		Info.m_ColorBody = Color(Body);
		Tint(protocol7::SKINPART_BODY, Info.m_ColorBody);
		Tint(protocol7::SKINPART_HANDS, Info.m_ColorBody);
	}
	if(const double Feet = Get(FEET); Feet >= 0.)
	{
		Info.m_ColorFeet = Color(Feet);
		Tint(protocol7::SKINPART_FEET, Info.m_ColorFeet);
	}
	Info.m_Size = float(Get(SIZE, 64.));
	Alpha *= float(Get(OPACITY, 1.));
	Result.m_Hook = Color(Get(HOOK, 4294967295.));
	Result.m_Weapon = Color(Get(WEAPON, 4294967295.));
	Result.m_Rotation = float(Get(ROTATION, 0.));
	Result.m_Offset = vec2(float(Get(OFFSET_X, 0.)), float(Get(OFFSET_Y, 0.)));
	Result.m_Scale = vec2(float(Get(SCALE_X, 1.)), float(Get(SCALE_Y, 1.)));
	if(Get(FLAKES) == 0.)
		Info.m_TeeRenderFlags &= ~TEE_EFFECT_FROZEN;
	if(Get(SPARKLE) == 0.)
		Info.m_TeeRenderFlags &= ~TEE_EFFECT_SPARKLE;
	Result.m_Emote = int(Get(EMOTE));
	Result.m_Sprite = int(Get(SPRITE));
	Result.m_Emoticon = Get(EMOTICON) != 0.;
	Result.m_Muzzle = Get(MUZZLE) != 0.;
	const int Visible = int(Get(VISIBLE_WEAPON));
	if(Visible == 0)
		Info.m_TeeRenderFlags |= TEE_NO_WEAPON;
	else if(Visible == 1)
		Info.m_TeeRenderFlags &= ~TEE_NO_WEAPON;
	return Result;
}

void CBridge::RegisterView()
{
	m_Platform.Event("world.after_background", "", "", "World after background map layers and before trails, pickups and players.");
	m_Platform.Event("world.after_foreground", "", "", "World above foreground tiles, before explosions and name plates.");
	m_Platform.Event("camera.update", "number,number,number,bool,number", "camera.control", "Base center x/y, zoom, spectating, delta seconds. Changes affect only this frame's world drawing.");
	m_Platform.Register("camera.pan", "number,number->bool", "camera.control", "Offset the rendered view in world units (-2048..2048 on each axis) during camera.update.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pCamera;
		const auto *p = pCall->args;
		return TwBool(pFrame && Fits(p[0].number, 2048.) && Fits(p[1].number, 2048.) &&
			pFrame->m_Offset.Set(pCall->caller, {p[0].number, p[1].number}));
	}, this);
	m_Platform.Register("camera.center", "number,number->bool", "camera.control", "Set base view center in world coordinates during camera.update. Does not request distant snapshots.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pCamera;
		const auto *p = pCall->args;
		return TwBool(pFrame && Fits(p[0].number) && Fits(p[1].number) &&
			pFrame->m_Target.Set(pCall->caller, {p[0].number, p[1].number}));
	}, this);
	m_Platform.Register("camera.aspect", "number,bool->bool", "camera.control", "During camera.update, set the world aspect ratio (1..10), optionally preserve native cursor travel. Never resizes the window or stretches HUD.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Ratio = pCall->args[0].number;
		return TwBool(Self.m_pCamera && Ratio >= 1. && Ratio <= 10. &&
			Self.m_pCamera->m_Aspect.Set(pCall->caller, {Ratio, pCall->args[1].number != 0. ? 1. : 0.}));
	}, this);
	m_Platform.Register("camera.roll", "number->bool", "camera.control", "Clockwise world tilt in radians, up to 30 degrees, during camera.update. Crops to cover the viewport. Does not change input.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pCamera;
		const double Angle = pCall->args[0].number;
		return TwBool(pFrame && std::abs(Angle) <= 0.5235987755982989 && pFrame->m_Roll.Set(pCall->caller, Angle));
	}, this);
	m_Platform.Register("camera.zoom", "number->bool", "camera.control", "World scale multiplier (0.25..4) during camera.update, only if DDNet allows zoom. Larger shows more.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Factor = pCall->args[0].number;
		return TwBool(Self.m_pCamera && Factor >= .25 && Factor <= 4. && Self.m_Game.m_Camera.ZoomAllowed() &&
			Self.m_pCamera->m_Zoom.Set(pCall->caller, Factor));
	}, this);
	m_Platform.Register("world.paused", "->numbers", "", "Paused tee positions provided by the snapshot: rows of ID, world x, y. Excludes race ghosts.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		size_t Count = 0;
		if(Self.InWorld())
		{
			for(int Id = 0; Id < MAX_CLIENTS; ++Id)
			{
				const auto &Player = Self.m_Game.m_aClients[Id];
				if(!Player.m_SpecCharPresent || !Player.m_Active || Player.ClientId() != Id)
					continue;
				Self.m_aResult[Count++] = Id;
				Self.m_aResult[Count++] = Player.m_SpecChar.x;
				Self.m_aResult[Count++] = Player.m_SpecChar.y;
			}
		}
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("world.expression", "number->number", "", "Snapshot eye expression 0..5, -1 if the character is unavailable.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		if(!Self.InWorld() || !Index(Id, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_aCharacters[int(Id)].m_Active)
			return TwNumber(-1.);
		return TwNumber(Self.m_Game.m_Snap.m_aCharacters[int(Id)].m_Cur.m_Emote);
	}, this);
	m_Platform.Register("world.colors", "number->numbers", "", "Loaded player skin body and feet colors (RGBA), custom color flag. Does not load assets.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		if(!Self.InWorld() || !Index(Id, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_apPlayerInfos[int(Id)])
			return Self.Values({});
		const auto &Info = Self.m_Game.m_aClients[int(Id)].m_RenderInfo;
		const auto &Sixup = Info.m_aSixup[g_Config.m_ClDummy];
		const bool Use7 = Sixup.PartTexture(protocol7::SKINPART_BODY).IsValid();
		const auto Pack = [](ColorRGBA Color) { return double((Color.Pack(false) << 8) | 255u); };
		if(Use7)
			return Self.Values({Pack(Sixup.m_aColors[protocol7::SKINPART_BODY]), Pack(Sixup.m_aColors[protocol7::SKINPART_FEET]),
				double(Sixup.m_aUseCustomColors[protocol7::SKINPART_BODY])});
		return Self.Values({Pack(Info.m_ColorBody), Pack(Info.m_ColorFeet), double(Info.m_CustomColoredSkin)});
	}, this);
	m_Platform.Register("world.held", "number->numbers", "game.input", "Fire and hook held during play, from your controls or a recent server-supplied teammate pre-input. Empty when unknown.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Value = pCall->args[0].number;
		if(!Self.Playing() || !Index(Value, MAX_CLIENTS))
			return Self.Values({});
		const int Id = int(Value), Conn = g_Config.m_ClDummy;
		auto &Game = Self.m_Game;
		if(!Game.m_Snap.m_aCharacters[Id].m_Active || Game.IsOtherTeam(Id))
			return Self.Values({});
		if(Id == Game.m_aLocalIds[Conn])
		{
			const auto &Input = Game.m_Controls.m_aInputData[Conn];
			return Self.Values({double(Input.m_Fire & 1), double(Input.m_Hook != 0)});
		}
		if(Game.Client()->DummyConnected() && Id == Game.m_aLocalIds[!Conn])
			return Self.Values({double(Game.m_DummyInput.m_Fire & 1), double(Game.m_DummyInput.m_Hook != 0)});
		const int Pred = Game.Client()->PredGameTick(Conn);
		for(int Tick = Pred; Tick > 0 && Tick > Pred - 6; --Tick)
		{
			const auto &Input = Game.m_aClients[Id].m_aPreInputs[Tick % 200];
			if(Input.m_IntendedTick == Tick && Input.m_Owner == Id)
				return Self.Values({double(Input.m_Fire & 1), double(Input.m_Hook != 0)});
		}
		return Self.Values({});
	}, this);
	m_Platform.Register("game.skin", "number->string", "", "Skin name from a visible 0.6 player profile. Empty for 0.7 or absent profiles.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || Self.m_Game.Client()->IsSixup() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return TwString("");
		const auto &Client = Self.m_Game.m_aClients[int(pCall->args[0].number)];
		return TwString(Client.m_Active ? Client.m_aSkinName : "");
	}, this);
	m_Platform.Register("render.preferred_skin", "number->bool", "assets.skin", "During render.players request the chosen local 0.6 skin on main (0) or dummy (1) while waiting for the server. Does not return a skin name or send changes.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_ChangingLook || Self.m_Game.Client()->State() != IClient::STATE_ONLINE ||
			Self.m_Game.Client()->IsSixup() || !Index(pCall->args[0].number, NUM_DUMMIES))
			return TwBool(false);
		const int Conn = int(pCall->args[0].number);
		const int Id = Self.m_Game.m_aLocalIds[Conn];
		if(!Index(Id, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_aCharacters[Id].m_Active)
			return TwBool(false);
		const char *pName = Conn ? g_Config.m_ClDummySkin : g_Config.m_ClPlayerSkin;
		std::array<char, MAX_SKIN_LENGTH> Name{};
		if(std::strcmp(pName, Self.m_Game.m_aClients[Id].m_aSkinName) == 0 || !Self.LocalSkinName(TwString(pName), Name))
			return TwBool(false);
		auto &Look = Self.m_aLooks[Id];
		Look.m_Used = true;
		return TwBool(Look.m_aValues[SKIN].Set(pCall->caller, MAX_CLIENTS) && Look.m_LocalSkin.Set(pCall->caller, Name));
	}, this);
	m_Platform.Register("render.local_skin", "number,string->bool", "assets.skin", "During render.players: request an indexed local 0.6 skin by name. No downloads, paths or asset enumeration. True means request accepted, not asset available.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_ChangingLook || Self.m_Game.Client()->IsSixup() || !Index(p[0].number, MAX_CLIENTS))
			return TwBool(false);
		const int Id = int(p[0].number);
		if(!Self.m_Game.m_Snap.m_aCharacters[Id].m_Active)
			return TwBool(false);
		std::array<char, MAX_SKIN_LENGTH> Name{};
		if(!Self.LocalSkinName(p[1], Name))
			return TwBool(false);
		auto &Look = Self.m_aLooks[Id];
		Look.m_Used = true;
		return TwBool(Look.m_aValues[SKIN].Set(pCall->caller, MAX_CLIENTS) &&
			Look.m_LocalSkin.Set(pCall->caller, Name));
	}, this);
	m_Platform.Event("render.players", "", "render.style", "Prepare visual overrides for the main world only. No drawing, snapshots or settings are changed.");
	m_Platform.Register("render.gradient", "number,number,number,number->bool", "render.style", "During render.players: ID, from/to RGBA, angle in radians. Uses body skin, conflicts with render.set body.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_ChangingLook || !Index(p[0].number, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_aCharacters[int(p[0].number)].m_Active ||
			!ValidColor(p[1].number) || !ValidColor(p[2].number) || !Fits(p[3].number, 1000))
			return TwBool(false);
		auto &Style = Self.m_aLooks[int(p[0].number)];
		Style.m_Used = true;
		return TwBool(Style.m_aValues[BODY].Set(pCall->caller, GRADIENT_BODY) &&
			Style.m_Gradient.Set(pCall->caller, {p[1].number, p[2].number, p[3].number}));
	}, this);
	m_Platform.Register("render.outline", "number,number,number,number,number->bool", "render.style", "During render.players: ID, from/to RGBA, angle in radians, width in world units (0..12). Uses animated body and feet.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_ChangingLook || !Index(p[0].number, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_aCharacters[int(p[0].number)].m_Active ||
			!ValidColor(p[1].number) || !ValidColor(p[2].number) || !Fits(p[3].number, 1000) || !(p[4].number >= 0. && p[4].number <= 12.))
			return TwBool(false);
		auto &Style = Self.m_aLooks[int(p[0].number)];
		Style.m_Used = true;
		return TwBool(Style.m_Contour.Set(pCall->caller, {p[1].number, p[2].number, p[3].number, p[4].number}));
	}, this);
	m_Platform.Register("render.set", "number,string,number->bool", "render.style", "During render.players: ID, field, value. body/feet/hook/weapon RGBA, size 8..160, opacity or paused_opacity 0..1, rotation (radians), weapon_x/y (-128..128), skin (loaded player ID), emote or sprite (0..5), visible_weapon or flip_body (0/1), scale_x/y (0.4..2), eyes (0.05..1.5), flakes, sparkle, muzzle and emoticon (0 hides). Conflicts keep original.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_ChangingLook || !Index(p[0].number, MAX_CLIENTS) || !p[1].data || p[1].size > 32)
			return TwBool(false);
		const int Id = int(p[0].number);
		constexpr std::string_view s_aFields[]{"body", "feet", "size", "opacity", "hook", "weapon", "rotation", "weapon_x", "weapon_y", "skin", "emote", "visible_weapon", "sprite", "scale_x", "scale_y", "flakes", "sparkle", "emoticon", "muzzle", "eyes", "paused_opacity", "flip_body"};
		static_assert(std::size(s_aFields) == PROPERTY_COUNT);
		const std::string_view Key(static_cast<const char *>(p[1].data), p[1].size);
		const auto *pWord = std::find(std::begin(s_aFields), std::end(s_aFields), Key);
		if(pWord == std::end(s_aFields))
			return TwBool(false);
		const auto Field = EProperty(pWord - s_aFields);
		if(Field == PAUSED_OPACITY ? !Self.m_Game.m_aClients[Id].m_SpecCharPresent : !Self.m_Game.m_Snap.m_aCharacters[Id].m_Active)
			return TwBool(false);
		const double Value = p[2].number;
		bool Valid = false;
		switch(Field)
		{
		case BODY:
		case FEET:
		case WEAPON:
		case HOOK: Valid = ValidColor(Value); break;
		case SIZE: Valid = Value >= 8 && Value <= 160; break;
		case EYES: Valid = Value >= .05 && Value <= 1.5; break;
		case PAUSED_OPACITY:
		case OPACITY: Valid = Value >= 0 && Value <= 1; break;
		case SCALE_X:
		case SCALE_Y: Valid = Value >= .4 && Value <= 2.; break;
		case MUZZLE:
		case EMOTICON:
		case FLAKES:
		case SPARKLE: Valid = Value == 0.; break;
		case OFFSET_X:
		case OFFSET_Y: Valid = Fits(Value, 128); break;
		case ROTATION: Valid = Fits(Value, 1000); break;
		case SKIN: Valid = Index(Value, MAX_CLIENTS) && Self.m_Game.m_Snap.m_apPlayerInfos[int(Value)] != nullptr; break;
		case EMOTE: Valid = Index(Value, NUM_EMOTES); break;
		case SPRITE: Valid = Index(Value, NUM_WEAPONS); break;
		case FLIP_BODY:
		case VISIBLE_WEAPON: Valid = Index(Value, 2); break;
		case PROPERTY_COUNT: break;
		}
		if(!Valid)
			return TwBool(false);
		Self.m_aLooks[Id].m_Used = true;
		return TwBool(Self.m_aLooks[Id].m_aValues[Field].Set(pCall->caller, Value));
	}, this);
}
}
