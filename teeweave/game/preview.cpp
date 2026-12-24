#include "preview.h"

#include <game/client/gameclient.h>
#include <game/client/prediction/entities/character.h>
#include <game/collision.h>
#include <game/mapitems.h>

#include <algorithm>
#include <cmath>

namespace tw
{
CPreview::CPreview() = default;
CPreview::~CPreview() = default;

void CPreview::Reset()
{
	m_pView.reset();
	m_Steps = 0;
}

CCollision &CPreview::View(CGameClient &Game)
{
	if(m_pView)
		return *m_pView;
	m_pView = std::make_unique<CCollision>();
	auto &Dst = *m_pView;
	const auto &Src = *Game.Collision();
	// 角色核心只查询这些地图层。TeleOuts 使用下标查表，单独持有可写的传送出口索引。
	Dst.m_Width = Src.m_Width;
	Dst.m_Height = Src.m_Height;
	Dst.m_pLayers = Src.m_pLayers;
	Dst.m_pTiles = Src.m_pTiles;
	Dst.m_pTele = Src.m_pTele;
	Dst.m_pSpeedup = Src.m_pSpeedup;
	Dst.m_pFront = Src.m_pFront;
	Dst.m_pSwitch = Src.m_pSwitch;
	Dst.m_pTune = Src.m_pTune;
	Dst.m_HighestSwitchNumber = Src.m_HighestSwitchNumber;
	Dst.m_HasHookTeleIns = Src.m_HasHookTeleIns;
	if(Src.m_HasHookTeleIns)
		Dst.m_TeleOuts = Src.m_TeleOuts;
	return Dst;
}

size_t CPreview::Trace(CGameClient &Game, int Id, int Ticks, const CNetObj_PlayerInput &Input, double *pOut)
{
	auto *pSource = Game.m_GameWorld.GetCharacterById(Id);
	if(!pSource || Ticks < 1 || Ticks > 96 || Ticks + m_Steps > 2048 || !Game.Collision()->GameLayer())
		return 0;
	auto Core = pSource->GetCore();
	// 玩家相互拖拽需要多角色推演。此接口不把其他在线玩家的指针放入副本。
	if(Core.HookedPlayer() >= 0 || !Core.m_AttachedPlayers.empty() || Core.m_DeepFrozen || Core.m_LiveFrozen || pSource->m_FreezeTime)
		return 0;
	m_Steps += Ticks;
	auto &Collision = View(Game);
	// 动态门由在线地图持有，仅在同步查询的作用域内借用。视图析构前必须归还。
	struct SDoorView
	{
		CDoorTile *&m_pTiles;
		~SDoorView() { m_pTiles = nullptr; }
	} Doors{Collision.m_pDoor};
	Collision.m_pDoor = Game.Collision()->m_pDoor;
	CWorldCore World;
	World.m_apCharacters[Id] = &Core;
	World.m_vSwitchers = Game.m_GameWorld.Switchers();
	auto Teams = Game.m_GameWorld.m_Teams;
	Core.SetCoreWorld(&World, &Collision, &Teams);
	Core.SetAntiPingInterfereCallback([](int, bool) {});
	Core.m_Input = Input;

	const auto Flag = [](int Tile) -> int {
		switch(Tile)
		{
		case TILE_FREEZE:
		case TILE_DFREEZE:
		case TILE_LFREEZE: return 2;
		case TILE_DEATH: return 4;
		case TILE_FINISH: return 32;
		default: return 0;
		}
	};
	const int Zone = Collision.IsTune(Collision.GetPureMapIndex(Core.m_Pos));
	size_t Count = 0;
	for(int Step = 0; Step < Ticks; ++Step)
	{
		const vec2 Prev = Core.m_Pos;
		Core.Tick(true);
		if(!std::isfinite(Core.m_Vel.x) || !std::isfinite(Core.m_Vel.y) || length(Core.m_Vel) > 256.f)
			break;
		Core.Move();
		Core.Quantize();
		int Flags = Collision.IsOnGround(Core.m_Pos, CCharacterCore::PhysicalSize()) ? 1 : 0;
		const int Samples = 1 + int(distance(Prev, Core.m_Pos) / 8.f);
		for(int i = 1; i <= Samples; i++)
		{
			const vec2 Pos = mix(Prev, Core.m_Pos, i / float(Samples));
			const int Tile = Collision.GetPureMapIndex(Pos);
			Flags |= Flag(Collision.GetTileIndex(Tile)) | Flag(Collision.GetFrontTileIndex(Tile));
			if(Collision.IsTeleport(Tile) || Collision.IsEvilTeleport(Tile) || Collision.IsCheckTeleport(Tile) || Collision.IsCheckEvilTeleport(Tile))
				Flags |= 8;
			if(Collision.IsSpeedup(Tile))
				Flags |= 16;
			if(Collision.IsTune(Tile) != Zone)
				Flags |= 64;
			for(float X : {-1.f, 1.f})
				for(float Y : {-1.f, 1.f})
				{
					const int Cell = Collision.GetPureMapIndex(Pos + vec2(X, Y) * (CCharacterCore::PhysicalSize() / 3.f));
					Flags |= (Flag(Collision.GetTileIndex(Cell)) | Flag(Collision.GetFrontTileIndex(Cell))) & 4;
				}
		}
		const double aRow[]{Core.m_Pos.x, Core.m_Pos.y, Core.m_Vel.x, Core.m_Vel.y, double(Core.m_Jumped),
			double(Core.m_HookState), Core.m_HookPos.x, Core.m_HookPos.y, double(Flags)};
		std::copy_n(aRow, std::size(aRow), pOut + Count);
		Count += std::size(aRow);
		if(Flags & ~1)
			break;
	}
	return Count;
}
}
