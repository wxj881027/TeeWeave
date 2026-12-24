#include "practice.h"

#include "bridge.h"

#include <base/time.h>
#include <engine/console.h>
#include <engine/shared/config.h>
#include <game/client/gameclient.h>
#include <game/client/prediction/entities/character.h>
#include <game/client/prediction/entities/laser.h>
#include <game/client/prediction/entities/pickup.h>
#include <game/client/prediction/entities/projectile.h>
#include <game/collision.h>
#include <game/mapitems.h>

#include <algorithm>
#include <array>
#include <vector>

namespace tw
{
namespace
{
constexpr int SLOT_COUNT = 5;
constexpr int MAX_CELLS = 4 * 1024 * 1024;

void Release(CNetObj_PlayerInput &Input)
{
	Input.m_Direction = Input.m_Hook = Input.m_Jump = Input.m_WantedWeapon = 0;
	Input.m_Fire = (Input.m_Fire + (Input.m_Fire & 1)) & INPUT_STATE_MASK;
	if(!Input.m_TargetX && !Input.m_TargetY)
		Input.m_TargetY = -1;
}
}

struct CPractice::SState
{
	// 声明顺序保证所有练习实体先于碰撞与调参数据释放。
	std::vector<CTile> m_vTiles;
	CCollision m_Collision;
	std::array<CTuningParams, TuneZone::NUM> m_aTuning;
	std::unique_ptr<CGameWorld> m_pWorld;
	std::array<std::unique_ptr<CGameWorld>, SLOT_COUNT> m_apSlots;
	std::array<int, NUM_DUMMIES> m_aIds{-1, -1};
	std::array<CNetObj_PlayerInput, NUM_DUMMIES> m_aInput{};
	CNetObj_PlayerInput m_Neutral{};
	int m_Active = 0;
	int m_LastTick = -1;
	int m_HammerTick = -1;
	int m_LastCopyTick = -2;
	bool m_Fresh = true;
	bool m_SharingRescue = false;
	bool m_SharingTrack = false;
};

CPractice::CPractice() = default;
CPractice::~CPractice() = default;

void CPractice::CloneCollision(CGameClient &Game)
{
	auto &Dest = m_pData->m_Collision;
	const auto &Src = *Game.Collision();
	const size_t Size = size_t(Src.m_Width) * Src.m_Height;
	m_pData->m_vTiles.assign(Src.m_pTiles, Src.m_pTiles + Size);
	Dest.m_pTiles = m_pData->m_vTiles.data();
	Dest.m_Width = Src.m_Width;
	Dest.m_Height = Src.m_Height;
	if(Src.m_pDoor)
	{
		Dest.m_pDoor = new CDoorTile[Size];
		std::copy_n(Src.m_pDoor, Size, Dest.m_pDoor);
	}
	Dest.m_HighestSwitchNumber = Src.m_HighestSwitchNumber;
	Dest.m_pLayers = Src.m_pLayers;
	Dest.m_pTele = Src.m_pTele;
	Dest.m_pSpeedup = Src.m_pSpeedup;
	Dest.m_pFront = Src.m_pFront;
	Dest.m_pSwitch = Src.m_pSwitch;
	Dest.m_pTune = Src.m_pTune;
	Dest.m_TeleIns = Src.m_TeleIns;
	Dest.m_TeleOuts = Src.m_TeleOuts;
	Dest.m_TeleCheckOuts = Src.m_TeleCheckOuts;
	Dest.m_TeleOthers = Src.m_TeleOthers;
	Dest.m_HasHookTeleIns = Src.m_HasHookTeleIns;
}

std::unique_ptr<CGameWorld> CPractice::Clone(CGameWorld &Source, bool FromGame)
{
	auto &Data = *m_pData;
	auto World = std::make_unique<CGameWorld>();
	World->Init(&Data.m_Collision, Data.m_aTuning.data(), Source.MapBugs());
	World->m_GameTick = Source.GameTick();
	World->m_IsValidCopy = false;
	World->m_LocalClientId = Data.m_aIds[Data.m_Active];
	World->m_WorldConfig = Source.m_WorldConfig;
	World->m_WorldConfig.m_PredictEvents = false;
	World->m_WorldConfig.m_PredictTiles = true;
	World->m_WorldConfig.m_PredictWeapons = true;
	World->m_WorldConfig.m_PredictFreeze = 1;
	World->m_Teams = Source.m_Teams;
	World->Switchers() = Source.Switchers();

	// 原版 CopyWorld 会修改来源的子世界和预测实体链。只复制本地参与者，
	// 重新绑定核心、碰撞、回调与双向链表，不继承源世界的任何跟踪指针。
	for(int Type : {CGameWorld::ENTTYPE_CHARACTER, CGameWorld::ENTTYPE_PICKUP, CGameWorld::ENTTYPE_PROJECTILE, CGameWorld::ENTTYPE_LASER})
	{
		if(FromGame && (Type == CGameWorld::ENTTYPE_PROJECTILE || Type == CGameWorld::ENTTYPE_LASER))
			continue;
		// 逆序头插，避免逐个尾插时在大地图上反复扫描整个拾取物链表。
		std::vector<CEntity *> vpEntities;
		CGameWorld::CEntityIterator Iterator(&Source, Type);
		while(auto *pEnt = Iterator.Next())
			vpEntities.push_back(pEnt);
		for(auto It = vpEntities.rbegin(); It != vpEntities.rend(); ++It)
		{
			auto *pEnt = *It;
			CEntity *pCopy = nullptr;
			if(Type == CGameWorld::ENTTYPE_CHARACTER)
			{
				auto *pChar = static_cast<CCharacter *>(pEnt);
				if(pChar->GetCid() != Data.m_aIds[0] && pChar->GetCid() != Data.m_aIds[1])
					continue;
				pCopy = new CCharacter(*pChar);
			}
			else if(Type == CGameWorld::ENTTYPE_PICKUP)
				pCopy = new CPickup(*static_cast<CPickup *>(pEnt));
			else if(Type == CGameWorld::ENTTYPE_PROJECTILE)
				pCopy = new CProjectile(*static_cast<CProjectile *>(pEnt));
			else
				pCopy = new CLaser(*static_cast<CLaser *>(pEnt));

			pCopy->m_pChild = pCopy->m_pParent = nullptr;
			World->InsertEntity(pCopy);
		}
	}
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		if(auto *pChar = World->GetCharacterById(Data.m_aIds[Conn]))
		{
			pChar->m_IsLocal = true;
			pChar->SetInput(&Data.m_aInput[Conn]);
			if(FromGame)
			{
				pChar->ResetHook();
				auto Core = pChar->GetCore();
				Core.m_AttachedPlayers.clear();
				pChar->SetCore(Core);
			}
		}
	}
	return World;
}

