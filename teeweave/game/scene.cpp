#include "bridge.h"

#include <base/color.h>
#include <engine/shared/config.h>
#include <engine/shared/snapshot.h>
#include <engine/textrender.h>
#include <game/client/gameclient.h>
#include <game/client/laser_data.h>
#include <game/client/pickup_data.h>
#include <game/client/projectile_data.h>

#include <algorithm>

namespace tw
{
namespace
{
// 用内框的四块圆弧遮住矩形视口的角。四个顶点都落在外圆角内，无需读回主画面。
void CoverCorners(IGraphics &Graphics, const CScreenRect &Rect, float Radius, ColorRGBA Color)
{
	if(Radius <= 0.f)
		return;
	Graphics.TextureClear();
	Graphics.QuadsBegin();
	Graphics.SetColor(Color);
	constexpr int Steps = 12;
	for(const float X : {-1.f, 1.f})
		for(const float Y : {-1.f, 1.f})
		{
			const vec2 Corner(X < 0 ? Rect.m_TopLeft.x : Rect.m_BottomRight.x, Y < 0 ? Rect.m_TopLeft.y : Rect.m_BottomRight.y);
			const vec2 Center = Corner - vec2(X, Y) * Radius;
			vec2 Prev = Center + vec2(X * Radius, 0);
			for(int i = 1; i <= Steps; ++i)
			{
				const auto Angle = i * (pi * 0.5f / Steps);
				const vec2 Next = Center + vec2(X * std::cos(Angle), Y * std::sin(Angle)) * Radius;
				const IGraphics::CFreeformItem Tri(Corner, Prev, Next, Next);
				Graphics.QuadsDrawFreeform(&Tri, 1);
				Prev = Next;
			}
		}
	Graphics.QuadsEnd();
}
}

// 只借用指定连接这一帧已解包的对象，不交换快照、控制权或客户端的预测世界。
class CScene
{
	CGameClient &m_Game;
	const CSnapshot &m_Snap;
	struct SAvatar
	{
		const CNetObj_Character *m_pCharacter = nullptr;
		vec2 m_Pos{};
		bool m_Frozen = false;
	};
	SAvatar m_aAvatars[MAX_CLIENTS]{};
	int m_Local = -1;

	void Items(CScreenRect Screen)
	{
		Screen.Expand(64.f);
		auto &Items = m_Game.m_Items;
		for(int i = 0; i < m_Snap.NumItems(); ++i)
		{
			const auto *pItem = m_Snap.GetItem(i);
			const int Type = m_Snap.GetItemType(i);
			const int Size = m_Game.GetNetObjHandler()->GetUnpackedObjSize(Type);
			if(Size <= 0 || m_Snap.GetItemSize(i) < Size)
				continue;
			const void *pData = pItem->Data();
			if(Type == NETOBJTYPE_PICKUP || Type == NETOBJTYPE_DDNETPICKUP)
			{
				const auto Pickup = ExtractPickupInfo(Type, pData, nullptr);
				if(Screen.Inside(Pickup.m_Pos))
				{
					const auto *pPickup = static_cast<const CNetObj_Pickup *>(pData);
					Items.RenderPickup(pPickup, pPickup, false, Pickup.m_Flags, true);
				}
			}
			else if(Type == NETOBJTYPE_LASER || Type == NETOBJTYPE_DDNETLASER)
			{
				auto Laser = ExtractLaserInfo(Type, pData, &m_Game.m_GameWorld, nullptr);
				if(Laser.m_Owner >= MAX_CLIENTS)
					continue;
				if(Laser.m_StartTick <= 0)
					Laser.m_StartTick = m_Game.Client()->GameTick(g_Config.m_ClDummy);
				Items.RenderLaser(&Laser);
			}
			else if(Type == NETOBJTYPE_PROJECTILE || Type == NETOBJTYPE_DDRACEPROJECTILE || Type == NETOBJTYPE_DDNETPROJECTILE)
			{
				const auto Projectile = ExtractProjectileInfo(Type, pData, &m_Game.m_GameWorld, nullptr);
				if(Projectile.m_Owner < MAX_CLIENTS && Projectile.m_TuneZone >= 0 && Projectile.m_TuneZone < 256)
					Items.RenderProjectile(&Projectile, pItem->Id(), Screen, true);
			}
		}
	}

