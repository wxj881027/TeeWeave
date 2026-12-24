#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <game/client/gameclient.h>

#include <cstring>

namespace tw
{
namespace
{
// 限制为 DDNet 公共名字，拒绝控制符、双向覆盖字符和控制台形似命令的前缀。
bool NameAllowed(const std::string &Name)
{
	if(Name.empty())
		return true;
	if(Name.front() == '/' || Name.front() == '\\' || !str_utf8_check(Name.c_str()) || Name.size() != std::strlen(Name.c_str()))
		return false;
	const char *p = Name.c_str();
	while(*p)
	{
		const bool First = p == Name.c_str();
		const int Code = str_utf8_decode(&p);
		if(Code < 32 || (Code >= 127 && Code <= 159) || (Code >= 0x200b && Code <= 0x200f) ||
			(Code >= 0x2028 && Code <= 0x202e) || (Code >= 0x2060 && Code <= 0x206f) ||
			(str_utf8_isspace(Code) && (First || !*p || Code != ' ')))
			return false;
	}
	return true;
}
}

const char *CBridge::ProfileName(int Conn, const char *pOriginal) const
{
	const auto &State = m_aProfile[Conn];
	return State.m_Sent && !State.m_Name.empty() && State.m_Base == pOriginal ? State.m_Name.c_str() : pOriginal;
}

void CBridge::RefreshProfiles()
{
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		auto &State = m_aProfile[Conn];
		if(State.m_Owner.empty())
			continue;
		const int Id = m_Game.m_aLocalIds[Conn];
		if(m_Game.Client()->State() != IClient::STATE_ONLINE || Id < 0 || Id >= MAX_CLIENTS ||
			(Conn && !m_Game.Client()->DummyConnected()) || m_Game.Client()->IsSixup())
		{
			State = {};
			continue;
		}
		const char *pBase = Conn ? m_Game.Client()->DummyName() : m_Game.Client()->PlayerName();
		// 玩家编辑资料优先。服务器持续拒绝时放弃别名，阻止原版重试一直发送插件名字。
		const bool Rejected = State.m_Sent && time_get() >= State.m_Next && State.m_Name != m_Game.m_aClients[Id].m_aName;
		const bool Clear = State.m_Name.empty() || State.m_Base != pBase || !m_Platform.Active(State.m_Owner.c_str()) || Rejected;
		if(Clear)
		{
			const bool Sent = State.m_Sent;
			State = {};
			State.m_Next = time_get() + 5 * time_freq();
			if(!Sent)
				continue;
		}
		else if(State.m_Sent || !Playing())
			continue;
		else
			State.m_Sent = true;
		if(Conn)
			m_Game.SendDummyInfo(false);
		else
			m_Game.SendInfo(false);
	}
}

void CBridge::RegisterProfile()
{
	m_Platform.Register("profile.alias", "number,string->bool", "profile.alias", "Request a temporary public name on connection 0 or 1, up to 15 UTF-8 bytes. Empty resets your own override. Active play only, protocol 0.6 only. One owner per connection. Never saves config.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Arg = pCall->args[1];
		auto *pClient = Self.m_Game.Client();
		if(!Self.Playing() || pClient->IsSixup() || !Index(pCall->args[0].number, NUM_DUMMIES) ||
			Arg.size >= MAX_NAME_LENGTH || (Arg.size && !Arg.data))
			return TwBool(false);
		const int Conn = int(pCall->args[0].number);
		if(Self.m_Game.m_aLocalIds[Conn] < 0 || (Conn && !pClient->DummyConnected()))
			return TwBool(false);
		auto &State = Self.m_aProfile[Conn];
		if(!State.m_Owner.empty() && State.m_Owner != pCall->caller)
			return TwBool(false);
		if(!Arg.size)
		{
			State.m_Name.clear();
			return TwBool(true);
		}
		const std::string Alias(static_cast<const char *>(Arg.data), Arg.size);
		const int64_t Now = time_get();
		if(!NameAllowed(Alias) || Now < State.m_Next || State.m_Sent)
			return TwBool(false);
		State.m_Owner = pCall->caller;
		State.m_Base = Conn ? pClient->DummyName() : pClient->PlayerName();
		State.m_Name = Alias;
		State.m_Next = Now + 15 * time_freq();
		return TwBool(true);
	}, this);
}
}
