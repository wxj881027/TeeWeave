#ifndef TEEWEAVE_GAME_REQUEST_H
#define TEEWEAVE_GAME_REQUEST_H

#include <cstddef>
#include <string>
#include <vector>

namespace tw
{
// 每个阶段只保留同一来源的最后一次请求。回调可能在提交后报错，
// 所以即使值相同也要分别记录来源，结算时只比较仍在运行的插件。
template<typename T>
class CRequest
{
	struct SEntry
	{
		std::string m_Owner;
		T m_Value{};
	};

	// 常见的单插件请求不用分配数组。相机、外观等跨帧对象复用已有容量。
	SEntry m_First;
	std::vector<SEntry> m_vOthers;
	size_t m_Used = 0;

public:
	void Clear()
	{
		m_First.m_Owner.clear();
		m_Used = 0;
	}
	bool Set(const char *pOwner, T Value)
	{
		if(!pOwner || !*pOwner)
			return false;
		if(m_First.m_Owner.empty() || m_First.m_Owner == pOwner)
		{
			m_First.m_Owner = pOwner;
			m_First.m_Value = Value;
		}
		else
		{
			size_t i = 0;
			while(i < m_Used && m_vOthers[i].m_Owner != pOwner)
				++i;
			if(i == m_Used)
			{
				if(i == m_vOthers.size())
					m_vOthers.emplace_back();
				m_vOthers[i].m_Owner = pOwner;
				++m_Used;
			}
			m_vOthers[i].m_Value = Value;
		}
		for(size_t i = 0; i < m_Used; ++i)
			if(m_vOthers[i].m_Value != m_First.m_Value)
				return false;
		return true;
	}
	// 只有请求真正提交后才给发起方回执，不向其他插件广播玩家的选择。
	template<typename THost, typename F>
	void ForEachActive(const THost &Host, F Notify) const
	{
		if(!m_First.m_Owner.empty() && Host.Active(m_First.m_Owner.c_str()))
			Notify(m_First.m_Owner);
		for(size_t i = 0; i < m_Used; ++i)
			if(Host.Active(m_vOthers[i].m_Owner.c_str()))
				Notify(m_vOthers[i].m_Owner);
	}
	template<typename THost>
	T Resolve(const THost &Host, T Original) const
	{
		if(m_First.m_Owner.empty())
			return Original;
		const T *pSelected = Host.Active(m_First.m_Owner.c_str()) ? &m_First.m_Value : nullptr;
		for(size_t i = 0; i < m_Used; ++i)
		{
			const auto &Entry = m_vOthers[i];
			if(!Host.Active(Entry.m_Owner.c_str()))
				continue;
			if(pSelected && *pSelected != Entry.m_Value)
				return Original;
			pSelected = &Entry.m_Value;
		}
		return pSelected ? *pSelected : Original;
	}
};
}

#endif
