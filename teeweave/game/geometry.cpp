#include "bridge.h"

#include <engine/shared/config.h>
#include <generated/client_data.h>
#include <game/client/gameclient.h>
#include <game/client/prediction/entities/character.h>
#include <game/collision.h>
#include <game/mapitems.h>

namespace tw
{
void CBridge::RegisterGeometry()
{
	m_Platform.Register("map.region", "number,number,number,number,number->numbers", "", "Left, top, width, height in tiles, layer. At most 8192 cells, row-major, zero outside map. Layer 0 bytes low to high: game, front, tele type, tele number. 1: switch type, switch number, delay, speedup type. 2: static move restrictions (left 1, right 2, up 4, down 8). 3: tune zone, game flags, front flags.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap || !Index(p[4].number, 4) || !Index(p[2].number - 1, 8192) || !Index(p[3].number - 1, 8192) ||
			!Index(p[0].number + 16777216., 33554433) || !Index(p[1].number + 16777216., 33554433) ||
			p[2].number * p[3].number > Self.m_aResult.size())
			return Self.Values({});
		const int Left = int(p[0].number), Top = int(p[1].number), W = int(p[2].number), H = int(p[3].number), Layer = int(p[4].number);
		const auto *pCollision = Self.m_Game.Collision();
		const int Width = pCollision->GetWidth(), Height = pCollision->GetHeight();
		if(int64_t(Width) * Height > INT32_MAX)
			return Self.Values({});
		const auto *pTele = pCollision->TeleLayer();
		const auto *pSpeed = pCollision->SpeedupLayer();
		size_t Count = 0;
		for(int y = Top; y < Top + H; ++y)
			for(int x = Left; x < Left + W; ++x)
			{
				uint32_t Packed = 0;
				if(x >= 0 && y >= 0 && x < Width && y < Height)
				{
					const int Id = y * Width + x;
					if(Layer == 0)
					{
						Packed = pCollision->GetTileIndex(Id) | (uint32_t(pCollision->GetFrontTileIndex(Id)) << 8);
						if(pTele)
							Packed |= (uint32_t(pTele[Id].m_Type) << 16) | (uint32_t(pTele[Id].m_Number) << 24);
					}
					else if(Layer == 1)
					{
						Packed = pCollision->GetSwitchType(Id) | (uint32_t(pCollision->GetSwitchNumber(Id)) << 8) |
							(uint32_t(pCollision->GetSwitchDelay(Id)) << 16);
						if(pSpeed && pSpeed[Id].m_Force)
							Packed |= uint32_t(pSpeed[Id].m_Type) << 24;
					}
					else if(Layer == 3)
						Packed = pCollision->IsTune(Id) | (uint32_t(pCollision->GetTileFlags(Id)) << 8) | (uint32_t(pCollision->GetFrontTileFlags(Id)) << 16);
					else if(x < 524288 && y < 524288)
						Packed = pCollision->GetMoveRestrictions(vec2(x * 32.f + 16.f, y * 32.f + 16.f));
				}
				Self.m_aResult[Count++] = double(Packed);
			}
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);

