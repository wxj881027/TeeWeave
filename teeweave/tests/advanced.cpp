#define TW_PLUGIN_BUILD
#include <teeweave/build.h>
#include <teeweave/sdk.hpp>

#include <engine/console.h>
#include <game/client/gameclient.h>
#include <game/internal.h>

#include <cstdlib>
#include <cstring>

namespace
{
// 验证独立 DLL 获取当前构建的客户端对象。走原版按键绑定的按下和释放路径。
// 同一帧连续执行两次会让计分板在渲染前关闭，所以跨过一个真实绘制周期。
class CAdvanced
{
	teeweave::Host m_Host;
	int m_Frames = 0;
	bool m_Walk = false;
	float m_Start = 0.f;
	bool m_Finished = false;

public:
	explicit CAdvanced(teeweave::Host Host) : m_Host(Host) {}

	bool Load()
	{
		if(std::strcmp(m_Host->build, TW_BUILD_ID) != 0)
			return false;
		char aWalk[2]{};
		size_t Length = 0;
		m_Walk = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_SCENE") == 0 && Length == 2 && aWalk[0] == '1';
		return m_Host.On("frame", [](void *pUser, const TwCall *pCall) {
			auto &Self = *static_cast<CAdvanced *>(pUser);
			const auto *pContext = static_cast<const tw::SGameContext *>(pCall->internal);
			if(!pContext || !pContext->m_pGame)
				return TwError("client context required");
			auto *pConsole = pContext->m_pGame->Console();
			if(Self.m_Walk)
			{
				// 回环测试服中用原版按键让两个视角拉开距离。测试结束前释放按键。
				auto &Game = *pContext->m_pGame;
				if(Self.m_Finished || !Game.m_Snap.m_pLocalCharacter)
					return TwNil();
				const auto X = Game.m_LocalCharacterPos.x;
				if(Self.m_Frames == 0)
				{
					Self.m_Start = X;
					pConsole->ExecuteLineStroked(1, "+right", IConsole::CLIENT_ID_UNSPECIFIED);
					pConsole->ExecuteLineStroked(1, "+jump", IConsole::CLIENT_ID_UNSPECIFIED);
				}
				else if(Self.m_Frames == 12)
					pConsole->ExecuteLineStroked(0, "+jump", IConsole::CLIENT_ID_UNSPECIFIED);
				else if(X > Self.m_Start + 960 || Self.m_Frames >= 415)
				{
					pConsole->ExecuteLineStroked(0, "+right", IConsole::CLIENT_ID_UNSPECIFIED);
					Self.m_Host.Log(X > Self.m_Start + 960 ? "TW_WALK_END" : "TW_WALK_TIMEOUT");
					Self.m_Finished = true;
				}
				++Self.m_Frames;
				return TwNil();
			}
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
