#define TW_PLUGIN_BUILD
#include <teeweave/sdk.hpp>

#include <SDL_events.h>
#include <SDL_keyboard.h>

#include <cstdlib>
#include <fstream>
#include <string>

namespace
{
// 只向隔离测试客户端的 SDL 队列提交事件。Python 在取证完成后才通知下一步，
// 避免截图、磁盘写入或慢帧使操作越过断言，也不会移动系统鼠标。
class CTouchTest
{
	teeweave::Host m_Host;
	int m_Step = 0;
	int m_Phase = -1;
	float m_X = 0, m_Y = 0, m_EndX = 0;
	std::string m_Mode, m_Input;

	TwValue Step()
	{
		if(m_Phase < 0)
		{
			std::ifstream Command("tw-touch.step");
			int Index;
			if(!(Command >> Index) || Index <= m_Step)
				return TwNil();
			if(!(Command >> m_Mode >> m_X >> m_Y >> m_EndX))
				return TwError("invalid test gesture");
			m_Input.clear();
			std::getline(Command >> std::ws, m_Input);
			m_Step = Index;
			m_Phase = 0;
		}
		const int Phase = m_Phase++;
		const int End = m_Mode == "drag" ? 8 : 3;
		SDL_Event Event{};
		if((m_Mode == "tap" || m_Mode == "text" || m_Mode == "drag") &&
			(Phase == 0 || Phase == End || (m_Mode == "drag" && Phase < End)))
		{
			Event.type = Phase == 0 ? SDL_FINGERDOWN : Phase == End ? SDL_FINGERUP : SDL_FINGERMOTION;
			Event.tfinger.touchId = 1;
			Event.tfinger.fingerId = 1;
			Event.tfinger.x = m_Mode == "drag" ? m_X + (m_EndX - m_X) * float(Phase) / End : m_X;
			Event.tfinger.dx = Event.type == SDL_FINGERMOTION ? (m_EndX - m_X) / End : 0.f;
			Event.tfinger.y = m_Y;
		}
		else if(m_Mode == "text" && Phase == 7)
		{
			Event.type = SDL_TEXTINPUT;
			if(SDL_strlcpy(Event.text.text, m_Input.c_str(), sizeof(Event.text.text)) >= sizeof(Event.text.text))
				return TwError("text fixture too long");
		}
		else if((m_Mode == "key" || m_Mode == "hold") && (Phase == 0 || Phase == 4 || (m_Mode == "hold" && Phase == 2)))
		{
			Event.type = Phase == 4 ? SDL_KEYUP : SDL_KEYDOWN;
			Event.key.state = Phase == 4 ? SDL_RELEASED : SDL_PRESSED;
			Event.key.repeat = Phase == 2;
			Event.key.keysym.scancode = SDL_GetScancodeFromName(m_Input.c_str());
			if(Event.key.keysym.scancode == SDL_SCANCODE_UNKNOWN)
				return TwError("unknown test scancode");
			Event.key.keysym.sym = SDL_GetKeyFromScancode(Event.key.keysym.scancode);
		}
		else if(m_Mode == "wheel" && Phase == 0)
		{
			Event.type = SDL_MOUSEWHEEL;
			Event.wheel.y = m_Y < 0 ? -1 : 1;
		}
		if(Event.type && SDL_PushEvent(&Event) != 1)
			return TwError("SDL test event rejected");
		if(Phase == 16)
		{
			m_Host.Log(("TW_TOUCH_DONE " + std::to_string(m_Step) + ".").c_str());
			m_Phase = -1;
		}
		return TwNil();
	}

public:
	explicit CTouchTest(teeweave::Host Host) : m_Host(Host) {}

	bool Load()
	{
		char aTest[2]{};
		size_t Length = 0;
		if(getenv_s(&Length, aTest, sizeof(aTest), "TW_TEST_GESTURES") != 0 || Length != 2 || aTest[0] != '1')
			return false;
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
