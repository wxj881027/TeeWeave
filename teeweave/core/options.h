#ifndef TEEWEAVE_CORE_OPTIONS_H
#define TEEWEAVE_CORE_OPTIONS_H

#include <string>
#include <vector>

namespace tw
{
// 实例加载结束后，字段顺序和控件身份固定。选项值始终属于当前 Mod。
struct SMod;
struct SOption
{
	static constexpr int MAX_OPTIONS = 128;

	std::string m_Key;
	std::string m_Label;
	std::vector<std::string> m_vChoices;
	int m_Min;
	int m_Max;
	int m_Default;
	int m_Value;
	bool Available(const SMod &Mod) const;
};
}

#endif