bool CPractice::Valid(CGameClient &Game) const
{
	if(!Active() || Game.Client()->State() != IClient::STATE_ONLINE || m_Connection != g_Config.m_ClDummy ||
		Game.m_Snap.m_SpecInfo.m_Active || g_Config.m_ClDummyCopyMoves || g_Config.m_ClDummyControl || g_Config.m_ClDummyHammer)
		return false;
	for(int Conn = 0; Conn < NUM_DUMMIES; Conn++)
		if(m_pData->m_aIds[Conn] >= 0 && Game.m_aLocalIds[Conn] != m_pData->m_aIds[Conn])
			return false;
	return true;
}

bool CPractice::Begin(CGameClient &Game, const char *pOwner, bool Duo)
{
	if(Active() || !pOwner || !*pOwner || !Game.m_Snap.m_pLocalCharacter || !Game.Collision()->GameLayer())
		return false;
	const int64_t Cells = int64_t(Game.Collision()->GetWidth()) * Game.Collision()->GetHeight();
	if(Cells <= 0 || Cells > MAX_CELLS || (Duo && !Game.Client()->DummyConnected()))
		return false;
	m_Connection = g_Config.m_ClDummy;
	auto &Source = Game.m_GameWorld;
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
		if((Conn == m_Connection || Duo) && !Source.GetCharacterById(Game.m_aLocalIds[Conn]))
			return false;
	m_pData = std::make_unique<SState>();
	auto &Data = *m_pData;
	Data.m_Active = m_Connection;
	if(!Valid(Game))
	{
		m_pData.reset();
		return false;
	}
	m_Owner = pOwner;
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		if(Conn == m_Connection || Duo)
			Data.m_aIds[Conn] = Game.m_aLocalIds[Conn];
		Data.m_aInput[Conn] = Game.m_Controls.m_aLastData[Conn];
		Release(Data.m_aInput[Conn]);
	}
	Data.m_Neutral = Data.m_aInput[m_Connection];
	std::copy_n(Game.GetTuning(0), Data.m_aTuning.size(), Data.m_aTuning.begin());
	CloneCollision(Game);
	Data.m_pWorld = Clone(Source, true);
	Data.m_apSlots[0] = Clone(*Data.m_pWorld, false);
	return true;
}