	m_Platform.Register("map.speedup", "number,number->numbers", "", "World x/y -> direction x/y, force, max speed, type of speedup. Empty on other tiles.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap || !Fits(p[0].number) || !Fits(p[1].number))
			return Self.Values({});
		const auto *pCollision = Self.m_Game.Collision();
		const int Id = pCollision->GetPureMapIndex(float(p[0].number), float(p[1].number));
		if(!pCollision->IsSpeedup(Id))
			return Self.Values({});
		vec2 Dir;
		int Force = 0, MaxSpeed = 0, Type = 0;
		pCollision->GetSpeedup(Id, &Dir, &Force, &MaxSpeed, &Type);
		return Self.Values({Dir.x, Dir.y, double(Force), double(MaxSpeed), double(Type)});
	}, this);

	m_Platform.Register("map.trace", "number,number,number,number,number->numbers", "", "World x/y to x/y (<=8192), 0 solid, 1 hook, 2 weapon -> tile, hit x/y, last clear x/y, tele number, reflected direction x/y. Stops at portal.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap || !Index(p[4].number, 3) || !Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number) || !Fits(p[3].number))
			return Self.Values({});
		const vec2 A{float(p[0].number), float(p[1].number)}, B{float(p[2].number), float(p[3].number)};
		if(distance(A, B) > 8192.f)
			return Self.Values({});
		auto *pCollision = Self.m_Game.Collision();
		int Tele = 0;
		vec2 Hit = B, Before = B;
		const int Tile = p[4].number == 1 ? pCollision->IntersectLineTeleHook(A, B, &Hit, &Before, &Tele) :
			p[4].number == 2 ? pCollision->IntersectLineTeleWeapon(A, B, &Hit, &Before, &Tele) :
					   pCollision->IntersectLine(A, B, &Hit, &Before);
		vec2 Vel = direction(0.f);
		if(distance(A, B) > 0.001f)
			Vel = normalize(B - A);
		if(Tile && !Tele)
		{
			vec2 Pos = Before;
			Vel *= 4.f;
			pCollision->MovePoint(&Pos, &Vel, 1.f, nullptr);
			Vel = normalize(Vel);
		}
		return Self.Values({double(Tile), Hit.x, Hit.y, Before.x, Before.y, double(Tele), Vel.x, Vel.y});
	}, this);
	m_Platform.Register("map.move_box", "number,number,number,number,number,number,number->numbers", "", "Local collision query: x,y,vx,vy, square side, bounce x,y -> new x,y,vx,vy,grounded. Max 256 per axis, side 1..128, bounce 0..1.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap || !Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number, 256) || !Fits(p[3].number, 256) ||
			!Fits(p[4].number, 128) || p[4].number < 1 || !Fits(p[5].number, 1) || !Fits(p[6].number, 1) || p[5].number < 0 || p[6].number < 0)
			return Self.Values({});
		vec2 Pos{float(p[0].number), float(p[1].number)}, Vel{float(p[2].number), float(p[3].number)};
		bool Ground = false;
		Self.m_Game.Collision()->MoveBox(&Pos, &Vel, vec2(float(p[4].number), float(p[4].number)), vec2(float(p[5].number), float(p[6].number)), &Ground);
		return Self.Values({Pos.x, Pos.y, Vel.x, Vel.y, double(Ground)});
	}, this);
	m_Platform.Register("world.checkpoint", "number->number", "", "Player ID -> active tele checkpoint or -1 when unavailable.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return TwNumber(-1);
		const int Id = int(pCall->args[0].number);
		const auto &Char = Self.m_Game.m_Snap.m_aCharacters[Id];
		if(!Char.m_Active)
			return TwNumber(-1);
		if(Char.m_HasExtendedData)
			return TwNumber(Char.m_ExtendedData.m_TeleCheckpoint);
		auto *pChar = Self.m_Game.m_GameWorld.GetCharacterById(Id);
		return TwNumber(pChar ? pChar->m_TeleCheckpoint : -1);
	}, this);
	m_Platform.Register("world.project", "number,number,number,bool,bool,number,number->numbers", "", "Independent character core, constant input: ID, 1..96 steps, direction (-1..1), jump, hook, aim x/y. Rows of x/y, vx/vy, jump bits, hook state, hook x/y, flags (1 ground, 2 freeze, 4 death, 8 tele, 16 speedup, 32 finish, 64 tuning change). Stops on special tiles. No weapons, contacts or server side effects. Empty if hooked, frozen or over 2048 requested steps per snapshot.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.InWorld() || !Index(p[0].number, MAX_CLIENTS) || !Index(p[1].number - 1, 96) ||
			!Index(p[2].number + 1, 3) || !Fits(p[5].number, 4096) || !Fits(p[6].number, 4096) ||
			!Self.m_Game.m_Snap.m_aCharacters[int(p[0].number)].m_Active)
			return Self.Values({});
		CNetObj_PlayerInput Input{};
		Input.m_Direction = int(p[2].number);
		Input.m_Jump = p[3].number != 0.;
		Input.m_Hook = p[4].number != 0.;
		Input.m_TargetX = int(std::round(p[5].number));
		Input.m_TargetY = int(std::round(p[6].number));
		if(!Input.m_TargetX && !Input.m_TargetY)
			Input.m_TargetY = -1;
		const size_t Count = Self.m_Preview.Trace(Self.m_Game, int(p[0].number), int(p[1].number), Input, Self.m_aResult.data());
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("world.motion", "number->numbers", "", "Movement tuning for map zone 0..255, or -1 for the controlled connection: gravity, ground speed/accel/friction, air speed/accel/friction, velocity ramp start/range/curvature.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Zone = pCall->args[0].number;
		if(!Self.InWorld() || (Zone != -1. && !Index(Zone, TuneZone::NUM)))
			return Self.Values({});
		const auto &T = Zone == -1. ? Self.m_Game.m_aTuning[g_Config.m_ClDummy] : *Self.m_Game.GetTuning(int(Zone));
		return Self.Values({T.m_Gravity, T.m_GroundControlSpeed, T.m_GroundControlAccel, T.m_GroundFriction, T.m_AirControlSpeed,
			T.m_AirControlAccel, T.m_AirFriction, T.m_VelrampStart, T.m_VelrampRange, T.m_VelrampCurvature});
	}, this);
	m_Platform.Register("world.physics", "->numbers", "", "Character physical size, ninja movement ticks, ninja velocity, horizontal and vertical bounce, player collision, player hooking, ground speed/acceleration/friction and air speed/acceleration/friction.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld())
			return Self.Values({});
		const auto &T = Self.m_Game.m_aTuning[g_Config.m_ClDummy];
		const auto &Ninja = g_pData->m_Weapons.m_Ninja;
		return Self.Values({CCharacterCore::PhysicalSize(), double(Ninja.m_Movetime * Self.m_Game.Client()->GameTickSpeed() / 1000),
			double(Ninja.m_Velocity), T.m_GroundElasticityX, T.m_GroundElasticityY, T.m_PlayerCollision, T.m_PlayerHooking,
			T.m_GroundControlSpeed, T.m_GroundControlAccel, T.m_GroundFriction, T.m_AirControlSpeed, T.m_AirControlAccel, T.m_AirFriction});
	}, this);
}
}
