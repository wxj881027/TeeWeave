#include "bridge.h"

#include <base/time.h>
#include <engine/shared/config.h>
#include <engine/shared/snapshot.h>
#include <game/client/animstate.h>
#include <game/client/gameclient.h>
#include <game/client/laser_data.h>
#include <game/client/pickup_data.h>
#include <game/client/projectile_data.h>
#include <game/collision.h>

#include <algorithm>

namespace tw
{
namespace
{
// 本帧绘制的位置和钩端点，搭配服务器确认的攻击、冻结和队伍状态。不同于连接原始快照。
constexpr size_t ACTOR_FIELDS = 18;
bool Actor(CGameClient &Game, int Id, double *p)
{
	const auto &Snap = Game.m_Snap.m_aCharacters[Id];
	if(!Snap.m_Active || !Game.m_Snap.m_apPlayerInfos[Id])
		return false;
	const auto &Data = Game.m_aClients[Id];
	const auto &Render = Data.m_RenderCur;
	const auto &Cur = Snap.m_Cur;
	const auto Hooked = Render.m_HookedPlayer;
	const vec2 End = Hooked >= 0 && Hooked < MAX_CLIENTS && Game.m_Snap.m_aCharacters[Hooked].m_Active ?
		Game.m_aClients[Hooked].m_RenderPos : vec2(Render.m_HookX, Render.m_HookY);
	const int Flags = (Data.m_DeepFrozen ? 1 : 0) | (Data.m_LiveFrozen ? 2 : 0) |
		(Data.m_Solo ? 4 : 0) | (Data.m_CollisionDisabled ? 8 : 0) |
		(Data.m_EndlessHook ? 16 : 0) | (Data.m_EndlessJump ? 32 : 0) |
		(Data.m_HookHitDisabled ? 64 : 0) | (Data.m_Jetpack ? 128 : 0);
	const double aValues[]{double(Id), Data.m_RenderPos.x, Data.m_RenderPos.y, Cur.m_VelX / 256., Cur.m_VelY / 256.,
		Render.m_Angle / 256., double(Cur.m_Direction), double(Cur.m_Weapon), double(Cur.m_AttackTick),
		double(Cur.m_Jumped), double(Render.m_HookState), End.x, End.y, double(Hooked), double(Game.m_Teams.Team(Id)),
		Snap.m_HasExtendedData ? double(Snap.m_ExtendedData.m_FreezeEnd) : 0., double(Flags),
		Snap.m_HasExtendedData ? double(Snap.m_ExtendedData.m_FreezeStart) : 0.};
	static_assert(std::size(aValues) == ACTOR_FIELDS);
	std::copy(std::begin(aValues), std::end(aValues), p);
	return true;
}

constexpr const char *ACTOR_DOC = "18 fields: ID, render x/y, velocity x/y per tick, angle radians, direction, weapon, attack tick, jumped bits, hook state, hook end x/y, hooked ID, race team, freeze end, flags (deep, live, solo, no collision, endless hook, endless jump, no hooking players, jetpack), freeze start.";
}

void CBridge::RegisterWorld()
{
	m_Platform.Register("world.actor", "number->numbers", "", ACTOR_DOC, [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto Id = pCall->args[0].number;
		auto *p = Self.m_aResult.data();
		if(!Self.InWorld() || !Index(Id, MAX_CLIENTS) || !Actor(Self.m_Game, int(Id), p))
			return Self.Values({});
		return TwNumbers(p, ACTOR_FIELDS);
	}, this);
	m_Platform.Register("world.actors", "->numbers", "", "All visible characters, packed in world.actor order (18 numbers per character).", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld())
			return Self.Values({});
		static_assert(ACTOR_FIELDS * MAX_CLIENTS <= std::tuple_size_v<decltype(Self.m_aResult)>);
		size_t Count = 0;
		for(int Id = 0; Id < MAX_CLIENTS; ++Id)
			if(Actor(Self.m_Game, Id, Self.m_aResult.data() + Count))
				Count += ACTOR_FIELDS;
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("world.status", "number->numbers", "", "By client ID: character visible, spectating, paused, practice team, server x/y, previous and current freeze end (0 thawed, -2 unknown), locked team, round paused, latest emoticon and tick (-1 absent).", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Snap = Self.m_Game.m_Snap;
		if(!Self.InWorld() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return Self.Values({});
		const int Id = int(pCall->args[0].number);
		if(!Snap.m_apPlayerInfos[Id])
			return Self.Values({});
		const auto &Char = Snap.m_aCharacters[Id];
		const auto &Player = Self.m_Game.m_aClients[Id];
		const bool Extended = Char.m_Active && Char.m_HasExtendedData;
		const int Flags = Extended ? Char.m_ExtendedData.m_Flags : 0;
		const bool Paused = !Snap.m_pGameInfoObj || (Snap.m_pGameInfoObj->m_GameStateFlags & (GAMESTATEFLAG_PAUSED | GAMESTATEFLAG_GAMEOVER));
		const bool Spectating = Player.m_Spec || Snap.m_apPlayerInfos[Id]->m_Team == TEAM_SPECTATORS;
		const bool Emote = Player.m_EmoticonStartTick >= 0 && !Player.m_EmoticonIgnore;
		return Self.Values({double(Char.m_Active), double(Spectating), double(Player.m_Paused),
			double((Flags & CHARACTERFLAG_PRACTICE_MODE) != 0), Char.m_Active ? double(Char.m_Cur.m_X) : 0.,
			Char.m_Active ? double(Char.m_Cur.m_Y) : 0., Extended && Char.m_pPrevExtendedData ? double(Char.m_pPrevExtendedData->m_FreezeEnd) : -2.,
			Extended ? double(Char.m_ExtendedData.m_FreezeEnd) : -2., double((Flags & CHARACTERFLAG_LOCK_MODE) != 0),
			double(Paused), Emote ? double(Player.m_Emoticon) : -1., Emote ? double(Player.m_EmoticonStartTick) : -1.});
	}, this);
	m_Platform.Register("world.bounds", "->numbers", "", "During world drawing: left, top, right, bottom in world coordinates. Empty outside that pass.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Drawing || Self.m_ScreenDraw || Self.m_Panel.m_pOwner || !Self.InWorld())
			return Self.Values({});
		const auto Rect = Self.m_Game.Graphics()->GetScreen();
		return Self.Values({Rect.m_TopLeft.x, Rect.m_TopLeft.y, Rect.m_BottomRight.x, Rect.m_BottomRight.y});
	}, this);
	m_Platform.Register("world.clock", "->numbers", "", "Game tick, ticks per second, intra tick, main ID, dummy ID, active connection, demo flag. -1 for missing IDs.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld())
			return Self.Values({});
		const auto *pClient = Self.m_Game.Client();
		const int Conn = g_Config.m_ClDummy;
		return Self.Values({double(pClient->GameTick(Conn)), double(pClient->GameTickSpeed()), pClient->IntraGameTick(Conn),
			double(Self.m_Game.m_aLocalIds[0]), pClient->DummyConnected() ? double(Self.m_Game.m_aLocalIds[1]) : -1.,
			double(Conn), double(pClient->State() == IClient::STATE_DEMOPLAYBACK)});
	}, this);
	m_Platform.Register("game.local_hour", "->number", "clock.local", "Current local hour 0..23. Does not include date, time zone or locale.", [](void *, const TwCall *) {
		return TwNumber(time_houroftheday());
	}, this);
	m_Platform.Register("world.switch", "number->numbers", "", "Switch number 1..255 -> active flag, end tick, observed race team. Empty if unknown.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number - 1, 255))
			return Self.Values({});
		const int Id = int(pCall->args[0].number);
		const int Team = Self.m_Game.SwitchStateTeam();
		const auto &vSwitchers = Self.m_Game.Switchers();
		if(Team < 0 || Team >= NUM_DDRACE_TEAMS || Id >= int(vSwitchers.size()))
			return Self.Values({});
		const auto &Switch = vSwitchers[Id];
		return Self.Values({double(Switch.m_aStatus[Team]), double(Switch.m_aEndTick[Team]), double(Team)});
	}, this);
	m_Platform.Register("world.tuning", "->numbers", "", "Active tuning: gravity, hook length/speed, gun curvature/speed/lifetime, grenade curvature/speed/lifetime, laser reach/bounce count/cost, shotgun curvature/speed/lifetime, ground/air jump impulse.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld())
			return Self.Values({});
		const auto &T = Self.m_Game.m_aTuning[g_Config.m_ClDummy];
		return Self.Values({T.m_Gravity, T.m_HookLength, T.m_HookFireSpeed, T.m_GunCurvature, T.m_GunSpeed, T.m_GunLifetime,
			T.m_GrenadeCurvature, T.m_GrenadeSpeed, T.m_GrenadeLifetime, T.m_LaserReach, T.m_LaserBounceNum, T.m_LaserBounceCost,
			T.m_ShotgunCurvature, T.m_ShotgunSpeed, T.m_ShotgunLifetime, T.m_GroundJumpImpulse, T.m_AirJumpImpulse});
	}, this);
	m_Platform.Register("world.objects", "number->numbers", "", "Snapshot objects (up to 512). 1 lasers: id, from x/y, to x/y, start tick, type, owner. 2 projectiles: id, start x/y, velocity x/y, tick, type, owner, explosive, freeze, curvature, speed. 3 pickups: id, x/y, type, subtype. 4 events: kind (1 hammer hit, 2 explosion, 3 spawn, 4 death, 5 finish, 6 damage, 7 birthday), x/y, detail (victim ID or damage angle, else -1). Read once per tick.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		auto &Game = Self.m_Game;
		if(!Self.InWorld() || !Index(pCall->args[0].number - 1, 4))
			return Self.Values({});
		const int Kind = int(pCall->args[0].number);
		const auto *pSnap = Game.Client()->ConnectionSnapshot(g_Config.m_ClDummy);
		if(!pSnap)
			return Self.Values({});
		// 只复制解包过且长度匹配的数字，不暴露快照地址或信任服务器发来的任意大小。
		size_t Count = 0;
		int Items = 0;
		const auto Append = [&](std::initializer_list<double> Values) {
			std::copy(Values.begin(), Values.end(), Self.m_aResult.data() + Count);
			Count += Values.size();
			++Items;
		};
		static_assert(512 * 12 <= std::tuple_size_v<decltype(Self.m_aResult)>);
		for(int i = 0; i < pSnap->NumItems() && Items < 512; ++i)
		{
			const auto *pItem = pSnap->GetItem(i);
			const int Type = pSnap->GetItemType(i);
			const int Size = Game.GetNetObjHandler()->GetUnpackedObjSize(Type);
			if(Size <= 0 || pSnap->GetItemSize(i) < Size)
				continue;
			const auto *pData = pItem->Data();
			const double Id = pItem->Id();
			if(Kind == 1 && (Type == NETOBJTYPE_LASER || Type == NETOBJTYPE_DDNETLASER))
			{
				const auto L = ExtractLaserInfo(Type, pData, &Game.m_GameWorld, nullptr);
				Append({Id, L.m_From.x, L.m_From.y, L.m_To.x, L.m_To.y, double(L.m_StartTick), L.m_ExtraInfo ? double(L.m_Type) : -1., L.m_ExtraInfo ? double(L.m_Owner) : -1.});
			}
			else if(Kind == 2 && (Type == NETOBJTYPE_PROJECTILE || Type == NETOBJTYPE_DDRACEPROJECTILE || Type == NETOBJTYPE_DDNETPROJECTILE))
			{
				const auto P = ExtractProjectileInfo(Type, pData, &Game.m_GameWorld, nullptr);
				if(!Index(P.m_TuneZone, 256))
					continue;
				const auto &T = *Game.GetTuning(P.m_TuneZone);
				const bool Grenade = P.m_Type == WEAPON_GRENADE;
				const bool Shotgun = P.m_Type == WEAPON_SHOTGUN;
				Append({Id, P.m_StartPos.x, P.m_StartPos.y, P.m_StartVel.x, P.m_StartVel.y, double(P.m_StartTick), double(P.m_Type),
					P.m_ExtraInfo ? double(P.m_Owner) : -1., double(P.m_Explosive), double(P.m_Freeze),
					Grenade ? T.m_GrenadeCurvature : Shotgun ? T.m_ShotgunCurvature : T.m_GunCurvature,
					Grenade ? T.m_GrenadeSpeed : Shotgun ? T.m_ShotgunSpeed : T.m_GunSpeed});
			}
			else if(Kind == 3 && (Type == NETOBJTYPE_PICKUP || Type == NETOBJTYPE_DDNETPICKUP))
			{
				const auto P = ExtractPickupInfo(Type, pData, nullptr);
				Append({Id, P.m_Pos.x, P.m_Pos.y, double(P.m_Type), double(P.m_Subtype)});
			}
			else if(Kind == 4)
			{
				// 服务器命中事件不含攻击者，不能把距离最近的角色当作确定的来源。
				int Event = 0, Detail = -1;
				switch(Type)
				{
				case NETEVENTTYPE_HAMMERHIT: Event = 1; break;
				case NETEVENTTYPE_EXPLOSION: Event = 2; break;
				case NETEVENTTYPE_SPAWN: Event = 3; break;
				case NETEVENTTYPE_DEATH:
					Event = 4;
					Detail = reinterpret_cast<const CNetEvent_Death *>(pData)->m_ClientId;
					break;
				case NETEVENTTYPE_FINISH: Event = 5; break;
				case NETEVENTTYPE_DAMAGEIND:
					Event = 6;
					Detail = reinterpret_cast<const CNetEvent_DamageInd *>(pData)->m_Angle;
					break;
				case NETEVENTTYPE_BIRTHDAY: Event = 7; break;
				default: continue;
				}
				const auto *pCommon = reinterpret_cast<const CNetEvent_Common *>(pData);
				Append({double(Event), double(pCommon->m_X), double(pCommon->m_Y), double(Detail)});
			}
		}
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	const auto DrawTee = [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_Drawing || Self.m_Panel.m_pOwner || Self.m_ScreenDraw || !Self.InWorld() ||
			!Fits(p[1].number) || !Fits(p[2].number) ||
			!(p[3].number >= 1 && p[3].number <= 512) || !Fits(p[4].number) || !Fits(p[5].number) ||
			!Index(p[6].number, 6) || !(p[7].number >= 0 && p[7].number <= 1))
			return TwBool(false);
		CTeeRenderInfo Info;
		if(p[0].type == TW_STRING)
		{
			std::array<char, MAX_SKIN_LENGTH> Name{};
			if(!Self.LocalSkinName(p[0], Name))
				return TwBool(false);
			const auto *pSkin = Self.m_Game.m_Skins.RequestLocalSkin(Name.data());
			if(!pSkin)
				return TwBool(false);
			Info.Apply(pSkin);
		}
		else
		{
			if(!Index(p[0].number, MAX_CLIENTS))
				return TwBool(false);
			const auto &Client = Self.m_Game.m_aClients[int(p[0].number)];
			if(!Client.m_Active || !Client.m_pSkinInfo)
				return TwBool(false);
			Info = Client.m_RenderInfo;
		}
		Info.m_Size = float(p[3].number);
		const vec2 Look(float(p[4].number), float(p[5].number));
		const vec2 Direction = length(Look) > 0.001f ? normalize(Look) : vec2(1, 0);
		CCanvas Canvas(Self, pCall->caller);
		Self.m_Game.RenderTools()->RenderTee(CAnimState::GetIdle(), &Info, int(p[6].number), Direction,
			vec2(float(p[1].number), float(p[2].number)), float(p[7].number));
		return TwBool(true);
	};
	m_Platform.Register("draw.tee", "number,number,number,number,number,number,number,number->bool", "", "Draw an existing player's tee in the world only: ID, x, y, size, look x/y, emote (0..5), opacity (0..1). No asset loads.", DrawTee, this);
	m_Platform.Register("draw.local_tee", "string,number,number,number,number,number,number,number->bool", "assets.skin", "Like draw.tee with an indexed local 0.6 skin name in place of player ID. Returns false until loaded. Never downloads a skin.", DrawTee, this);
}
}
