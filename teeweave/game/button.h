#ifndef TEEWEAVE_GAME_BUTTON_H
#define TEEWEAVE_GAME_BUTTON_H

namespace tw
{
// 按键计数器低位表示按下。只叠加按下，不屏蔽手动输入。
// 插件松开后保留成对的增量，避免服务器把向后跳变解释为一串按键。
class CButtonOverlay
{
	int m_Offset = 0;
	bool m_Held = false;

public:
	bool Held() const { return m_Held; }
	bool Empty() const { return !m_Held && !m_Offset; }
	bool Apply(int &Counter, bool WantPress, int Mask)
	{
		const bool Next = WantPress && !(Counter & 1);
		const bool Changed = m_Held != Next;
		if(m_Held && !WantPress && !(Counter & 1))
			m_Offset = (m_Offset + 2) & Mask;
		m_Held = Next;
		if(Next || m_Offset || Changed)
			Counter = ((Counter & Mask) + m_Offset + int(Next)) & Mask;
		return Changed;
	}
};
}

#endif
