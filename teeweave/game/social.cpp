#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <engine/console.h>
#include <engine/shared/config.h>
#include <generated/protocol7.h>
#include <game/client/gameclient.h>

#include <mods/catalog.h>

#include <algorithm>
#include <charconv>
#include <chrono>
#include <ctime>
#include <cstring>
#include <string_view>

namespace tw
{
namespace
{
// 只从完整的官方邀请格式取队号。服务器通知可能含有存档口令，不能把整条文本交给脚本。
int InvitedTeam(std::string_view Line)
{
	constexpr std::string_view Prefix = "' invited you to team ";
	constexpr std::string_view Join = ". Use /team ";
	const auto Offset = Line.rfind(Prefix);
	if(!Line.starts_with("'") || Offset == Line.npos || Offset <= 1 || Offset > MAX_NAME_LENGTH)
		return -1;
	Line.remove_prefix(Offset + Prefix.size());
	int Team = 0, Confirm = 0;
	auto Read = [&](int &Number) {
		const auto Result = std::from_chars(Line.data(), Line.data() + Line.size(), Number);
		if(Result.ec != std::errc{})
			return false;
		Line.remove_prefix(Result.ptr - Line.data());
		return true;
	};
	if(!Read(Team) || !Line.starts_with(Join))
		return -1;
	Line.remove_prefix(Join.size());
	return Read(Confirm) && Confirm == Team && Line == " to join." ? Team : -1;
}
}

void CBridge::Chat(int ClientId, int Team, const char *pText)
{
	if(!m_Running || ClientId < 0 || ClientId >= MAX_CLIENTS || Team < 0 || Team > 3 || !pText)
		return;
	const char *pEvent = Team == 0 ? "chat.message" : Team == 1 ? "chat.team" : "chat.whisper";
	if(!m_Platform.Listening(pEvent))
		return;
	SChatDelivery Delivery{Team, {}};
	auto *pPrevious = m_pDelivery;
	m_pDelivery = m_Game.Client()->State() == IClient::STATE_ONLINE ? &Delivery : nullptr;
	m_Platform.Emit(pEvent, {TwNumber(ClientId), TwString(pText)}, &m_Context);
	m_pDelivery = pPrevious;
	if(Delivery.m_vRequests.empty())
		return;

	// 只在事件正常结束后复制本条消息，写入线程不接触角色、游戏状态或脚本实例。
	std::time_t Now = std::time(nullptr);
	std::tm Local{};
	if(localtime_s(&Local, &Now))
		return;
	using namespace std::chrono;
	const auto Day = year(Local.tm_year + 1900) / month(unsigned(Local.tm_mon + 1)) / day(unsigned(Local.tm_mday));
	const auto Clock = hours(Local.tm_hour) + minutes(Local.tm_min) + seconds(Local.tm_sec);
	static_assert(TEAM_WHISPER_SEND == 2 && TEAM_WHISPER_RECV == 3);
	for(const auto &Request : Delivery.m_vRequests)
	{
		const SMod *pMod = m_Platform.Catalog().Find(Request.m_Id);
		if(!pMod || !m_Platform.Active(Request.m_Id.c_str()))
			continue;
		std::string Name = Request.m_Name ? m_Game.m_aClients[ClientId].m_aName : "#" + std::to_string(ClientId);
		if(!m_Journal.Enqueue({pMod->m_Id, pMod->m_Digest, CChatJournal::EChannel(Team), std::move(Name), pText, Request.m_Days, Day, Clock}))
			m_Game.Console()->Print(IConsole::OUTPUT_LEVEL_STANDARD, "teeweave", "Chat archive queue full or invalid entry");
	}
}

void CBridge::Invite(const char *pLine)
{
	if(!InWorld() || !m_Platform.Listening("team.invited") || m_Game.Client()->State() != IClient::STATE_ONLINE)
		return;
	const int Team = InvitedTeam(pLine);
	if(Team > TEAM_FLOCK && Team < m_Game.m_Teams.TeamSuper())
		m_Platform.Emit("team.invited", {TwNumber(Team)}, &m_Context);
}

bool CBridge::Filter(int Id, const char *pText, std::string &Masked)
{
	if(!InWorld() || !m_Platform.Listening("chat.review") || m_pHideLine || Id == m_Game.m_Snap.m_LocalClientId)
		return false;
	CRequest<bool> Hide;
	CChatMask Mask(pText);
	m_pMask = &Mask;
	m_pHideLine = &Hide;
	m_Platform.Emit("chat.review", {TwNumber(Id), TwString(pText)}, &m_Context);
	m_pHideLine = nullptr;
	m_pMask = nullptr;
	if(Hide.Resolve(m_Platform, false))
		return true;
	Mask.Render(m_Platform, Masked);
	return false;
}

void CBridge::Mention(int Id)
{
	if(!InWorld() || !m_Platform.Listening("chat.mention") || m_Game.Client()->State() != IClient::STATE_ONLINE ||
		Id == m_Game.m_aLocalIds[0] || Id == m_Game.m_aLocalIds[1] || m_Mention != -1)
		return;
	auto *pGraphics = dynamic_cast<IEngineGraphics *>(m_Game.Graphics());
	const auto &Author = m_Game.m_aClients[Id];
	m_Mention = Id;
	m_Platform.Emit("chat.mention", {TwNumber(Id), TwBool(Author.m_ChatIgnore || Author.m_Foe),
		TwBool(pGraphics && !pGraphics->WindowActive())}, &m_Context);
	m_Mention = -1;
}

bool CBridge::Whisper(int Id, const TwValue &Message, bool Reply, int Conn)
{
	if(!InWorld() || Id < 0 || Id >= MAX_CLIENTS || !m_Game.m_Snap.m_apPlayerInfos[Id] ||
		Id == m_Game.m_aLocalIds[0] || Id == m_Game.m_aLocalIds[1] ||
		!Message.data || Message.size == 0 || Message.size >= MAX_CHAT_LENGTH)
		return false;
	std::string Text(static_cast<const char *>(Message.data), Message.size);
	const char *pName = m_Game.m_aClients[Id].m_aName;
	if(!pName[0] || !str_utf8_check(Text.c_str()) || Text.find_first_of("\r\n\0", 0, 3) != std::string::npos ||
		!str_utf8_skip_whitespaces(Text.c_str())[0] || std::strpbrk(pName, "\r\n"))
		return false;

	// 始终由宿主构造固定的 /w 指令，独立转义玩家名。正文不解释为命令。
	std::string Command = "/w \"";
	for(; *pName; ++pName)
	{
		if(*pName == '\\' || *pName == '"')
			Command += '\\';
		Command += *pName;
	}
	Command += "\" ";
	Command += Text;
	return Command.size() < MAX_CHAT_LENGTH && SendAction(Conn < 0 ? g_Config.m_ClDummy : Conn, Command.c_str(), Reply);
}

bool CBridge::SendAction(int Conn, const char *pMessage, bool InBackground)
{
	if(!m_HasMap || m_Game.Client()->State() != IClient::STATE_ONLINE || (!InBackground && !Playing()) ||
		Conn < 0 || Conn >= NUM_DUMMIES || m_Game.m_aLocalIds[Conn] < 0 || (Conn && !m_Game.Client()->DummyConnected()))
		return false;
	const int64_t Now = time_get();
	int64_t &Last = m_aLastMessage[Conn];
	if(Last && Now - Last < time_freq())
		return false;
	Last = Now;
	if(Conn == g_Config.m_ClDummy)
		m_Game.m_Chat.SendChat(0, pMessage);
	else if(m_Game.Client()->IsSixup())
	{
		protocol7::CNetMsg_Cl_Say Msg;
		Msg.m_Mode = protocol7::CHAT_ALL;
		Msg.m_Target = -1;
		Msg.m_pMessage = pMessage;
		m_Game.Client()->SendPackMsg(Conn, &Msg, MSGFLAG_VITAL, true);
	}
	else
	{
		CNetMsg_Cl_Say Msg;
		Msg.m_Team = 0;
		Msg.m_pMessage = pMessage;
		m_Game.Client()->SendPackMsg(Conn, &Msg, MSGFLAG_VITAL);
	}
	return true;
}

void CBridge::Vote()
{
	m_Ballot.Clear();
	const int Caller = m_Game.Client()->IsSixup() && Index(m_VoteCaller, MAX_CLIENTS) &&
		m_Game.m_Snap.m_apPlayerInfos[m_VoteCaller] ? m_VoteCaller : -1;
	m_VoteCaller = -1;
	const int Id = m_Game.m_Snap.m_LocalClientId;
	if(InWorld() && m_Game.m_Voting.IsVoting() && m_Platform.Listening("vote.start") && Id >= 0 &&
		Id < MAX_CLIENTS && !m_Game.m_aClients[Id].m_Afk)
		m_Platform.Emit("vote.start", {TwString(m_Game.m_Voting.VoteDescription()), TwNumber(Caller)}, &m_Context);
}

void CBridge::ClearActions()
{
	ClearPending();
	m_Ballot.Clear();
	for(auto &Join : m_aJoin)
		Join.Clear();
	for(auto &Lock : m_aLock)
		Lock.Clear();
}

void CBridge::SubmitActions()
{
	ApplyActions();
	const int Choice = m_Ballot.Resolve(m_Platform, 0);
	if(Choice && Playing() && m_Game.m_Voting.IsVoting() && !m_Game.m_Voting.Submitted())
	{
		m_Game.m_Voting.Vote(Choice);
		if(m_Platform.Listening("vote.submitted"))
			m_Ballot.ForEachActive(m_Platform, [&](const std::string &Owner) {
				m_Platform.EmitTo(Owner, "vote.submitted", {TwNumber(Choice)}, &m_Context);
			});
	}
	int Locked = -1;
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		const int Id = m_Game.m_aLocalIds[Conn];
		if(Id < 0 || Id >= MAX_CLIENTS)
			continue;
		const int Join = m_aJoin[Conn].Resolve(m_Platform, -1);
		const int Lock = m_aLock[Conn].Resolve(m_Platform, -1);
		if(Join >= 0 && Join < m_Game.m_Teams.TeamSuper() && m_Game.m_Teams.Team(Id) != Join)
		{
			char aCommand[32];
			str_format(aCommand, sizeof(aCommand), "/team %d", Join);
			SendAction(Conn, aCommand);
		}
		else if(Lock > 0 && Lock != Locked && Lock == m_Game.m_Teams.Team(Id) && SendAction(Conn, "/lock 1"))
			Locked = Lock;
	}
	ClearActions();
}