void CPractice::Stop(CGameClient &Game)
{
	if(!Active())
		return;
	auto &Controls = Game.m_Controls;
	Controls.m_aLastData[m_Connection] = m_pData->m_Neutral;
	Controls.ResetInput(m_Connection);
	m_pData.reset();
	m_Owner.clear();
	m_Connection = -1;
}

void CPractice::Process(CGameClient &Game, CNetObj_PlayerInput &Input, bool Running, bool Hammer)
{
	auto &Data = *m_pData;
	const int Tick = Game.Client()->PredGameTick(m_Connection);
	const int Flags = Input.m_PlayerFlags;
	const auto Raw = Input;
	Input = Data.m_Neutral;
	Input.m_PlayerFlags = Flags;
	if(!Running || Tick <= 0 || Tick == Data.m_LastTick)
		return;
	Data.m_LastTick = Tick;
	auto &World = *Data.m_pWorld;
	const int Active = Data.m_Active;
	auto *pChar = World.GetCharacterById(Data.m_aIds[Active]);
	auto *pPartner = World.GetCharacterById(Data.m_aIds[!Active]);
	if(!pChar)
		return;
	auto &Current = Data.m_aInput[Active];
	auto &Other = Data.m_aInput[!Active];
	if(Data.m_Fresh)
	{
		Current = Raw;
		Current.m_Fire &= ~1;
		Release(Current);
		pChar->SetInput(&Current);
		Data.m_Fresh = false;
	}
	Current = Raw;
	Release(Other);
	if(Hammer && pPartner && (Data.m_HammerTick < 0 || Tick - Data.m_HammerTick >= 25))
	{
		Data.m_HammerTick = Tick;
		const vec2 Aim = pChar->GetPos() - pPartner->GetPos();
		Other.m_TargetX = int(Aim.x);
		Other.m_TargetY = int(Aim.y);
		Other.m_WantedWeapon = WEAPON_HAMMER + 1;
		Other.m_Fire = (Other.m_Fire + 1) & INPUT_STATE_MASK;
	}
	else if(!Hammer)
		Data.m_HammerTick = -1;

	for(int i = 0; i < NUM_DUMMIES; ++i)
	{
		const int Conn = Data.m_aIds[0] < Data.m_aIds[1] ? i : !i;
		if(auto *p = World.GetCharacterById(Data.m_aIds[Conn]))
			p->OnDirectInput(&Data.m_aInput[Conn]);
	}
	World.m_GameTick++;
	pChar->OnPredictedInput(&Current);
	if(pPartner)
		pPartner->OnPredictedInput(&Other);
	World.Tick();
	World.m_PredictedEvents.clear();
}

