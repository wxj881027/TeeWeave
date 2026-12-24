#ifndef TEEWEAVE_GAME_AUDIO_WINDOW_H
#define TEEWEAVE_GAME_AUDIO_WINDOW_H

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>

namespace tw
{
// 只在主线程提交请求。混音线程发布最近一小段立体声，双方均不等待对方。
class CAudioWindow
{
	enum EState : uint32_t { EMPTY, REQUESTED, COPYING, READY };
	static_assert(std::atomic<EState>::is_always_lock_free);
	std::atomic<EState> m_State{EMPTY};
	struct SBlock
	{
		std::array<short, 1024> m_aData;
		unsigned m_Size = 0;
		int m_Rate = 0;
	};
	SBlock m_Pending{};
	SBlock m_Current{};
	uint32_t m_Sequence = 0;

public:
	void Publish(const short *pStereo, unsigned Frames, int Rate)
	{
		if(!Frames || m_State.load(std::memory_order_relaxed) != REQUESTED)
			return;
		EState Expected = REQUESTED;
		if(!m_State.compare_exchange_strong(Expected, COPYING, std::memory_order_acquire))
			return;
		const unsigned Count = std::min(Frames, unsigned(m_Pending.m_aData.size() / 2));
		std::copy_n(pStereo + (Frames - Count) * 2, Count * 2, m_Pending.m_aData.begin());
		m_Pending.m_Size = Count * 2;
		m_Pending.m_Rate = Rate;
		m_State.store(READY, std::memory_order_release);
	}

	// 只有主线程读取。多个 Mod 在下一块发布前看到同一份数据和序号。
	unsigned Read(double *pOut, unsigned Capacity)
	{
		const EState State = m_State.load(std::memory_order_acquire);
		if(State == READY)
		{
			m_Current = m_Pending;
			++m_Sequence;
		}
		if(State == EMPTY || State == READY)
			m_State.store(REQUESTED, std::memory_order_release);
		if(!m_Current.m_Size || Capacity < 2 + m_Current.m_Size)
			return 0;
		pOut[0] = m_Current.m_Rate;
		pOut[1] = m_Sequence;
		for(unsigned i = 0; i < m_Current.m_Size; ++i)
			pOut[i + 2] = m_Current.m_aData[i] / 32768.0;
		return 2 + m_Current.m_Size;
	}

	// 仅在音频设备停止时调用。
	void Reset()
	{
		m_State.store(EMPTY, std::memory_order_relaxed);
		m_Current.m_Size = 0;
	}
};
}

#endif