bool CBridge::PlayerText(const char *pId, const char *pKey, const char *pValue)
{
	if(!*pId || !*pKey || std::strlen(pKey) > 48 || std::strlen(pValue) > 512 ||
		!str_utf8_check(pValue) || std::strpbrk(pValue, "\r\n") || !m_Platform.Listening("options.text", pId))
		return false;

	// 管理页的输入与 tw_text 共用同一份参数校验和定向分发，不执行用户填写的控制台文本。
	SPlayerText Input{pId, pKey, pValue};
	auto *pPrevious = m_pPlayerText;
	m_pPlayerText = &Input;
	m_Platform.EmitTo(pId, "options.text", {TwString(pKey), TwString(pValue)}, &m_Context);
	m_pPlayerText = pPrevious;
	if(!m_Platform.Active(pId))
		return false;
	const auto *pMod = m_Platform.Catalog().Find(pId);
	if(pMod && pMod->Allows("network.follow") && (!str_comp(pKey, "follow") || !str_comp(pKey, "player")) &&
		!Input.m_FollowSelected && (str_comp(pValue, "-") || m_Follow.m_Owner == pId))
		return false;
	auto &Editor = m_BindingEditor;
	if(pMod && Editor.m_Id == pId)
		for(size_t i = 0; i < pMod->m_vTexts.size() && i < Editor.m_aTexts.size(); ++i)
			if(pMod->m_vTexts[i].first == pKey)
				Editor.m_aTexts[i].m_Loaded = false;
	return true;
}

