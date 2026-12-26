#include "bridge.h"

#include <base/color.h>
#include <base/str.h>

#include <engine/graphics.h>
#include <engine/shared/config.h>
#include <engine/textrender.h>

#include <generated/client_data.h>
#include <generated/client_data7.h>

#include <game/client/gameclient.h>
#include <game/client/render.h>

#include <algorithm>
#include <cstring>

namespace tw
{
bool CBridge::ValidColor(double Value)
{
	return Value >= 0.0 && Value <= 4294967295.0 && std::trunc(Value) == Value;
}

ColorRGBA CBridge::Color(double Value)
{
	const auto Rgba = static_cast<uint32_t>(Value);
	return ColorRGBA((Rgba >> 8) | (Rgba << 24), true);
}

// 子视口只在创建者的单次绘制命令内生效，脚本忘记复位、抛错或嵌套调用
// 其他 Mod 的服务都不会把裁剪和投影传到别的绘制命令。
CBridge::CCanvas::CCanvas(CBridge &Bridge, const char *pOwner)
{
	// 设置面板内的第三方绘制服务也继承宿主裁剪。重置子视口不能画到权限或导航区域。
	const auto &Local = Bridge.m_View;
	const bool HasView = pOwner && Local.m_pOwner && std::strcmp(pOwner, Local.m_pOwner) == 0;
	const auto &View = HasView ? Local : Bridge.m_Panel;
	if(!View.m_pOwner)
		return;
	m_pGraphics = Bridge.m_Game.Graphics();
	m_Original = m_pGraphics->GetScreen();
	const auto &Window = View.m_Window;
	const float ScaleX = m_pGraphics->ScreenWidth() / m_Original.Width();
	const float ScaleY = m_pGraphics->ScreenHeight() / m_Original.Height();
	const vec2 ClipTL = Window.m_TopLeft - m_Original.m_TopLeft;
	const int Left = int(std::floor(ClipTL.x * ScaleX));
	const int Top = int(std::floor(ClipTL.y * ScaleY));
	const int Right = int(std::ceil((ClipTL.x + Window.Width()) * ScaleX));
	const int Bottom = int(std::ceil((ClipTL.y + Window.Height()) * ScaleY));
	m_pGraphics->ClipEnable(Left, Top, Right - Left, Bottom - Top);
	const float X = View.m_World.Width() / Window.Width();
	const float Y = View.m_World.Height() / Window.Height();
	m_pGraphics->MapScreen(CScreenRect(View.m_World.m_TopLeft.x - ClipTL.x * X, View.m_World.m_TopLeft.y - ClipTL.y * Y,
		m_Original.Width() * X, m_Original.Height() * Y));
}

CBridge::CCanvas::~CCanvas()
{
	if(m_pGraphics)
	{
		m_pGraphics->ClipDisable();
		m_pGraphics->MapScreen(m_Original);
	}
}

namespace
{
bool CopyText(const TwValue &Value, char (&aText)[1025])
{
	if(Value.size >= sizeof(aText) || (Value.size && !Value.data))
		return false;
	if(Value.size)
		std::memcpy(aText, Value.data, Value.size);
	aText[Value.size] = '\0';
	return std::strlen(aText) == Value.size && str_utf8_check(aText);
}
}

void CBridge::RegisterDraw()
{
	m_Platform.Event("settings.draw", "number,number,number,number,bool,bool", "", "Only for the opened mod panel: width, height, mouse x,y (-1 outside), left click, left held. Drawing clipped to panel.");
	m_Platform.Event("world.before_players", "", "", "World space behind players and above items.");
	m_Platform.Event("world.after_players", "", "", "World space after players, before the foreground.");
	m_Platform.Event("world.after_names", "", "", "World space after nameplates.");
	m_Platform.Event("hud.draw", "number,number", "", "HUD width, height after the selected HUD. Height is 300.");
	m_Platform.Event("hud.replace", "number,number", "", "Selected HUD only: width, height. Return true to replace.");
	m_Platform.Event("scoreboard.replace", "number,number", "", "Selected scoreboard while open: width, height. Return true to replace.");
	m_Platform.Event("overlay.draw", "number,number", "", "Width, height above menus and below console, including offline.");

	m_Platform.Register("draw.viewport", "number,number,number,number,number,number,number->nil", "", "Clip to canvas x, y, w, h and center on world x, y at scale (canvas units per world unit). Local to this mod and phase.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_Drawing || !pCall->caller)
			return TwError("draw.viewport requires a drawing event");
		for(int i = 0; i < 7; ++i)
			if(!Fits(p[i].number))
				return TwError("invalid viewport coordinates");
		const auto Base = Self.m_Panel.m_pOwner ? Self.m_Panel.m_World : Self.m_Game.Graphics()->GetScreen();
		const CScreenRect Window(float(p[0].number), float(p[1].number), float(p[2].number), float(p[3].number));
		const float Scale = float(p[6].number);
		if(!(Window.Width() > 0 && Window.Height() > 0 && Scale >= 1.f / 256 && Scale <= 16 &&
			Base.Inside(Window.m_TopLeft) && Base.Inside(Window.m_BottomRight)))
			return TwError("viewport must fit inside the base canvas; scale range 1/256..16");
		const vec2 Center(float(p[4].number), float(p[5].number));
		const auto Half = Window.Size() / (2 * Scale);
		const CScreenRect World(Center - Half, Center + Half);
		if(!(World.Width() > 0 && World.Height() > 0))
			return TwError("viewport too small");
		const auto Target = Self.m_Panel.m_pOwner ? Window.Move(Self.m_Panel.m_Window.m_TopLeft) : Window;
		Self.m_View = {pCall->caller, Target, World};
		return TwNil();
	}, this);
	m_Platform.Register("draw.reset_view", "->nil", "", "Restore this mod's original canvas.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Drawing)
			return TwError("draw.reset_view requires a drawing event");
		if(Self.m_View.m_pOwner && pCall->caller && std::strcmp(Self.m_View.m_pOwner, pCall->caller) == 0)
			Self.m_View.m_pOwner = nullptr;
		return TwNil();
	}, this);
	m_Platform.Register("draw.view", "->numbers", "", "Active canvas bounds: left, top, width, height.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Drawing)
			return TwError("draw.view requires a drawing event");
		const bool Local = Self.m_View.m_pOwner && pCall->caller && std::strcmp(Self.m_View.m_pOwner, pCall->caller) == 0;
		const auto Screen = Local ? Self.m_View.m_World :
			Self.m_Panel.m_pOwner ? Self.m_Panel.m_World : Self.m_Game.Graphics()->GetScreen();
		return Self.Values({Screen.m_TopLeft.x, Screen.m_TopLeft.y, Screen.Width(), Screen.Height()});
	}, this);
	m_Platform.Register("draw.rect", "number,number,number,number,number,number->nil", "", "Top-left x, y, width, height, 0xRRGGBBAA, corner radius.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_Drawing || !Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number) || !Fits(p[3].number) || !ValidColor(p[4].number) || !Fits(p[5].number))
			return TwError("invalid draw.rect or outside drawing event");
		if(p[2].number <= 0 || p[3].number <= 0)
			return TwNil();
		const double Radius = std::clamp(p[5].number, 0., 0.5 * std::min(p[2].number, p[3].number));
		CCanvas Canvas(Self, pCall->caller);
		Self.m_Game.Graphics()->DrawRect(float(p[0].number), float(p[1].number), float(p[2].number), float(p[3].number), Color(p[4].number), IGraphics::CORNER_ALL, float(Radius));
		return TwNil();
	}, this);
	m_Platform.Register("draw.line", "number,number,number,number,number->nil", "", "x1, y1, x2, y2, 0xRRGGBBAA.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_Drawing || !Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number) || !Fits(p[3].number) || !ValidColor(p[4].number))
			return TwError("invalid draw.line or outside drawing event");
		auto *pGraphics = Self.m_Game.Graphics();
		const IGraphics::CLineItem Line(float(p[0].number), float(p[1].number), float(p[2].number), float(p[3].number));
		CCanvas Canvas(Self, pCall->caller);
		pGraphics->TextureClear();
		pGraphics->LinesBegin();
		pGraphics->SetColor(Color(p[4].number));
		pGraphics->LinesDraw(&Line, 1);
		pGraphics->LinesEnd();
		return TwNil();
	}, this);
	m_Platform.Register("draw.text", "number,number,number,string,number->nil", "", "x, y, font size, UTF-8 text up to 1024 bytes, 0xRRGGBBAA.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		char aText[1025];
		if(!Self.m_Drawing || !Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number, 128.) || p[2].number < 1. || !ValidColor(p[4].number) || !CopyText(p[3], aText))
			return TwError("invalid draw.text or outside drawing event");
		auto *pText = Self.m_Game.TextRender();
		CCanvas Canvas(Self, pCall->caller);
		pText->TextColor(Color(p[4].number));
		pText->Text(float(p[0].number), float(p[1].number), float(p[2].number), aText);
		return TwNil();
	}, this);
	m_Platform.Register("draw.measure", "number,string->numbers", "", "Font size, UTF-8 text -> width, height in active canvas units.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		char aText[1025];
		if(!Self.m_Drawing || !Fits(p[0].number, 128.) || p[0].number < 1. || !CopyText(p[1], aText))
			return TwError("invalid draw.measure or outside drawing event");
		CCanvas Canvas(Self, pCall->caller);
		const auto Bounds = Self.m_Game.TextRender()->TextBoundingBox(float(p[0].number), aText);
		return Self.Values({Bounds.m_W, Bounds.m_H});
	}, this);
	m_Platform.Register("draw.icon", "number,number,number,number,number,number,number,number->bool", "", "Existing game sprites in a world pass: kind (0 weapon, 1 emoticon, 2 weapon cursor), sprite index, x/y, width, height (negative flips), rotation, RGBA. No texture handles or file access.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_Drawing || Self.m_ScreenDraw || Self.m_Panel.m_pOwner || !Self.InWorld() ||
			!Index(p[0].number, 3) || !Index(p[1].number, p[0].number == 1 ? NUM_EMOTICONS : NUM_WEAPONS) ||
			!Fits(p[2].number) || !Fits(p[3].number) || p[4].number <= 0 || !Fits(p[4].number, 512.) ||
			!Fits(p[5].number, 512.) || !Fits(p[6].number, 10000.) || !ValidColor(p[7].number))
			return TwBool(false);
		auto &Game = Self.m_Game;
		const int Sprite = int(p[1].number);
		const auto Texture = p[0].number == 0 ? Game.m_GameSkin.m_aSpriteWeapons[Sprite] :
			p[0].number == 1 ? Game.m_EmoticonsSkin.m_aSpriteEmoticons[Sprite] : Game.m_GameSkin.m_aSpriteWeaponCursors[Sprite];
		if(!Texture.IsValid())
			return TwBool(false);
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Game.Graphics();
		pGraphics->TextureSet(Texture);
		pGraphics->QuadsBegin();
		pGraphics->QuadsSetRotation(float(p[6].number));
		pGraphics->SetColor(Color(p[7].number));
		pGraphics->QuadsSetSubset(0.f, p[5].number < 0 ? 1.f : 0.f, 1.f, p[5].number < 0 ? 0.f : 1.f);
		IGraphics::CQuadItem Item{float(p[2].number), float(p[3].number), float(std::abs(p[4].number)), float(std::abs(p[5].number))};
		pGraphics->QuadsDraw(&Item, 1);
		pGraphics->QuadsEnd();
		pGraphics->TextureClear();
		return TwBool(true);
	}, this);
	m_Platform.Register("draw.skin_mesh", "number,number,number,numbers->bool", "", "World only. Player ID, layer (0 body, 1 feet, 2 body outline, 3 feet outline), opacity, up to 256 perimeter quads of x, y, u, v. Normalized UVs. Uses the loaded skin without exposing its texture.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		const auto &Batch = p[3];
		if(!Self.m_Drawing || Self.m_ScreenDraw || Self.m_Panel.m_pOwner || !Self.InWorld() ||
			!Index(p[0].number, MAX_CLIENTS) || !Index(p[1].number, 4) || !(p[2].number >= 0 && p[2].number <= 1) ||
			!Batch.size || Batch.size > 256 * 16 || Batch.size % 16 || !Batch.data)
			return TwBool(false);
		const auto &Client = Self.m_Game.m_aClients[int(p[0].number)];
		if(!Client.m_Active || !Client.m_pSkinInfo)
			return TwBool(false);
		const auto *pVerts = static_cast<const double *>(Batch.data);
		for(size_t i = 0; i < Batch.size; i += 4)
			if(!Fits(pVerts[i]) || !Fits(pVerts[i + 1]) || !(pVerts[i + 2] >= 0 && pVerts[i + 2] <= 1) || !(pVerts[i + 3] >= 0 && pVerts[i + 3] <= 1))
				return TwBool(false);

		const auto &Info = Client.m_RenderInfo;
		const auto &Sixup = Info.m_aSixup[g_Config.m_ClDummy];
		const bool Feet = (int(p[1].number) & 1) != 0, Outline = p[1].number >= 2.;
		const auto &Skin = Info.m_CustomColoredSkin ? Info.m_ColorableRenderSkin : Info.m_OriginalRenderSkin;
		auto Texture = Feet ? (Outline ? Skin.m_FeetOutline : Skin.m_Feet) : (Outline ? Skin.m_BodyOutline : Skin.m_Body);
		ColorRGBA Tint = Feet ? Info.m_ColorFeet : Info.m_ColorBody;
		vec2 Origin(0.f, 0.f), Span(1.f, 1.f);
		if(Sixup.PartTexture(protocol7::SKINPART_BODY).IsValid())
		{
			// 0.7 的描边与填充共用图集。只允许采样选定部件，边界与原版 SelectSprite7 一致。
			const int Part = Feet ? protocol7::SKINPART_FEET : protocol7::SKINPART_BODY;
			Texture = Sixup.PartTexture(Part);
			Tint = Outline ? ColorRGBA(1.f, 1.f, 1.f, 1.f) : Sixup.m_aColors[Part];
			const int Sprite = Feet ? (Outline ? client_data7::SPRITE_TEE_FOOT_OUTLINE : client_data7::SPRITE_TEE_FOOT) :
				(Outline ? client_data7::SPRITE_TEE_BODY_OUTLINE : client_data7::SPRITE_TEE_BODY);
			const auto &Region = client_data7::g_pData->m_aSprites[Sprite];
			const float Cols = float(Region.m_pSet->m_Gridx), Rows = float(Region.m_pSet->m_Gridy);
			Origin = vec2((Region.m_X + .5f / 32.f) / Cols, (Region.m_Y + .5f / 32.f) / Rows);
			Span = vec2((Region.m_W - 1.f / 32.f) / Cols, (Region.m_H - 1.f / 32.f) / Rows);
		}
		if(!Texture.IsValid())
			return TwBool(false);
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		pGraphics->TextureSet(Texture);
		pGraphics->QuadsBegin();
		pGraphics->SetColor(Tint.WithAlpha(Tint.a * float(p[2].number)));
		for(size_t i = 0; i < Batch.size; i += 16)
		{
			const auto *q = pVerts + i;
			const auto U = [&](int j) { return Origin.x + Span.x * float(q[4 * j + 2]); };
			const auto V = [&](int j) { return Origin.y + Span.y * float(q[4 * j + 3]); };
			pGraphics->QuadsSetSubsetFree(U(0), V(0), U(1), V(1), U(3), V(3), U(2), V(2));
			const IGraphics::CFreeformItem Item{float(q[0]), float(q[1]), float(q[4]), float(q[5]), float(q[12]), float(q[13]), float(q[8]), float(q[9])};
			pGraphics->QuadsDrawFreeform(&Item, 1);
		}
		pGraphics->QuadsEnd();
		return TwBool(true);
	}, this);
	m_Platform.Register("draw.mesh", "numbers->nil", "", "Batch of up to 512 gradient quads. Each has four consecutive (x, y, 0xRRGGBBAA) vertices in perimeter order, split across the first and third. Repeat the last vertex for a triangle.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Batch = pCall->args[0];
		if(!Self.m_Drawing || Batch.size > 512 * 12 || Batch.size % 12 || (Batch.size && !Batch.data))
			return TwError("invalid draw.mesh batch or outside drawing event");
		if(!Batch.size)
			return TwNil();
		const auto *p = static_cast<const double *>(Batch.data);
		for(size_t i = 0; i < Batch.size; i += 3)
			if(!Fits(p[i]) || !Fits(p[i + 1]) || !ValidColor(p[i + 2]))
				return TwError("invalid draw.mesh vertex");
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		pGraphics->TextureClear();
		pGraphics->QuadsBegin();
		for(size_t i = 0; i < Batch.size; i += 12)
		{
			// Freeform 的顶点索引为 0、1、3、2。SetColor4 也交换最后两个内部槽位。
			const auto *q = p + i;
			const IGraphics::CFreeformItem Item{float(q[0]), float(q[1]), float(q[3]), float(q[4]), float(q[9]), float(q[10]), float(q[6]), float(q[7])};
			pGraphics->SetColor4(Color(q[2]), Color(q[5]), Color(q[8]), Color(q[11]));
			pGraphics->QuadsDrawFreeform(&Item, 1);
		}
		pGraphics->QuadsEnd();
		return TwNil();
	}, this);
	m_Platform.Register("draw.sprites", "numbers->nil", "", "Up to 1024 colored quads: flat array of center x, y, width, height, radians, 0xRRGGBBAA.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Batch = pCall->args[0];
		if(!Self.m_Drawing || !ValidSprites(Batch))
			return TwError("invalid draw.sprites batch or outside drawing event");
		if(Batch.size == 0)
			return TwNil();
		const auto *p = static_cast<const double *>(Batch.data);
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		pGraphics->TextureClear();
		pGraphics->QuadsBegin();
		for(size_t i = 0; i < Batch.size; i += 6)
		{
			IGraphics::CQuadItem Item{float(p[i]), float(p[i + 1]), float(p[i + 2]), float(p[i + 3])};
			pGraphics->QuadsSetRotation(float(p[i + 4]));
			pGraphics->SetColor(Color(p[i + 5]));
			pGraphics->QuadsDraw(&Item, 1);
		}
		pGraphics->QuadsEnd();
		return TwNil();
	}, this);
}
}
