#ifndef TEEWEAVE_GAME_MASK_H
#define TEEWEAVE_GAME_MASK_H

#include <algorithm>
#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace tw
{
// 只允许遮盖已有字节范围，不能伪造玩家发言。区间起止均须位于 UTF-8 字符边界。
class CChatMask
{
	struct SRange
	{
		std::string m_Owner;
		size_t m_Begin, m_End;
		int m_Mode;
	};
	std::string_view m_Line;
	std::vector<SRange> m_vRanges;
	bool Boundary(size_t Offset) const
	{
		return Offset == m_Line.size() || (static_cast<unsigned char>(m_Line[Offset]) & 0xc0) != 0x80;
	}

public:
	explicit CChatMask(std::string_view Line) : m_Line(Line) {}
	bool Add(const char *pOwner, size_t Begin, size_t End, int Mode)
	{
		if(!pOwner || !*pOwner || Begin >= End || End > m_Line.size() || Mode < 0 || Mode > 2 ||
			m_vRanges.size() >= 256 || !Boundary(Begin) || !Boundary(End))
			return false;
		m_vRanges.push_back({pOwner, Begin, End, Mode});
		return true;
	}

	template<class THost>
	void Render(const THost &Host, std::string &Out) const
	{
		if(m_vRanges.empty())
			return;
		// 重叠区间取并集。按字节遮盖优先，再按字符，最后才是整段一颗星。
		std::vector<int> vMode(m_Line.size(), -1);
		for(const auto &Range : m_vRanges)
		{
			if(!Host.Active(Range.m_Owner.c_str()))
				continue;
			for(size_t i = Range.m_Begin; i < Range.m_End; ++i)
				vMode[i] = std::max(vMode[i], Range.m_Mode);
		}
		Out.clear();
		Out.reserve(m_Line.size());
		for(size_t i = 0; i < m_Line.size(); ++i)
		{
			if(vMode[i] == -1)
				Out.push_back(m_Line[i]);
			else if(vMode[i] == 2 || (vMode[i] == 1 && Boundary(i)) || (vMode[i] == 0 && (!i || vMode[i - 1] < 0)))
				Out.push_back('*');
		}
	}
};
}
#endif