void CBridge::RegisterSocial()
{
	m_Platform.Register("chat.drafts", "bool,bool->bool", "chat.drafts", "During tick, retain public or team chat after Escape. The client alone holds text in memory per connection and channel.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const unsigned Bits = (pCall->args[0].number != 0. ? 1U : 0U) | (pCall->args[1].number != 0. ? 2U : 0U);
		return TwBool(Self.m_pDismiss && Self.m_Game.Client()->State() == IClient::STATE_ONLINE && Self.m_Drafts.Add(pCall->caller, Bits));
	}, this);
	m_Platform.Register("chat.archive", "bool,number->bool", "files.chat", "Request local archive of current accepted player chat only. Include name, keep days 0..3650 (0 forever). One line per mod per event. Team and private channels still require read grants.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		auto *pLine = Self.m_pDelivery;
		if(!pLine || !pCall->caller || !Index(pCall->args[1].number, 3651))
			return TwBool(false);
		const SMod *pMod = Self.m_Platform.Catalog().Find(pCall->caller);
		if(!pMod || (pLine->m_Team == 1 && !pMod->Allows("chat.team")) || (pLine->m_Team > 1 && !pMod->Allows("chat.whisper")))
			return TwBool(false);
		auto &Requests = pLine->m_vRequests;
		if(std::any_of(Requests.begin(), Requests.end(), [&](const auto &Request) { return Request.m_Id == pMod->m_Id; }))
			return TwBool(false);
		Requests.push_back({pMod->m_Id, pCall->args[0].number != 0., int(pCall->args[1].number)});
		return TwBool(true);
	}, this);
	m_Game.Console()->Register("tw_text", "s[id] s[key] r[value]", CFGFLAG_CLIENT, [](IConsole::IResult *pResult, void *pUser) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const char *pId = pResult->GetString(0), *pKey = pResult->GetString(1), *pValue = pResult->GetString(2);
		if(!Self.PlayerText(pId, pKey, pValue))
			Self.m_Game.Console()->Print(IConsole::OUTPUT_LEVEL_STANDARD, "teeweave", "Invalid option or mod not accepting text");
	}, this, "Send a text option to one enabled mod. Do not enter secrets.");
	m_Platform.Event("options.text", "string,string", "", "Explicit Apply in settings or tw_text ID key value, delivered to ID only. Key <=48 bytes, text <=512 bytes. Empty settings use '-' to reset.");
	m_Platform.Event("team.invited", "number", "game.team", "Team number parsed from a DDNet server invitation. The server message itself remains private.");
	m_Platform.Event("chat.review", "number,string", "chat.filter", "Visible incoming public chat before display, except your own. Hide only inside this callback.");
	m_Platform.Event("chat.mention", "number,bool,bool", "chat.respond", "Public mention of your name: author ID, muted/foe, game in background. Does not include muted text.");
	m_Platform.Event("vote.submitted", "number", "game.vote", "Only to a requesting plugin after its ballot was sent locally. Not a server acknowledgement.");
	m_Platform.Event("vote.start", "string,number", "game.vote", "Vote description and caller ID, -1 if not available. No vote reason.");
	m_Platform.Register("chat.mask", "number,number,number->bool", "chat.filter", "During chat.review: first and last byte (1-based, inclusive, whole UTF-8 characters), mode (0 once, 1 per code point, 2 per byte). Replaces with stars locally. Up to 256 ranges per line.", [](void *pUser, const TwCall *pCall) {
		auto *pMask = static_cast<CBridge *>(pUser)->m_pMask;
		const auto *p = pCall->args;
		return TwBool(pMask && Index(p[0].number - 1, 4096) && Index(p[1].number - 1, 4096) && Index(p[2].number, 3) &&
			pMask->Add(pCall->caller, size_t(p[0].number - 1), size_t(p[1].number), int(p[2].number)));
	}, this);
	m_Platform.Register("chat.hide", "->bool", "chat.filter", "Hide this public message locally. Only valid inside chat.review.", [](void *pUser, const TwCall *pCall) {
		auto *pHide = static_cast<CBridge *>(pUser)->m_pHideLine;
		return TwBool(pHide && pHide->Set(pCall->caller, true));
	}, this);
	m_Platform.Register("chat.reply", "string->bool", "chat.respond", "Whisper to the current public mention author, including in the background. Shared one-second cooldown.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwBool(Self.m_Mention >= 0 && Self.Whisper(Self.m_Mention, pCall->args[0], true));
	}, this);
	m_Platform.Register("chat.whisper_from", "number,number,string->bool", "chat.direct", "Whisper from connection 0 or 1 to a player ID during active play. No access to received whispers.", [](void *pUser, const TwCall *pCall) {
		const auto *p = pCall->args;
		return TwBool(Index(p[0].number, NUM_DUMMIES) && Index(p[1].number, MAX_CLIENTS) &&
			static_cast<CBridge *>(pUser)->Whisper(int(p[1].number), p[2], false, int(p[0].number)));
	}, this);
	m_Platform.Register("chat.direct", "number,string->bool", "chat.direct", "Whisper to a specific player during gameplay. Does not grant access to received whispers.", [](void *pUser, const TwCall *pCall) {
		const double Id = pCall->args[0].number;
		return TwBool(Index(Id, MAX_CLIENTS) && static_cast<CBridge *>(pUser)->Whisper(int(Id), pCall->args[1], false));
	}, this);
	m_Platform.Register("world.team_limit", "->number", "", "Exclusive upper bound for regular teams, or 0 offline.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwNumber(Self.InWorld() ? Self.m_Game.m_Teams.TeamSuper() : 0);
	}, this);
	m_Platform.Register("world.teams", "->numbers", "", "Race team IDs of connected players in pairs (ID, team), including offscreen players.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		size_t Count = 0;
		if(Self.InWorld())
			for(int Id = 0; Id < MAX_CLIENTS; ++Id)
				if(Self.m_Game.m_Snap.m_apPlayerInfos[Id])
				{
					Self.m_aResult[Count++] = Id;
					Self.m_aResult[Count++] = Self.m_Game.m_Teams.Team(Id);
				}
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("game.contacts", "->numbers", "game.contacts", "In-server contacts only, rows of ID, friend, ignored, foe, AFK.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		size_t Count = 0;
		if(Self.InWorld())
			for(int Id = 0; Id < MAX_CLIENTS; ++Id)
				if(Self.m_Game.m_Snap.m_apPlayerInfos[Id])
				{
					const auto &Player = Self.m_Game.m_aClients[Id];
					Self.m_aResult[Count++] = Id;
					Self.m_aResult[Count++] = Player.m_Friend;
					Self.m_aResult[Count++] = Player.m_ChatIgnore;
					Self.m_aResult[Count++] = Player.m_Foe;
					Self.m_aResult[Count++] = Player.m_Afk;
				}
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("vote.cast", "number->bool", "game.vote", "Request yes (1) or no (-1) once per open vote. Manual votes and conflicts take priority.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double V = pCall->args[0].number;
		return TwBool((V == -1 || V == 1) && Self.Playing() && Self.m_Game.m_Voting.IsVoting() &&
			!Self.m_Game.m_Voting.Submitted() && Self.m_Ballot.Set(pCall->caller, int(V)));
	}, this);
	m_Platform.Register("team.join", "number,number->bool", "game.team", "Request /team N for connection 0 or 1. Team 0 leaves a team. No free-form commands.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Conn = pCall->args[0].number, Team = pCall->args[1].number;
		return TwBool(Index(Conn, NUM_DUMMIES) && Self.Playing() && Index(Team, Self.m_Game.m_Teams.TeamSuper()) &&
			Self.m_Game.m_aLocalIds[int(Conn)] >= 0 && Self.m_aJoin[int(Conn)].Set(pCall->caller, int(Team)));
	}, this);
	m_Platform.Register("team.lock", "number->bool", "game.team", "Request /lock 1 for the current team of connection 0 or 1. Rechecks team on dispatch.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Conn = pCall->args[0].number;
		if(!Index(Conn, NUM_DUMMIES) || !Self.Playing())
			return TwBool(false);
		const int Id = Self.m_Game.m_aLocalIds[int(Conn)];
		if(!Index(Id, MAX_CLIENTS))
			return TwBool(false);
		const int Team = Self.m_Game.m_Teams.Team(Id);
		return TwBool(Team > 0 && Team < Self.m_Game.m_Teams.TeamSuper() && Self.m_aLock[int(Conn)].Set(pCall->caller, Team));
	}, this);
}
}