	void Avatar(int Id, bool Hook, const CScreenRect &Screen)
	{
		const auto &Avatar = m_aAvatars[Id];
		if(!Avatar.m_pCharacter || (Hook ? Avatar.m_pCharacter->m_HookState <= 0 : !Screen.Inside(Avatar.m_Pos)))
			return;
		const auto &Client = m_Game.m_aClients[Id];
		CNetObj_Character Char = *Avatar.m_pCharacter;
		if(m_Game.m_Snap.m_aCharacters[Id].m_Active)
			Char = Client.m_RenderCur;
		auto Info = Client.m_RenderInfo;
		if(!Client.m_Active)
			Info.Apply(m_Game.m_Skins.Find("default"));
		Info.m_TeeRenderFlags = Avatar.m_Frozen ? TEE_EFFECT_FROZEN | TEE_NO_WEAPON : 0;
		if(g_Config.m_ClShowNinja && (Char.m_Weapon == WEAPON_NINJA || (Avatar.m_Frozen && !m_Game.m_GameInfo.m_NoSkinChangeForFrozen)))
		{
			const auto &Ninja = m_Game.m_Players.NinjaTeeRenderInfo();
			if(Ninja)
			{
				Info.m_aSixup[g_Config.m_ClDummy].Reset();
				Info.ApplySkin(Ninja->TeeRenderInfo());
				Info.m_CustomColoredSkin = m_Game.IsTeamPlay();
				if(!Info.m_CustomColoredSkin)
					Info.m_ColorBody = Info.m_ColorFeet = ColorRGBA(1, 1, 1);
			}
		}
		if(Hook)
		{
			// 被钩住的玩家也可能只在另一条连接中可见。
			if(Char.m_HookedPlayer >= 0 && Char.m_HookedPlayer < MAX_CLIENTS && m_aAvatars[Char.m_HookedPlayer].m_pCharacter)
			{
				const auto Target = m_aAvatars[Char.m_HookedPlayer].m_Pos;
				Char.m_HookX = round_to_int(Target.x);
				Char.m_HookY = round_to_int(Target.y);
			}
			Char.m_HookedPlayer = -1;
			m_Game.m_Players.RenderHook(Screen, &Char, &Char, &Info, Id, 1.f, &Avatar.m_Pos);
		}
		else
			m_Game.m_Players.RenderPlayer(Screen, &Char, &Char, &Info, Id, 1.f, &Avatar.m_Pos);
	}

public:
	CScene(CGameClient &Game, const CSnapshot &Snap) :
		m_Game(Game), m_Snap(Snap)
	{
		for(int i = 0; i < Snap.NumItems(); ++i)
		{
			const auto *pItem = Snap.GetItem(i);
			const int Id = pItem->Id();
			if(Id < 0 || Id >= MAX_CLIENTS)
				continue;
			const int Size = Snap.GetItemSize(i);
			auto &Avatar = m_aAvatars[Id];
			if(pItem->InternalType() == NETOBJTYPE_PLAYERINFO && Size >= int(sizeof(CNetObj_PlayerInfo)))
			{
				if(reinterpret_cast<const CNetObj_PlayerInfo *>(pItem->Data())->m_Local)
					m_Local = Id;
			}
			else if(pItem->InternalType() == NETOBJTYPE_CHARACTER && Size >= int(sizeof(CNetObj_Character)))
			{
				const auto *pChar = reinterpret_cast<const CNetObj_Character *>(pItem->Data());
				const vec2 Pos = Game.m_Snap.m_aCharacters[Id].m_Active ? Game.m_aClients[Id].m_RenderPos : vec2(pChar->m_X, pChar->m_Y);
				if(std::abs(Pos.x) <= 16000000.f && std::abs(Pos.y) <= 16000000.f)
				{
					Avatar.m_pCharacter = pChar;
					Avatar.m_Pos = Pos;
				}
			}
			else if(Snap.GetItemType(i) == NETOBJTYPE_DDNETCHARACTER && Size >= int(sizeof(CNetObj_DDNetCharacter)))
				Avatar.m_Frozen = reinterpret_cast<const CNetObj_DDNetCharacter *>(pItem->Data())->m_FreezeEnd != 0;
		}
	}

