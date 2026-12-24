#define TW_PLUGIN_BUILD
#include <teeweave/sdk.hpp>

#include <SDL_events.h>
#include <cstdlib>

namespace
{
// 仅在独立桌面的测试客户端中运行。SDL 事件只进入当前进程，完全不操作系统光标。
struct SStep
{
	float m_X;
	float m_Y;
	const char *m_pLabel;
	float m_EndX = 0;
};
constexpr SStep STEPS[]{
	{1014, 501, "TW_TOUCH_ENABLED"},
	{1014, 586, "TW_TOUCH_REVIEW"},
	{480, 489, "TW_TOUCH_CANCEL"},
	{1014, 586, "TW_TOUCH_REPEAT"},
	{798, 489, "TW_TOUCH_ACCEPT"},
	{1014, 586, "TW_TOUCH_REVOKE"},
	{220, 181, "TW_TOUCH_SELECT"},
	{1014, 501, "TW_TOUCH_BUBBLES"},
	{864, 501, "TW_TOUCH_OPTIONS"},
	{327, 336, "TW_TOUCH_DURATION"},
	{1014, 80, "TW_TOUCH_BACK"},
	{1014, 501, "TW_TOUCH_DISABLE"},
};

constexpr SStep OPTIONS[]{
	{1053, 149, "TW_TOUCH_LARGER"},
	{1053, 254, "TW_TOUCH_DOCK"},
	{564, 307, "TW_TOUCH_MARGIN", 825},
	{1000, 650, "TW_TOUCH_RESET"},
};

class CTouchTest
{
	teeweave::Host m_Host;
	size_t m_Frame = 0;
	bool m_Options = false;

	TwValue Step()
	{
		const auto Frame = m_Frame++;
		const auto Index = Frame / 30;
		if(!Index || Index > (m_Options ? sizeof(OPTIONS) : sizeof(STEPS)) / sizeof(SStep))
			return TwNil();
		const auto &Step = m_Options ? OPTIONS[Index - 1] : STEPS[Index - 1];
		const auto Phase = Frame % 30;
		const auto End = Step.m_EndX ? 8u : 3u;
		if(Phase == 0 || Phase == End || (Step.m_EndX && Phase < End))
		{
			SDL_Event Event{};
			Event.type = Phase == 0 ? SDL_FINGERDOWN : Phase == End ? SDL_FINGERUP : SDL_FINGERMOTION;
			Event.tfinger.touchId = 1;
			Event.tfinger.fingerId = 1;
			Event.tfinger.x = (Step.m_EndX ? Step.m_X + (Step.m_EndX - Step.m_X) * float(Phase) / End : Step.m_X) / 1280.f;
			Event.tfinger.dx = Event.type == SDL_FINGERMOTION ? (Step.m_EndX - Step.m_X) / End / 1280.f : 0.f;
			Event.tfinger.y = Step.m_Y / 720.f;
			if(SDL_PushEvent(&Event) != 1)
				return TwError("SDL touch event rejected");
		}
		if(Phase == 10)
			m_Host.Log(Step.m_pLabel);
		return TwNil();
	}

public:
	explicit CTouchTest(teeweave::Host Host) : m_Host(Host) {}

	bool Load()
	{
		char aTest[2]{};
		size_t Length = 0;
		if(getenv_s(&Length, aTest, sizeof(aTest), "TW_TEST_GESTURES") != 0 || Length != 2)
			return false;
		m_Options = aTest[0] == '2';
		return (m_Options || aTest[0] == '1') && m_Host.On("frame", [](void *pUser, const TwCall *) {
				return static_cast<CTouchTest *>(pUser)->Step();
			}, this);
	}
};
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
	return teeweave::Plugin<CTouchTest>(Major, "test.touch");
}
