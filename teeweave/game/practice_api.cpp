#include "bridge.h"

#include <base/time.h>
#include <engine/console.h>
#include <engine/shared/config.h>
#include <game/client/gameclient.h>

namespace tw
{
void CBridge::StopPractice()
{
	if(m_Practice.Active())
	{
		m_Practice.Stop(m_Game);
		m_LastPractice = time_get();
	}
}

void CBridge::RegisterPractice()
{
	m_Game.Console()->Register("tw_practice_exit", "", CFGFLAG_CLIENT, [](IConsole::IResult *, void *pOwner) {
		static_cast<CBridge *>(pOwner)->StopPractice();
	}, this, "Return input to the real player. Use tw_disable ID to turn off a practice mod.");
	m_Platform.Event("practice.kill", "", "game.practice", "Kill command intercepted while your practice world owns controls. The real player is not killed.");
	m_Platform.Register("practice.begin", "bool->bool", "game.practice", "Start a private simulation from the local character (true includes the connected dummy). Exclusive. Online server keeps running.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(Self.m_Practice.Active() || !Self.Playing() || Self.m_pControl || Self.m_Drawing ||
			(Self.m_LastPractice && time_get() - Self.m_LastPractice < time_freq() / 2))
			return TwBool(false);
		Self.m_LastPractice = time_get();
		return TwBool(Self.m_Practice.Begin(Self.m_Game, pCall->caller, pCall->args[0].number != 0.));
	}, this);
	m_Platform.Register("practice.stop", "->bool", "game.practice", "End your practice session. Drops all local slots and releases input.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Practice.Owns(pCall->caller) || Self.m_pControl)
			return TwBool(false);
		Self.StopPractice();
		return TwBool(true);
	}, this);
	m_Platform.Register("practice.active", "->bool", "game.practice", "Whether this mod owns the local practice simulation.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->m_Practice.Owns(pCall->caller));
	}, this);
	m_Platform.Register("practice.share_track", "bool->bool", "game.practice", "Owner opt-in for practice.observe. Disabled by default. Clearing, restoring or moving starts another take.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		if(!Sim.Owns(pCall->caller))
			return TwBool(false);
		Sim.ShareTrack(pCall->args[0].number != 0.);
		return TwBool(true);
	}, this);
	m_Platform.Register("practice.track", "->numbers", "practice.observe", "With owner consent: take, simulation tick, then rows of connection, ID, x/y, vx/vy, weapon, hook state, hook x/y, frozen. Empty if unavailable.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const size_t Size = Self.m_Practice.Track(Self.m_aResult.data());
		return TwNumbers(Self.m_aResult.data(), Size);
	}, this);
	m_Platform.Register("practice.share_rescue", "bool->bool", "game.practice", "Owner opt-in for practice.assist during this local session. Starts off and resets on exit.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		if(!Sim.Owns(pCall->caller))
			return TwBool(false);
		Sim.ShareRescue(pCall->args[0].number != 0.);
		return TwBool(true);
	}, this);
	m_Platform.Register("practice.rescue_target", "->numbers", "practice.assist", "With local practice owner consent: controlled ID, x/y, simulation tick, frozen flag. Empty otherwise.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto Count = Self.m_Practice.ReadRescue(Self.m_aResult.data());
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("practice.rescue", "number,number,number->bool", "practice.assist", "With owner consent: move frozen local practice character ID to clear x/y within 96 tiles. No server actions.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		return TwBool(Self.Playing() && !Self.m_pControl && !Self.m_Drawing &&
			Index(p[0].number, MAX_CLIENTS) && Fits(p[1].number) && Fits(p[2].number) &&
			Self.m_Practice.Rescue(int(p[0].number), float(p[1].number), float(p[2].number)));
	}, this);
	m_Platform.Register("practice.save", "number->bool", "game.practice", "Save state in RAM to slot 1..4, at most one copy operation per input tick.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		const double Slot = pCall->args[0].number;
		return TwBool(Sim.Owns(pCall->caller) && Index(Slot - 1, 4) && Sim.Save(int(Slot)));
	}, this);
	m_Platform.Register("practice.restore", "number->bool", "game.practice", "Restore slot 0 (entry) or a saved slot 1..4. Does not rewind the real server.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		const double Slot = pCall->args[0].number;
		return TwBool(Sim.Owns(pCall->caller) && Index(Slot, 5) && Sim.Restore(int(Slot)));
	}, this);
	m_Platform.Register("practice.swap", "->bool", "game.practice", "Switch input between the two practice characters only.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		return TwBool(Sim.Owns(pCall->caller) && Sim.ChangeTee());
	}, this);
	m_Platform.Register("practice.move", "number,number,bool->bool", "game.practice", "Move your practice tee to a clear world position, optionally retaining velocity.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		const auto *p = pCall->args;
		return TwBool(Sim.Owns(pCall->caller) && Fits(p[0].number) && Fits(p[1].number) &&
			Sim.Move(float(p[0].number), float(p[1].number), p[2].number != 0.));
	}, this);
	m_Platform.Register("practice.equip", "number->bool", "game.practice", "Give and select a weapon 0..4 in the local simulation only.", [](void *pUser, const TwCall *pCall) {
		auto &Sim = static_cast<CBridge *>(pUser)->m_Practice;
		return TwBool(Sim.Owns(pCall->caller) && Index(pCall->args[0].number, 5) && Sim.Equip(int(pCall->args[0].number)));
	}, this);
	m_Platform.Register("practice.player", "number->numbers", "game.practice", "Slot 0 (main) or 1 (dummy) -> ID, x/y, vx/vy, weapon, hook state, hook x/y, freeze ticks, jump bits, controlled, local tick, grounded, tele checkpoint. Empty for other owners.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Practice.Owns(pCall->caller) || !Index(pCall->args[0].number, NUM_DUMMIES))
			return Self.Values({});
		const size_t Size = Self.m_Practice.Read(int(pCall->args[0].number), Self.m_aResult.data());
		return TwNumbers(Self.m_aResult.data(), Size);
	}, this);
	m_Platform.Register("practice.items", "->numbers", "game.practice", "Private shots, rows of type (0 projectile, 1 laser), from x/y, to x/y.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Practice.Owns(pCall->caller))
			return Self.Values({});
		const size_t Size = Self.m_Practice.Items(Self.m_aResult.data(), Self.m_aResult.size());
		return TwNumbers(Self.m_aResult.data(), Size);
	}, this);
}
}
