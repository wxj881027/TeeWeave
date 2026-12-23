#define TW_PLUGIN_BUILD
#include <teeweave/build.h>
#include <teeweave/sdk.hpp>

#include <engine/console.h>
#include <game/client/gameclient.h>
#include <game/internal.h>

#include <cstring>

namespace
{
// 验证独立 DLL 获取当前构建的客户端对象。走原版按键绑定的按下和释放路径。
// 同一帧连续执行两次会让计分板在渲染前关闭，所以跨过一个真实绘制周期。
class CAdvanced
{
	teeweave::Host m_Host;
	int m_Frames = 0;

public:
	explicit CAdvanced(teeweave::Host Host) : m_Host(Host) {}

	bool Load()
	{
		if(std::strcmp(m_Host->build, TW_BUILD_ID) != 0)
			return false;
		return m_Host.On("frame", [](void *pUser, const TwCall *pCall) {
			auto &Self = *static_cast<CAdvanced *>(pUser);
			const auto *pContext = static_cast<const tw::SGameContext *>(pCall->internal);
			if(!pContext || !pContext->m_pGame)
				return TwError("client context required");
			auto *pConsole = pContext->m_pGame->Console();
			if(Self.m_Frames == 0 || Self.m_Frames == 45)
			{
				const bool Press = Self.m_Frames == 0;
				pConsole->ExecuteLineStroked(Press, "+scoreboard", IConsole::CLIENT_ID_UNSPECIFIED);
				Self.m_Host.Log(Press ? "TW_BOARD_PRESS" : "TW_BOARD_RELEASE");
			}
			++Self.m_Frames;
			return TwNil();
		}, this);
	}
};
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
	return teeweave::Plugin<CAdvanced>(Major, "test.advanced");
}