	bool Render(int Target, const CScreenRect &Box, float Zoom, float Radius, ColorRGBA Accent)
	{
		if(Target == -1)
			Target = m_Local;
		if(Target < 0 || Target >= MAX_CLIENTS || !m_aAvatars[Target].m_pCharacter)
			return false;
		const vec2 Center = m_aAvatars[Target].m_Pos;
		auto &Graphics = *m_Game.Graphics();
		const float Scale = Graphics.ScreenHeight() / 300.f;
		// 圆角矩形内接矩形的最小边距为半径乘 (1 - 1/sqrt(2))。
		const float Padding = std::max(1.5f, Radius * 0.3f);
		const int Left = int(std::ceil((Box.m_TopLeft.x + Padding) * Scale));
		const int Top = int(std::ceil((Box.m_TopLeft.y + Padding) * Scale));
		const int Right = int(std::floor((Box.m_BottomRight.x - Padding) * Scale));
		const int Bottom = int(std::floor((Box.m_BottomRight.y - Padding) * Scale));
		if(Left < 0 || Top < 0 || Right > Graphics.ScreenWidth() || Bottom > Graphics.ScreenHeight() || Right - Left < 12 || Bottom - Top < 12)
			return false;
		auto *pText = m_Game.TextRender();
		const auto TextColor = pText->GetTextColor();
		const auto Outline = pText->GetTextOutlineColor();
		const auto Flags = pText->GetRenderFlags();
		const ColorRGBA Edge(0.025f, 0.026f, 0.035f, 1.f);
		const auto Frame = [&](float Inset, ColorRGBA Color) {
			Graphics.DrawRect(Box.m_TopLeft.x + Inset, Box.m_TopLeft.y + Inset, Box.Width() - 2 * Inset, Box.Height() - 2 * Inset,
				Color, IGraphics::CORNER_ALL, std::max(0.f, Radius - Inset));
		};
		Frame(0.f, Edge);
		Frame(0.55f, Accent);
		Frame(0.92f, Edge);
		{
			IGraphics::CScopedViewport View(Graphics, Left, Top, Right - Left, Bottom - Top);
			Graphics.MapScreenToSize(1.f, 1.f);
			const auto Background = color_cast<ColorRGBA>(ColorHSLA(g_Config.m_ClOverlayEntities ? g_Config.m_ClBackgroundEntitiesColor : g_Config.m_ClBackgroundColor));
			Graphics.DrawRect(0.f, 0.f, 1.f, 1.f, Background, 0, 0.f);
			m_Game.m_MapLayersBackground.RenderScene(Center, Zoom);
			Graphics.MapScreenToInterface(Center.x, Center.y, Zoom);
			auto Screen = Graphics.GetScreen();
			Items(Screen);
			Screen.Expand(100.f);
			for(bool Hook : {true, false})
			{
				for(int Id = 0; Id < MAX_CLIENTS; ++Id)
					if(Id != Target)
						Avatar(Id, Hook, Screen);
				Avatar(Target, Hook, Screen);
			}
			m_Game.m_MapLayersForeground.RenderScene(Center, Zoom);
		}
		Graphics.BlendNormal();
		Graphics.WrapNormal();
		Graphics.TextureClear();
		Graphics.QuadsSetRotation(0.f);
		Graphics.SetColor(1.f, 1.f, 1.f, 1.f);
		pText->TextColor(TextColor);
		pText->TextOutlineColor(Outline);
		pText->SetRenderFlags(Flags);
		CoverCorners(Graphics, CScreenRect(vec2(Left, Top) / Scale, vec2(Right, Bottom) / Scale), std::max(Radius - Padding, 0.f), Edge);
		return true;
	}
};

void CBridge::RegisterScene()
{
	m_Platform.Register("draw.scene", "number,number,number,number,number,number,number,number,number->bool", "",
		"Screen drawing only. Connection (0/1), player ID (-1 local), x,y,w,h, magnification (0.5..3), corner radius, rim RGBA. Up to two views per frame. False if unavailable.",
		[](void *pUser, const TwCall *pCall) {
			auto &Self = *static_cast<CBridge *>(pUser);
			const auto *p = pCall->args;
			if(!Self.m_ScreenDraw || (Self.m_View.m_pOwner && str_comp(Self.m_View.m_pOwner, pCall->caller) == 0))
				return TwError("draw.scene requires a screen drawing event outside a viewport or settings panel");
			if(!Index(p[0].number, NUM_DUMMIES) || (p[1].number != -1 && !Index(p[1].number, MAX_CLIENTS)) ||
				!(p[2].number >= 0 && p[3].number >= 0 && p[4].number >= 24 && p[5].number >= 16 &&
					p[2].number + p[4].number <= 300.0 * Self.m_Game.Graphics()->ScreenAspect() + 0.001 && p[3].number + p[5].number <= 300.001 &&
					p[6].number >= 0.5 && p[6].number <= 3 && p[7].number >= 0 && p[7].number <= 0.25 * std::min(p[4].number, p[5].number)) ||
				!ValidColor(p[8].number))
				return TwError("invalid draw.scene target, bounds, magnification, radius or rim color");
			const int Conn = int(p[0].number);
			auto *pClient = Self.m_Game.Client();
			if(!Self.InWorld() || Self.m_SceneCount >= 2 || (Conn == IClient::CONN_DUMMY && !pClient->DummyConnected()))
				return TwBool(false);
			const auto *pSnap = pClient->ConnectionSnapshot(Conn);
			if(!pSnap)
				return TwBool(false);
			++Self.m_SceneCount;
			CScene Scene(Self.m_Game, *pSnap);
			const CScreenRect Box(float(p[2].number), float(p[3].number), float(p[4].number), float(p[5].number));
			const float Zoom = std::clamp(Self.m_Game.m_Camera.m_Zoom / float(p[6].number), 0.15f, 4.f);
			return TwBool(Scene.Render(int(p[1].number), Box, Zoom, float(p[7].number), Color(p[8].number)));
		}, this);
}
}
