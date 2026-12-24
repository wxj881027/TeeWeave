#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <engine/shared/config.h>
#include <game/client/gameclient.h>

namespace tw
{
namespace
{
bool CanConnect(IClient *pClient)
{
	return pClient->DummyAllowed() && !pClient->DummyConnected() && !pClient->DummyConnecting() && !pClient->DummyConnectingDelayed();
}

bool Eligible(CGameClient &Game, int Conn, bool Rescue)
{
	const int Id = Game.m_aLocalIds[Conn];
	const auto &Snap = Game.m_Snap;
	if(Id < 0 || Id >= MAX_CLIENTS || !Snap.m_apPlayerInfos[Id] || Snap.m_apPlayerInfos[Id]->m_Team == TEAM_SPECTATORS)
		return false;
	const auto &Player = Game.m_aClients[Id];
	if(!Rescue)
		return Player.m_Spec || Player.m_Paused;
	const auto &Char = Snap.m_aCharacters[Id];
	return !Player.m_Spec && !Player.m_Paused && Char.m_Active && Char.m_HasExtendedData &&
		(Char.m_ExtendedData.m_Flags & CHARACTERFLAG_PRACTICE_MODE) != 0;
}
}

void CBridge::ClearPending()
{
	m_Emote.Clear();
	m_Kill.Clear();
	m_ConnectDummy.Clear();
}

void CBridge::ApplyActions()
{
	if(!Playing() || m_Practice.Active())
		return;
	const int64_t Now = time_get();
	if(m_ConnectDummy.Resolve(m_Platform, false) && CanConnect(m_Game.Client()) && (!m_LastConnect || Now - m_LastConnect >= time_freq() * 15))
	{
		m_LastConnect = Now;
		m_Game.Client()->DummyConnect();
	}
	if(!m_Game.m_Snap.m_pLocalCharacter || m_Game.m_Snap.m_SpecInfo.m_Active)
		return;
	const int Emote = m_Emote.Resolve(m_Platform, -1);
	if(Emote >= 0 && (!m_LastEmote || Now - m_LastEmote >= 2 * time_freq()))
	{
		m_LastEmote = Now;
		m_Game.m_Emoticon.Emote(Emote);
	}
	// 自动请求不得在一帧内重复撞击按键确认计数器，也不能连带另一连接。
	if(m_Kill.Resolve(m_Platform, -1) == m_Game.m_Snap.m_LocalClientId &&
		m_Game.m_Snap.m_LocalClientId >= 0 && !g_Config.m_ClDummyCopyMoves &&
		(!m_LastKill || Now - m_LastKill >= 5 * time_freq()))
	{
		m_LastKill = Now;
		if(!BlockKill() && !m_Practice.Active())
			m_Game.SendKill();
	}
}

void CBridge::RegisterActions()
{
	m_Platform.Register("chat.dismiss", "->bool", "chat.dismiss", "During tick request closing the focused game chat without sending. Drafts stay private per channel. Returns request acceptance, not chat state.", [](void *pUser, const TwCall *pCall) {
		auto *pRequest = static_cast<CBridge *>(pUser)->m_pDismiss;
		return TwBool(pRequest && pRequest->Set(pCall->caller, true));
	}, this);
	m_Platform.Register("game.unspec", "number->bool", "game.spectate", "Send /spec only for a currently spectating or paused tee (0 main, 1 dummy). Shares the per-connection message limit.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Conn = pCall->args[0].number;
		return TwBool(Self.Playing() && !Self.m_Practice.Active() && Index(Conn, NUM_DUMMIES) &&
			Eligible(Self.m_Game, int(Conn), false) && Self.SendAction(int(Conn), "/spec"));
	}, this);
	m_Platform.Register("game.rescue", "number->bool", "game.rescue", "Send /r on an active server practice tee (0 main, 1 dummy). Shares the per-connection message limit.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Conn = pCall->args[0].number;
		return TwBool(Self.Playing() && !Self.m_Practice.Active() && Index(Conn, NUM_DUMMIES) &&
			Eligible(Self.m_Game, int(Conn), true) && Self.SendAction(int(Conn), "/r"));
	}, this);
	m_Platform.Register("game.practice_move", "number,number,number->bool", "game.practice_move", "Send /tpxy for the currently controlled ID in a confirmed server practice team. World x/y only, no local practice, no free-form commands.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const int Conn = g_Config.m_ClDummy;
		const auto *p = pCall->args;
		if(!Self.Playing() || Self.m_Practice.Active() || !Eligible(Self.m_Game, Conn, true) ||
			p[0].number != Self.m_Game.m_aLocalIds[Conn] || !Fits(p[1].number) || !Fits(p[2].number))
			return TwBool(false);
		const auto *pCollision = Self.m_Game.Collision();
		const vec2 Target(float(p[1].number), float(p[2].number));
		if(Target.x < 0 || Target.y < 0 || Target.x >= pCollision->GetWidth() * 32.f || Target.y >= pCollision->GetHeight() * 32.f ||
			pCollision->TestBox(Target, CCharacterCore::PhysicalSizeVec2()))
			return TwBool(false);
		char aCommand[96];
		str_format(aCommand, sizeof(aCommand), "/tpxy %.4f %.4f", Target.x / 32.f, Target.y / 32.f);
		return TwBool(Self.SendAction(Conn, aCommand));
	}, this);
	m_Platform.Register("game.kill", "->bool", "game.kill", "Request a kill of the active tee. Subject to guard, focus, five-second cooldown, no local practice or copy moves.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Snap = Self.m_Game.m_Snap;
		return TwBool(Self.Playing() && !Self.m_pKill && !Self.m_Practice.Active() && !g_Config.m_ClDummyCopyMoves &&
			Snap.m_pLocalCharacter && !Snap.m_SpecInfo.m_Active && Self.m_Kill.Set(pCall->caller, Snap.m_LocalClientId));
	}, this);
	m_Platform.Register("game.emote", "number->bool", "game.emote", "Request a public emoticon 0..15. Copy moves applies. Two-second cooldown.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Emote = pCall->args[0].number;
		return TwBool(Self.Playing() && !Self.m_Practice.Active() && Index(Emote, NUM_EMOTICONS) &&
			Self.m_Emote.Set(pCall->caller, int(Emote)));
	}, this);
	m_Platform.Register("game.connect_dummy", "->bool", "network.dummy", "Request one dummy connection to the current server, only when allowed, no more than once in 15 seconds.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwBool(Self.Playing() && !Self.m_Practice.Active() && CanConnect(Self.m_Game.Client()) &&
			(!Self.m_LastConnect || time_get() - Self.m_LastConnect >= time_freq() * 15) && Self.m_ConnectDummy.Set(pCall->caller, true));
	}, this);
}
}
