#include "bridge.h"

#include <base/net.h>
#include <base/str.h>
#include <base/time.h>
#include <engine/client/serverbrowser_http.h>
#include <engine/serverbrowser.h>
#include <engine/shared/config.h>
#include <game/client/gameclient.h>

#include <charconv>
#include <cstring>

namespace tw
{
namespace
{
bool SameEndpoint(NETADDR A, NETADDR B)
{
	A.type &= ~NETTYPE_TW7;
	B.type &= ~NETTYPE_TW7;
	return A == B;
}

bool PublicEndpoint(const NETADDR &Address)
{
	const auto Family = Address.type & ~NETTYPE_TW7;
	if(!Address.port || (Family != NETTYPE_IPV4 && Family != NETTYPE_IPV6) || net_addr_is_local(&Address))
		return false;
	const auto *pIp = Address.ip;
	// IPv6 只选全球单播地址，排除本机映射地址、组播和链路本地地址。
	if(Family == NETTYPE_IPV6)
		return (pIp[0] & 0xe0) == 0x20 && !(pIp[0] == 0x20 && pIp[1] == 1 && pIp[2] == 0x0d && pIp[3] == 0xb8);
	return pIp[0] > 0 && pIp[0] < 224 &&
		!(pIp[0] == 100 && pIp[1] >= 64 && pIp[1] <= 127) &&
		!(pIp[0] == 169 && pIp[1] == 254) &&
		!(pIp[0] == 198 && (pIp[1] == 18 || pIp[1] == 19));
}

SFollowResult FindPlayer(const IServerBrowserHttp &Directory, const SFollowTarget &Target, const NETADDR *pCurrent, int NetTypes)
{
	CFollowSearch Search;
	for(int i = 0; i < Directory.NumServers(); ++i)
	{
		const auto &Server = Directory.Server(i);
		for(const auto &Player : Server.m_vClients)
		{
			if(!Target.Matches(Player.m_aName, Player.m_aClan))
				continue;
			bool Same = false;
			char aAddress[NETADDR_URL_MAXSTRSIZE] = {};
			for(int n = 0; n < Server.m_NumAddresses; ++n)
			{
				const auto &Addr = Server.m_aAddresses[n];
				Same |= pCurrent && SameEndpoint(Addr, *pCurrent);
				if(!aAddress[0] && (Addr.type & NetTypes & NETTYPE_ALL) && PublicEndpoint(Addr))
					net_addr_url_str(&Addr, aAddress, sizeof(aAddress), true);
			}
			Search.Add(Same, Server.m_NumClients >= Server.m_MaxClients, (Server.m_Flags & SERVER_FLAG_PASSWORD) != 0, aAddress);
		}
	}
	return Search.Result();
}

bool IsLocal(const CGameClient &Game, int Id)
{
	return Id == Game.m_aLocalIds[0] || Id == Game.m_aLocalIds[1];
}
}

bool CBridge::SelectFollow(const char *pOwner)
{
	// 只能使用玩家这次在设置页或 tw_text 选定的名字或当前服 ID。脚本无法换目标或传入地址。
	if(!m_pPlayerText || str_comp(pOwner, m_pPlayerText->m_pOwner))
		return false;
	const char *pValue = m_pPlayerText->m_pValue;
	auto *pClient = m_Game.Client();
	const bool Online = pClient->State() == IClient::STATE_ONLINE;
	if((!Online && pClient->State() != IClient::STATE_OFFLINE) || !pValue[0])
		return false;
	SFollowTarget Target;
	if(!str_comp(m_pPlayerText->m_pKey, "player"))
	{
		int Id = -1;
		const char *pEnd = pValue + std::strlen(pValue);
		const auto Parse = std::from_chars(pValue, pEnd, Id);
		if(!Online || Parse.ec != std::errc{} || Parse.ptr != pEnd || Id < 0 || Id >= MAX_CLIENTS ||
			IsLocal(m_Game, Id) || !m_Game.m_Snap.m_apPlayerInfos[Id] || !m_Game.m_aClients[Id].m_Active)
			return false;
		const auto &Player = m_Game.m_aClients[Id];
		Target = {Player.m_aName, g_Config.m_ClFriendsIgnoreClan ? "" : Player.m_aClan};
	}
	else if(!str_comp(m_pPlayerText->m_pKey, "follow") && str_comp(pValue, "-") && std::strlen(pValue) < MAX_NAME_LENGTH)
		Target.m_Name = pValue;
	else
		return false;
	if(Target.m_Name.empty() || Target.Matches(pClient->PlayerName(), g_Config.m_PlayerClan) ||
		Target.Matches(pClient->DummyName(), g_Config.m_ClDummyClan))
		return false;
	if(Online)
		for(const int Id : m_Game.m_aLocalIds)
			if(Id >= 0 && Id < MAX_CLIENTS && m_Game.m_aClients[Id].m_Active &&
				Target.Matches(m_Game.m_aClients[Id].m_aName, m_Game.m_aClients[Id].m_aClan))
				return false;
	const auto *pDirectory = m_Game.ServerBrowser()->HttpDirectory();
	if(!pDirectory)
		return false;
	m_Follow = {pOwner, std::move(Target), {}, pDirectory->Generation(), 0.};
	m_pPlayerText->m_FollowSelected = true;
	return true;
}

void CBridge::FollowState(int NewState, int OldState)
{
	if(m_Follow.m_Owner.empty() || m_AutoConnecting)
		return;
	// 手动断开或另选服务器会结束跟随。地图加载和由跟随发起的换服保留已选目标。
	if(NewState == IClient::STATE_OFFLINE || NewState >= IClient::STATE_DEMOPLAYBACK ||
		(NewState == IClient::STATE_CONNECTING && OldState == IClient::STATE_OFFLINE))
		m_Follow = {};
}

void CBridge::UpdateFollow()
{
	if(m_Follow.m_Owner.empty() || !m_Running)
		return;
	const double Now = time_get() / static_cast<double>(time_freq());
	if(Now < m_Follow.m_NextUpdate)
		return;
	m_Follow.m_NextUpdate = Now + 0.25;
	auto *pClient = m_Game.Client();
	const bool Online = pClient->State() == IClient::STATE_ONLINE;
	auto *pDirectory = m_Game.ServerBrowser()->HttpDirectory();
	if(!m_Platform.Active(m_Follow.m_Owner.c_str()) || !pDirectory)
	{
		m_Follow = {};
		return;
	}
	if((!Online && pClient->State() != IClient::STATE_OFFLINE) || (Online && !m_Game.m_Snap.m_pLocalInfo))
		return;

	bool Together = false;
	if(Online)
		for(int Id = 0; Id < MAX_CLIENTS; ++Id)
		{
			const auto &Player = m_Game.m_aClients[Id];
			if(!Player.m_Active || !m_Game.m_Snap.m_apPlayerInfos[Id] || !m_Follow.m_Target.Matches(Player.m_aName, Player.m_aClan))
				continue;
			if(IsLocal(m_Game, Id))
			{
				m_Follow = {};
				return;
			}
			Together = true;
		}

	auto &Session = m_Follow.m_Session;
	if(Together)
	{
		m_Follow.m_Generation = pDirectory->Generation();
		Session.Observe({EFollow::TOGETHER, {}}, Now);
	}
	else
	{
		if(m_Follow.m_Generation != pDirectory->Generation())
		{
			m_Follow.m_Generation = pDirectory->Generation();
			Session.Observe(pDirectory->RecentPublicList() ?
				FindPlayer(*pDirectory, m_Follow.m_Target, Online ? &pClient->ServerAddress() : nullptr, pClient->AvailableNetTypes()) :
				SFollowResult{}, Now);
		}
		if(!pDirectory->IsRefreshing() && Now >= m_NextDirectoryRequest)
		{
			m_NextDirectoryRequest = Now + 7.;
			pDirectory->Refresh();
		}
		if(pDirectory->IsError())
			Session.Observe({}, Now);
	}

	// 连接会同步触发 Reset 和脚本事件，只能在本次分发完成后执行。
	bool Requested = false;
	const std::string Owner = m_Follow.m_Owner;
	m_pFollowRequest = &Requested;
	m_Platform.EmitTo(Owner, "follow.update", {TwNumber(static_cast<int>(Session.State(Now))), TwNumber(Session.Age(Now))}, &m_Context);
	m_pFollowRequest = nullptr;
	const auto Address = Session.Take(time_get() / static_cast<double>(time_freq()), Requested, m_Follow.m_Owner == Owner && m_Platform.Active(Owner.c_str()));
	if(Address.empty())
		return;
	m_AutoConnecting = true;
	pClient->ConnectPublic(Address.c_str());
	m_AutoConnecting = false;
	if(pClient->State() == IClient::STATE_OFFLINE)
		m_Follow = {};
}

void CBridge::RegisterFollow()
{
	m_Platform.Event("follow.update", "number,number", "network.follow", "Only for the selected mod. State 0 waiting, 1 together, 2 ambiguous, 3 full, 4 password, 5 available. Second argument is seconds at that destination.");
	m_Platform.Register("follow.watch", "->bool", "network.follow", "Select the player explicitly entered in settings or tw_text ID follow NAME or tw_text ID player NUMBER. No arbitrary addresses.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->SelectFollow(pCall->caller));
	}, this);
	m_Platform.Register("follow.stop", "->bool", "network.follow", "Cancel your current selection.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(Self.m_Follow.m_Owner != pCall->caller)
			return TwBool(false);
		Self.m_Follow = {};
		return TwBool(true);
	}, this);
	m_Platform.Register("follow.connect", "->bool", "network.follow", "During follow.update, request a switch to the unique available public server. This disconnects you and your dummy even during a race.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_pFollowRequest || Self.m_Follow.m_Owner != pCall->caller ||
			Self.m_Follow.m_Session.State(time_get() / static_cast<double>(time_freq())) != EFollow::READY)
			return TwBool(false);
		*Self.m_pFollowRequest = true;
		return TwBool(true);
	}, this);
}
}
