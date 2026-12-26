#ifndef TEEWEAVE_CORE_METRICS_H
#define TEEWEAVE_CORE_METRICS_H

#include <algorithm>
#include <cstddef>
#include <cstdint>

namespace tw
{
// 只统计最外层宿主回调。同步服务调用的成本归入发起者，避免在汇总中重复计时。
struct SModMetrics
{
	uint64_t m_Frames = 0;
	uint64_t m_Calls = 0;
	uint64_t m_TotalNs = 0;
	uint64_t m_PeakNs = 0;
	uint64_t m_Skipped = 0;
	size_t m_Heap = 0;

	double AverageUs() const { return m_Frames ? double(m_TotalNs) / double(m_Frames) / 1000.0 : 0.0; }

	void Sample(uint64_t Frame, uint64_t Duration)
	{
		if(m_Last != Frame)
		{
			m_Last = Frame;
			m_InFrame = 0;
		}
		++m_Calls;
		m_TotalNs += Duration;
		m_InFrame += Duration;
		m_PeakNs = std::max(m_InFrame, m_PeakNs);
	}

private:
	uint64_t m_Last = 0;
	uint64_t m_InFrame = 0;
};

struct SDrawBudget
{
	uint64_t m_LimitNs = 0;
	uint64_t m_UsedNs = 0;
	bool Exhausted() const { return m_LimitNs && m_UsedNs >= m_LimitNs; }
};
}

#endif