bool CPractice::Save(int Slot)
{
	auto &Data = *m_pData;
	if(Slot < 1 || Slot >= SLOT_COUNT || Data.m_LastCopyTick == Data.m_LastTick)
		return false;
	Data.m_LastCopyTick = Data.m_LastTick;
	Data.m_apSlots[Slot] = Clone(*Data.m_pWorld, false);
	return true;
}

bool CPractice::Restore(int Slot)
{
	auto &Data = *m_pData;
	if(Slot < 0 || Slot >= SLOT_COUNT || !Data.m_apSlots[Slot] || Data.m_LastCopyTick == Data.m_LastTick)
		return false;
	Data.m_LastCopyTick = Data.m_LastTick;
	for(auto &Input : Data.m_aInput)
		Release(Input);
	Data.m_pWorld = Clone(*Data.m_apSlots[Slot], false);
	++m_Take;
	Data.m_Fresh = true;
	Data.m_HammerTick = -1;
	return true;
}

bool CPractice::ChangeTee()
{
	auto &Data = *m_pData;
	if(!Data.m_pWorld->GetCharacterById(Data.m_aIds[!Data.m_Active]))
		return false;
	Data.m_Active ^= 1;
	Data.m_pWorld->m_LocalClientId = Data.m_aIds[Data.m_Active];
	Data.m_Fresh = true;
	return true;
}

bool CPractice::Move(float X, float Y, bool KeepVelocity)
{
	auto &Data = *m_pData;
	const vec2 Pos(X, Y);
	if(X < 0 || Y < 0 || X >= Data.m_Collision.GetWidth() * 32.f || Y >= Data.m_Collision.GetHeight() * 32.f ||
		Data.m_Collision.TestBox(Pos, CCharacterCore::PhysicalSizeVec2()))
		return false;
	auto *pChar = Data.m_pWorld->GetCharacterById(Data.m_aIds[Data.m_Active]);
	if(!pChar)
		return false;
	pChar->ResetHook();
	Data.m_pWorld->ReleaseHooked(pChar->GetCid());
	pChar->Unfreeze();
	auto Core = pChar->GetCore();
	Core.m_Pos = Pos;
	Core.m_HookPos = Pos;
	if(!KeepVelocity)
		Core.m_Vel = vec2(0.f, 0.f);
	pChar->SetCore(Core);
	pChar->m_Pos = pChar->m_PrevPos = pChar->m_PrevPrevPos = Pos;
	++m_Take;
	return true;
}

void CPractice::ShareTrack(bool Enable)
{
	if(Active() && m_pData->m_SharingTrack != Enable)
	{
		m_pData->m_SharingTrack = Enable;
		++m_Take;
	}
}

size_t CPractice::Track(double *pResult) const
{
	if(!Active() || !m_pData->m_SharingTrack)
		return 0;
	const auto &Data = *m_pData;
	pResult[0] = m_Take;
	pResult[1] = Data.m_pWorld->GameTick();
	size_t Size = 2;
	// 仅提供可回看的位置、外观和钩线。观察者拿不到输入、存点或私有世界指针。
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		const int Id = Data.m_aIds[Conn];
		if(Id < 0)
			continue;
		const auto *pChar = Data.m_pWorld->GetCharacterById(Id);
		if(!pChar)
			continue;
		const auto &Core = *pChar->Core();
		const double aRow[]{double(Conn), double(Id), Core.m_Pos.x, Core.m_Pos.y, Core.m_Vel.x, Core.m_Vel.y,
			double(Core.m_ActiveWeapon), double(Core.m_HookState), Core.m_HookPos.x, Core.m_HookPos.y,
			double(pChar->m_FreezeTime != 0 || Core.m_DeepFrozen)};
		std::copy(std::begin(aRow), std::end(aRow), pResult + Size);
		Size += std::size(aRow);
	}
	return Size > 2 ? Size : 0;
}

