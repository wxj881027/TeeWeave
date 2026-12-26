#ifndef TEEWEAVE_GAME_FOLLOW_H
#define TEEWEAVE_GAME_FOLLOW_H

#include <string>
#include <string_view>
#include <utility>

namespace tw
{
// 名字和战队来自玩家的明确选择。脚本只收到状态，不接触地址或其他服务器的名单。
struct SFollowTarget
{
	std::string m_Name;
	std::string m_Clan;

	bool Matches(std::string_view Name, std::string_view Clan) const
	{
		return !m_Name.empty() && Name == m_Name && (m_Clan.empty() || Clan == m_Clan);
	}
};

enum class EFollow
{
	WAITING,
	TOGETHER,
	AMBIGUOUS,
	FULL,
	LOCKED,
	READY
};

struct SFollowResult
{
	EFollow m_State = EFollow::WAITING;
	std::string m_Address;
};

class CFollowSearch
{
	bool m_Found = false;
	SFollowResult m_Result;

public:
	void Add(bool SameServer, bool Full, bool Locked, std::string Address)
	{
		// 密码服、满服或没有可用地址的同名玩家同样影响唯一性判断。
		if(m_Found)
			m_Result = {EFollow::AMBIGUOUS, {}};
		else if(SameServer)
			m_Result = {EFollow::TOGETHER, {}};
		else if(Locked)
			m_Result = {EFollow::LOCKED, {}};
		else if(Full)
			m_Result = {EFollow::FULL, {}};
		else if(!Address.empty())
			m_Result = {EFollow::READY, std::move(Address)};
		m_Found = true;
	}

	const SFollowResult &Result() const { return m_Result; }
};

class CFollowSession
{
	SFollowResult m_Result;
	double m_SeenAt = 0.;
	double m_Since = 0.;

public:
	void Observe(const SFollowResult &Result, double Now)
	{
		if(State(Now) != EFollow::READY || Result.m_Address != m_Result.m_Address)
			m_Since = Now;
		m_Result = Result;
		m_SeenAt = Now;
	}

	EFollow State(double Now) const
	{
		return Now >= m_SeenAt && Now - m_SeenAt < 12. ? m_Result.m_State : EFollow::WAITING;
	}

	double Age(double Now) const { return State(Now) == EFollow::READY ? Now - m_Since : 0.; }

	// 只在回调结束后取出一次。插件报错、撤销授权、手动切服都不得消费旧目标。
	std::string Take(double Now, bool Requested, bool Active)
	{
		if(!Active || !Requested || State(Now) != EFollow::READY)
			return {};
		auto Address = std::move(m_Result.m_Address);
		*this = {};
		return Address;
	}
};
}
#endif
