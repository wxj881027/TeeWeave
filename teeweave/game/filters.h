#ifndef TEEWEAVE_GAME_FILTERS_H
#define TEEWEAVE_GAME_FILTERS_H

#include <cstdint>
#include <string>
#include <vector>

namespace tw
{
// 同一类抑制请求可叠加。每帧重新合并，丢弃已停用或回调失败的请求。
class CFilterRequests
{
	struct SEntry
	{
		std::string m_Owner;
		uint32_t m_Bits = 0;
	};
	std::vector<SEntry> m_vEntries;
	size_t m_Used = 0;

public:
	void Clear() { m_Used = 0; }
	bool Add(const char *pCaller, uint32_t Bits)
	{
		if(!pCaller || !*pCaller || !Bits)
			return false;
		// 回调按插件顺序分派，为同一个插件的连续请求复用一个条目。
		if(!m_Used || m_vEntries[m_Used - 1].m_Owner != pCaller)
		{
			if(m_Used == m_vEntries.size())
				m_vEntries.emplace_back();
			auto &Entry = m_vEntries[m_Used++];
			Entry.m_Owner = pCaller;
			Entry.m_Bits = 0;
		}
		m_vEntries[m_Used - 1].m_Bits |= Bits;
		return true;
	}
	template<class THost>
	uint32_t Resolve(const THost &Host) const
	{
		uint32_t Result = 0;
		for(size_t i = 0; i < m_Used; ++i)
			if(Host.Active(m_vEntries[i].m_Owner.c_str()))
				Result |= m_vEntries[i].m_Bits;
		return Result;
	}
};

enum class EFilter : unsigned
{
	PARTICLES,
	JUMP,
	DEATH,
	EXPLOSION,
	FREEZE,
	HAMMER,
	MUZZLE,
	SPARKLE,
	TRAIL,
	DETAIL,
	QUADS,
	SPAWN,
	SOUND_JUMP,
	SOUND_DEATH,
	SOUND_HAMMER,
	SOUND_HOOK,
	SOUND_GUN,
	SOUND_GRENADE,
	SOUND_LASER,
	SOUND_SHOTGUN,
	SOUND_NINJA,
	SOUND_MOVE,
	SOUND_PAIN,
	SOUND_SPAWN,
	SOUND_SWITCH,
	SOUND_NOAMMO,
	SOUND_PICKUP,
	SOUND_FLAG,
	SOUND_MAP,
	OTHER_HOOK,
	OTHER_HAMMER,
	OTHER_AIRJUMP,
	COUNT,
};
struct SLocalSounds
{
	struct SHammer
	{
		bool m_Swing = false;
		float m_X = 0.f;
		float m_Y = 0.f;
	};
	SHammer m_aHits[2]{};
	bool m_Attached = false;

	bool NearHammer(float X, float Y) const
	{
		for(const auto &Hit : m_aHits)
		{
			const float Dx = X - Hit.m_X;
			const float Dy = Y - Hit.m_Y;
			if(Hit.m_Swing && Dx * Dx + Dy * Dy <= 96.f * 96.f)
				return true;
		}
		return false;
	}
};
static_assert(unsigned(EFilter::COUNT) <= 32);
constexpr uint32_t FilterBit(EFilter Filter) { return 1U << unsigned(Filter); }
}
#endif
