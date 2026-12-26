#ifndef TEEWEAVE_CORE_DISCOVERY_H
#define TEEWEAVE_CORE_DISCOVERY_H

#include "options.h"
#include <mods/catalog.h>

#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace tw
{
// 索引只包含对玩家公开的元数据。不读取脚本私有值，不把搜索框内容发送给 Mod。
struct SListing
{
	std::string m_Source;
	std::string m_Index;
	std::string m_Category;

	SListing(const SMod &Mod, std::span<const SOption> Options);
	bool Matches(const std::vector<std::string> &vTerms) const;
	static std::vector<std::string> Terms(std::string_view Query);
};

struct SGrantSelection
{
	std::vector<std::string> m_vGranted;
	bool m_Enabling = false;
	void Start(const SMod &Mod, bool Enable);
	bool Contains(const std::string &Name) const;
	bool Toggle(const SMod &Mod, const std::string &Name);
	bool NeedsReview(const SMod &Mod) const;
};
}

#endif
