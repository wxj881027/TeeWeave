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
	const char *m_pInput = nullptr;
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

constexpr SStep MANAGER[]{
	{220, 374, "TW_TOUCH_PICK"},
	{1014, 501, "TW_TOUCH_START"},
	{1014, 586, "TW_TOUCH_PERMISSION"},
	{798, 489, "TW_TOUCH_GRANT"},
	{186, 466, "TW_TOUCH_MINI"},
	{1063, 290, "TW_TOUCH_PLUS"},
	{785, 393, "TW_TOUCH_CORNER"},
	{678, 444, "TW_TOUCH_SLIDE", 876},
	{1022, 238, "TW_TOUCH_DEFAULT"},
	{165, 237, "TW_TOUCH_BUBBLE"},
	{1047, 157, "TW_TOUCH_ON"},
	{747, 460, "TW_TOUCH_CUSTOM"},
	{1014, 80, "TW_TOUCH_RETURN"},
	{1047, 157, "TW_TOUCH_OFF"},
	{622, 80, "TW_TOUCH_ORIGINAL"},
	{622, 80, "TW_TOUCH_CENTER"},
	{120, 82, "TW_TOUCH_FILTER", 0, "mini.view"},
	{548, 80, "TW_TOUCH_CLEAR"},
	{180, 526, "TW_TOUCH_SELF"},
	{1047, 157, "TW_TOUCH_STOP"},
};

class CTouchTest
{
	teeweave::Host m_Host;
	size_t m_Frame = 0;
	const SStep *m_pSteps = nullptr;
	size_t m_NumSteps = 0;

	TwValue Step()
	{
		const auto Frame = m_Frame++;
		const auto Index = Frame / 30;
		if(!Index || Index > m_NumSteps)
			return TwNil();
		const auto &Step = m_pSteps[Index - 1];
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
		if(Phase == 7 && Step.m_pInput)
		{
			SDL_Event Input{};
			Input.type = SDL_TEXTINPUT;
			SDL_strlcpy(Input.text.text, Step.m_pInput, sizeof(Input.text.text));
			if(SDL_PushEvent(&Input) != 1)
				return TwError("SDL text input rejected");
		}
		if(Phase == (Step.m_pInput ? 15u : 10u))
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
		switch(aTest[0])
		{
		case '1': m_pSteps = STEPS; m_NumSteps = sizeof(STEPS) / sizeof(SStep); break;
		case '2': m_pSteps = OPTIONS; m_NumSteps = sizeof(OPTIONS) / sizeof(SStep); break;
		case '3': m_pSteps = MANAGER; m_NumSteps = sizeof(MANAGER) / sizeof(SStep); break;
		default: return false;
		}
		return m_Host.On("frame", [](void *pUser, const TwCall *) {
				return static_cast<CTouchTest *>(pUser)->Step();
			}, this);
	}
};
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
	return teeweave::Plugin<CTouchTest>(Major, "test.touch");
}
