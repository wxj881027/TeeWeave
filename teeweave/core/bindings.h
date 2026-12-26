#ifndef TEEWEAVE_CORE_BINDINGS_H
#define TEEWEAVE_CORE_BINDINGS_H

#include <charconv>
#include <compare>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tw
{
struct SShortcut
{
	int m_Key = 0;
	int m_Mask = 0;
	auto operator<=>(const SShortcut &) const = default;
};

// 只记录真实的按下沿。失焦时清空记录，不能伪造松开事件触发松开时才执行的游戏操作。
class CShortcutStrokes
{
	std::map<int, SShortcut> m_Held;
	std::set<std::string, std::less<>> m_Commands;

public:
	bool Held(int Key) const { return m_Held.contains(Key); }
	bool Empty() const { return m_Held.empty() && m_Commands.empty(); }
	bool Press(SShortcut Slot, bool Repeat)
	{
		return !Repeat && m_Held.emplace(Slot.m_Key, Slot).second;
	}

	template<typename F>
	void Release(int Key, int Modifier, F OnRelease)
	{
		for(auto It = m_Held.begin(); It != m_Held.end();)
		{
			const SShortcut Slot = It->second;
			if(It->first == Key)
			{
				It = m_Held.erase(It);
				if(Slot.m_Key)
					OnRelease(Slot);
			}
			else
			{
				// 先松修饰键时结束动作，继续吞掉主键的系统连发，直到主键也松开。
				if(Slot.m_Mask & Modifier)
				{
					It->second = {};
					OnRelease(Slot);
				}
				++It;
			}
		}
	}

	bool Command(std::string_view Name, bool Down)
	{
		auto It = m_Commands.find(Name);
		if(Down)
		{
			if(It != m_Commands.end() || m_Commands.size() >= 512)
				return false;
			m_Commands.emplace(Name);
			return true;
		}
		if(It == m_Commands.end())
			return false;
		m_Commands.erase(It);
		return true;
	}

	void Clear()
	{
		m_Held.clear();
		m_Commands.clear();
	}
};

// 绑定属于 (插件 ID, 动作名)。旧版命令只有动作名，多个活跃实例同名时禁止猜测收件人。
class CBindingMap
{
public:
	static constexpr int MAX_KEY = 512;
	static constexpr int MAX_MASK = 32;
	static constexpr int CANCEL_KEY = 41;

	struct SAction
	{
		std::string m_Id, m_Name;
		SShortcut m_Slot{};
		// 仅保存玩家明确同意暂时覆盖的原命令摘要，不记录命令正文。
		std::string m_Consent;
		SShortcut m_Manual{};
		bool Accepts(std::string_view Fingerprint) const
		{
			return Fingerprint.empty() || Fingerprint == m_Consent;
		}
	};

private:
	struct SRoute
	{
		SAction *m_pTarget = nullptr;
		bool m_Ambiguous = false;
	};
	using TActions = std::map<std::string, SAction, std::less<>>;
	std::map<std::string, TActions, std::less<>> m_Owners;
	std::map<std::string, SRoute, std::less<>> m_Routes;
	std::map<SShortcut, std::vector<SAction *>> m_Claims;

	void Reindex()
	{
		m_Claims.clear();
		for(auto &[Id, Actions] : m_Owners)
			for(auto &[Key, Action] : Actions)
				if(Action.m_Slot.m_Key)
					m_Claims[Action.m_Slot].push_back(&Action);
	}

	std::string Encode(const std::string &Id) const
	{
		std::string Text;
		for(const auto &[Key, Action] : m_Owners.at(Id))
		{
			if(!Action.m_Slot.m_Key)
				continue;
			Text += Key + " " + std::to_string(Action.m_Slot.m_Key) + " " + std::to_string(Action.m_Slot.m_Mask);
			if(!Action.m_Consent.empty())
				Text += " " + Action.m_Consent;
			Text += '\n';
		}
		return Text;
	}

public:
	CBindingMap() = default;
	CBindingMap(const CBindingMap &) = delete;
	CBindingMap &operator=(const CBindingMap &) = delete;
	void Clear()
	{
		m_Claims.clear();
		m_Routes.clear();
		m_Owners.clear();
	}

	SAction *Declare(const std::string &Id, const std::string &Name, bool Active)
	{
		auto &Route = m_Routes[Name];
		if(!Active)
			return nullptr;
		auto &Action = m_Owners[Id][Name];
		Action.m_Id = Id;
		Action.m_Name = Name;
		if(Route.m_pTarget && Route.m_pTarget != &Action)
			Route.m_Ambiguous = true;
		Route.m_pTarget = &Action;
		return &Action;
	}

	bool Declared(std::string_view Name) const { return m_Routes.contains(Name); }
	bool HasMappings() const { return !m_Claims.empty(); }
	SAction *Route(std::string_view Name) const
	{
		const auto It = m_Routes.find(Name);
		return It == m_Routes.end() || It->second.m_Ambiguous ? nullptr : It->second.m_pTarget;
	}
	const SAction *Find(std::string_view Id, std::string_view Name) const
	{
		const auto Owner = m_Owners.find(Id);
		if(Owner == m_Owners.end())
			return nullptr;
		const auto It = Owner->second.find(Name);
		return It == Owner->second.end() ? nullptr : &It->second;
	}
	SAction *Find(std::string_view Id, std::string_view Name)
	{
		const auto Owner = m_Owners.find(Id);
		if(Owner == m_Owners.end())
			return nullptr;
		const auto It = Owner->second.find(Name);
		return It == Owner->second.end() ? nullptr : &It->second;
	}
	SAction *Match(SShortcut Slot) const
	{
		const auto It = m_Claims.find(Slot);
		return It == m_Claims.end() || It->second.size() != 1 ? nullptr : It->second.front();
	}
	bool Conflict(const SAction &Action) const
	{
		return Action.m_Slot.m_Key && Match(Action.m_Slot) != &Action;
	}
	void ClearManual()
	{
		for(auto &[Name, Route] : m_Routes)
			if(Route.m_pTarget)
				Route.m_pTarget->m_Manual = {};
	}
	const SAction *Other(const SAction &Action, SShortcut Slot) const
	{
		if(const auto It = m_Claims.find(Slot); It != m_Claims.end())
			for(const auto *pOther : It->second)
				if(pOther != &Action)
					return pOther;
		return nullptr;
	}

	// 每次载入只接收这个版本仍声明的动作。忽略手工编辑损坏的行、越界键码和过期动作。
	void Restore(const std::string &Id, std::string_view Text, int MaxKey = MAX_KEY, int MaxMask = MAX_MASK, int ReservedKey = CANCEL_KEY)
	{
		while(!Text.empty())
		{
			const auto End = Text.find('\n');
			auto Line = Text.substr(0, End);
			Text.remove_prefix(End == Text.npos ? Text.size() : End + 1);
			const auto Next = [&]() {
				const auto Separator = Line.find(' ');
				const auto Part = Line.substr(0, Separator);
				Line.remove_prefix(Separator == Line.npos ? Line.size() : Separator + 1);
				return Part;
			};
			const auto Number = [&Next](int &Value) {
				const auto Part = Next();
				const auto *pEnd = Part.data() + Part.size();
				const auto Result = std::from_chars(Part.data(), pEnd, Value);
				return Result.ec == std::errc{} && Result.ptr == pEnd;
			};
			auto *pAction = Find(Id, Next());
			SShortcut Slot;
			if(!pAction || pAction->m_Slot.m_Key || !Number(Slot.m_Key) || !Number(Slot.m_Mask) ||
				Slot.m_Key <= 0 || Slot.m_Key == ReservedKey || Slot.m_Key >= MaxKey ||
				Slot.m_Mask < 0 || Slot.m_Mask >= MaxMask || (Slot.m_Mask & 1) ||
				(!Line.empty() && (Line.size() != 64 || Line.find_first_not_of("0123456789abcdef") != Line.npos)))
				continue;
			pAction->m_Slot = Slot;
			pAction->m_Consent = Line;
			m_Claims[Slot].push_back(pAction);
		}
	}

	// 跨版本只继承玩家确认迁移的有效快捷键，原命令的接管授权必须由新版本重新征求。
	static std::string Compatible(std::string_view Saved, const std::vector<std::pair<std::string, std::string>> &vActions)
	{
		if(Saved.empty() || vActions.empty())
			return {};
		CBindingMap Next;
		const std::string Owner;
		for(const auto &[Name, Title] : vActions)
			Next.Declare(Owner, Name, true);
		Next.Restore(Owner, Saved);
		for(auto &[Name, Action] : Next.m_Owners.at(Owner))
			Action.m_Consent.clear();
		return Next.Encode(Owner);
	}

	// 只在宿主确认后使用。覆盖另一个插件的占用时先保存新键，若旧键清除失败则恢复。
	template<typename F>
	bool Change(SAction &Action, SShortcut Slot, const std::string &Consent, F Save)
	{
		SAction *pOther = nullptr;
		if(const auto It = m_Claims.find(Slot); It != m_Claims.end())
			for(auto *pClaim : It->second)
				if(pClaim != &Action)
				{
					if(pOther)
						return false;
					pOther = pClaim;
				}
		const auto Before = Action;
		const auto Displaced = pOther ? *pOther : SAction{};
		Action.m_Slot = Slot;
		Action.m_Consent = Consent;
		if(pOther)
		{
			pOther->m_Slot = {};
			pOther->m_Consent.clear();
		}
		const bool Saved = Save(Action.m_Id, Encode(Action.m_Id));
		if(!Saved || (pOther && Action.m_Id != pOther->m_Id && !Save(pOther->m_Id, Encode(pOther->m_Id))))
		{
			Action = Before;
			if(pOther)
				*pOther = Displaced;
			if(Saved)
				Save(Action.m_Id, Encode(Action.m_Id));
			return false;
		}
		Reindex();
		return true;
	}
};
}
#endif