void CPractice::ShareRescue(bool Enable)
{
	if(Active())
		m_pData->m_SharingRescue = Enable;
}

size_t CPractice::ReadRescue(double *pResult) const
{
	if(!Active() || !m_pData->m_SharingRescue)
		return 0;
	const auto &Data = *m_pData;
	const int Id = Data.m_aIds[Data.m_Active];
	auto *pChar = Data.m_pWorld->GetCharacterById(Id);
	if(!pChar)
		return 0;
	const auto &Core = *pChar->Core();
	const double aData[]{double(Id), Core.m_Pos.x, Core.m_Pos.y, double(Data.m_pWorld->GameTick()),
		double(pChar->m_FreezeTime != 0 || Core.m_DeepFrozen)};
	std::copy(std::begin(aData), std::end(aData), pResult);
	return std::size(aData);
}

bool CPractice::Rescue(int Id, float X, float Y)
{
	// 再次验证受控对象，不能用上一次换手前的请求移动当前角色。
	double aTarget[5];
	if(!ReadRescue(aTarget) || aTarget[0] != Id || !aTarget[4] ||
		distance(vec2(aTarget[1], aTarget[2]), vec2(X, Y)) > 96.f * 32.f)
		return false;
	return Move(X, Y, false);
}

bool CPractice::Equip(int Weapon)
{
	auto &Data = *m_pData;
	auto *pChar = Data.m_pWorld->GetCharacterById(Data.m_aIds[Data.m_Active]);
	if(!pChar || Weapon < 0 || Weapon > WEAPON_LASER)
		return false;
	pChar->GiveWeapon(Weapon);
	pChar->SetWeapon(Weapon);
	return true;
}

size_t CPractice::Read(int Conn, double *pResult) const
{
	const auto &Data = *m_pData;
	const int Id = Data.m_aIds[Conn];
	auto *pChar = Data.m_pWorld->GetCharacterById(Id);
	if(!pChar)
		return 0;
	const auto &Core = *pChar->Core();
	const auto Pos = Core.m_Pos;
	const double aData[]{double(Id), Pos.x, Pos.y, Core.m_Vel.x, Core.m_Vel.y, double(Core.m_ActiveWeapon),
		double(Core.m_HookState), Core.m_HookPos.x, Core.m_HookPos.y, double(pChar->m_FreezeTime), double(Core.m_Jumped),
		double(Data.m_Active == Conn), double(Data.m_pWorld->GameTick()), double(pChar->IsGrounded()), double(pChar->m_TeleCheckpoint)};
	std::copy(std::begin(aData), std::end(aData), pResult);
	return std::size(aData);
}

size_t CPractice::Items(double *pResult, size_t Capacity) const
{
	auto &World = *m_pData->m_pWorld;
	size_t Count = 0;
	for(int Type : {CGameWorld::ENTTYPE_PROJECTILE, CGameWorld::ENTTYPE_LASER})
	{
		CGameWorld::CEntityIterator Iter(&World, Type);
		while(CEntity *p = Iter.Next())
		{
			if(Count + 5 > Capacity)
				return Count;
			vec2 From, To;
			if(Type == CGameWorld::ENTTYPE_LASER)
			{
				From = static_cast<CLaser *>(p)->GetFrom();
				To = p->GetPos();
			}
			else
			{
				auto *pShot = static_cast<CProjectile *>(p);
				const int Age = World.GameTick() - pShot->GetStartTick();
				From = pShot->GetPos(std::max(0, Age - 1) / float(World.GameTickSpeed()));
				To = pShot->GetPos(Age / float(World.GameTickSpeed()));
			}
			pResult[Count++] = Type;
			pResult[Count++] = From.x;
			pResult[Count++] = From.y;
			pResult[Count++] = To.x;
			pResult[Count++] = To.y;
		}
	}
	return Count;
}
}
