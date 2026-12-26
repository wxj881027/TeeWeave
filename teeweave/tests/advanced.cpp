#define TW_PLUGIN_BUILD
#include <teeweave/build.h>
#include <teeweave/sdk.hpp>

#include <engine/console.h>
#include <engine/keys.h>
#include <game/client/gameclient.h>
#include <game/internal.h>

#include <algorithm>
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
	bool m_Practice = false;
	bool m_TestPartner = false;
	bool m_TestPresses = false;
	bool m_TestPointer = false;
	bool m_TestDraft = false;
	bool m_DraftEscape = false;
	bool m_TestBrush = false;
	int m_BrushStage = 0;
	int m_DraftStage = 0;
	int m_PointerStage = 0;
	vec2 m_InitialDelta{};
	int m_PressStage = 0;
	int m_PressStart = 0;
	int m_PartnerStage = 0;
	int m_FirstActive = -1, m_FirstOther = -1;
	bool m_SawNeutral = false;
	float m_Start = 0.f;
	bool m_Finished = false;

	static __declspec(noinline) void MoveMouse(CComponent *pComponent)
	{
		pComponent->OnCursorMove(16.f, 8.f, IInput::CURSOR_MOUSE);
	}

	TwValue BrushTest(CGameClient &Game, IConsole *pConsole)
	{
		auto &Pos = Game.m_Controls.m_aMousePos[0];
		if(m_BrushStage <= 1)
		{
			const auto Original = Pos;
			Pos = vec2(200.f, 200.f);
			MoveMouse(&Game.m_Controls);
			const vec2 Change = Pos;
			Pos = Original;
			if(m_BrushStage == 0)
			{
				if(Change.x < 35.f || Change.x > 80.f || Change.y < 33.f || Change.y > 53.f)
					return TwError("game pointer not clipped to viewport");
				m_Host.Log("TW_POINTER_CLAMPED");
				++m_BrushStage;
				return TwNil();
			}
			if(Change.x < 190.f || Change.y < 190.f)
				return TwNil();
			m_Host.Log("TW_CLIP_RELEASED");
			pConsole->ExecuteLineStroked(1, "+tw_action qm.draw", IConsole::CLIENT_ID_UNSPECIFIED);
		}
		if(m_BrushStage <= 23)
			Pos = vec2(8.f * m_BrushStage - 96.f, -84.f);
		else if(m_BrushStage == 24)
		{
			pConsole->ExecuteLineStroked(0, "+tw_action qm.draw", IConsole::CLIENT_ID_UNSPECIFIED);
			m_Host.Log("TW_BRUSH_UP");
		}
		++m_BrushStage;
		return TwNil();
	}

	TwValue DraftTest(CGameClient &Game, IConsole *pConsole)
	{
		// 测试目录内模拟两次聊天中断。只在显式按回车之后，回环服务器才应收到原公聊草稿。
		const auto &Address = Game.Client()->ServerAddress();
		if(Address.type != NETTYPE_IPV4 || Address.ip[0] != 127 || Address.ip[1] || Address.ip[2] || Address.ip[3] != 1)
			return TwError("draft test only runs on IPv4 loopback");
		if(Game.m_Chat.IsActive())
			return TwNil();
		if(m_DraftStage < 2)
		{
			pConsole->ExecuteLine(m_DraftStage == 0 ? "chat all TW_PUBLIC_DRAFT" : "chat team TW_TEAM_DRAFT", IConsole::CLIENT_ID_UNSPECIFIED);
			if(!Game.m_Chat.IsActive())
				return TwError("test chat did not open");
			if(m_DraftEscape)
			{
				IInput::CEvent Escape{};
				Escape.m_Flags = IInput::FLAG_PRESS;
				Escape.m_Key = KEY_ESCAPE;
				CComponent *volatile pComponent = &Game.m_Chat;
				pComponent->OnInput(Escape);
				if(Game.m_Chat.IsActive())
					return TwError("test escape did not close chat");
			}
			++m_DraftStage;
			return TwNil();
		}
		if(m_DraftStage == 2)
		{
			pConsole->ExecuteLine("chat all", IConsole::CLIENT_ID_UNSPECIFIED);
			if(!Game.m_Chat.IsActive())
				return TwError("test chat did not reopen");
			m_Host.Log("TW_DRAFT_ENTER");
			IInput::CEvent Enter{};
			Enter.m_Flags = IInput::FLAG_PRESS;
			Enter.m_Key = KEY_RETURN;
			CComponent *volatile pComponent = &Game.m_Chat;
			pComponent->OnInput(Enter);
			++m_DraftStage;
		}
		return TwNil();
	}

	TwValue PressTest(CGameClient &Game, IConsole *pConsole)
	{
		const auto Stroke = [&](int Down, const char *pName) {
			pConsole->ExecuteLineStroked(Down, pName, IConsole::CLIENT_ID_UNSPECIFIED);
		};
		if(m_TestPointer && m_PointerStage < 3)
		{
			// 只向游戏组件传送相对增量，不移动 Windows 光标。保留原有方向。
			auto &Pos = Game.m_Controls.m_aMousePos[0];
			const auto Original = Pos;
			const vec2 Start(55.f, 45.f);
			Pos = Start;
			MoveMouse(&Game.m_Controls);
			const vec2 Change = Pos - Start;
			Pos = Original;
			if(m_PointerStage == 0)
			{
				if(Change.x <= 0.f || Change.y <= 0.f)
					return TwError("no mouse movement");
				m_InitialDelta = Change;
				Stroke(1, "+tw_action rushie.precision");
			}
			else if(m_PointerStage == 1)
			{
				Stroke(0, "+tw_action rushie.precision");
				if(distance(Change, m_InitialDelta * 0.25f) > 0.01f)
					return TwError("mouse multiplier not applied");
			}
			else
			{
				if(distance(Change, m_InitialDelta) > 0.01f)
					return TwError("mouse multiplier not released");
				m_Host.Log("TW_MOUSE_RESTORED");
			}
			++m_PointerStage;
			return TwNil();
		}
		if(m_Frames++ > 420)
		{
			Stroke(0, "+left");
			Stroke(0, "+right");
			return TwError("short press timeout");
		}
		const int Tick = Game.Client()->PredGameTick(0);
		if(!m_PressStage)
		{
			m_PressStart = Tick;
			Stroke(1, "+left");
			Stroke(1, "+right");
			Stroke(1, "+jump");
			Stroke(0, "+jump");
			Stroke(1, "+hook");
			Stroke(0, "+hook");
			m_PressStage = 1;
			return TwNil();
		}
		const auto *pInput = reinterpret_cast<const CNetObj_PlayerInput *>(Game.Client()->GetInput(Tick));
		if(!pInput || Tick <= m_PressStart)
			return TwNil();
		if(m_PressStage == 1)
		{
			for(int T = std::max(Tick - 12, m_PressStart); T <= Tick; T++)
			{
				const auto *pTap = reinterpret_cast<const CNetObj_PlayerInput *>(Game.Client()->GetInput(T));
				if(pTap && pTap->m_Jump && pTap->m_Hook && pTap->m_Direction == 1)
				{
					m_Host.Log("TW_SHORT_PRESS");
					m_PressStage = 2;
					break;
				}
			}
		}
		if(m_PressStage == 2 && !pInput->m_Jump && !pInput->m_Hook && pInput->m_Direction == 1)
		{
			Stroke(0, "+right");
			m_PressStage = 3;
		}
		else if(m_PressStage == 3 && pInput->m_Direction == -1)
		{
			Stroke(0, "+left");
			m_PressStage = 4;
		}
		else if(m_PressStage == 4 && !pInput->m_Direction && !pInput->m_Jump && !pInput->m_Hook)
		{
			m_Host.Log("TW_SHORT_RELEASE");
			m_Finished = true;
		}
		return TwNil();
	}

	TwValue PartnerTest(CGameClient &Game, IConsole *pConsole)
	{
		auto Stroke = [&](int Press) {
			for(const char *pKey : {"+tw_action arghena.right", "+tw_action arghena.jump", "+tw_action arghena.hook", "+tw_action arghena.fire", "+tw_action waesta.fire"})
				pConsole->ExecuteLineStroked(Press, pKey, IConsole::CLIENT_ID_UNSPECIFIED);
		};
		if(m_Frames++ > 570)
		{
			Stroke(0);
			return TwError("partner control timeout");
		}
		const int Tick = Game.Client()->PredGameTick(0);
		const auto *pA = reinterpret_cast<const CNetObj_PlayerInput *>(Game.Client()->GetInput(Tick));
		const auto *pB = reinterpret_cast<const CNetObj_PlayerInput *>(Game.Client()->GetInput(Tick, 1));
		if(!pA || !pB)
			return TwNil();
		if(!m_PartnerStage)
		{
			m_FirstActive = pA->m_Fire;
			m_FirstOther = pB->m_Fire;
			Stroke(1);
			m_PartnerStage++;
			return TwNil();
		}
		if(pA->m_Direction || pA->m_Hook || pA->m_Jump)
			return TwError("partner direction applied to main");
		const int A = (pA->m_Fire - m_FirstActive) & INPUT_STATE_MASK;
		const int B = (pB->m_Fire - m_FirstOther) & INPUT_STATE_MASK;
		if(A > 4 || B > 4)
			return TwError("extra fire event");
		if(A != m_PartnerStage || B != m_PartnerStage)
			return TwNil();
		const int Held = m_PartnerStage & 1;
		if(pB->m_Direction != Held || pB->m_Jump != Held || pB->m_Hook != Held)
			return TwError("partner did not follow held action");
		if(m_PartnerStage == 1)
			Stroke(0);
		else if(m_PartnerStage == 2)
			Stroke(1);
		else if(m_PartnerStage == 3)
			m_Host.Log("TW_PARTNER_HELD");
		else
		{
			Stroke(0);
			m_Finished = true;
			m_Host.Log("TW_PARTNER_RESTORED");
		}
		m_PartnerStage++;
		return TwNil();
	}

public:
	explicit CAdvanced(teeweave::Host Host) : m_Host(Host) {}

	bool Load()
	{
		if(std::strcmp(m_Host->build, TW_BUILD_ID) != 0)
			return false;
		char aWalk[2]{};
		size_t Length = 0;
		m_Walk = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_SCENE") == 0 && Length == 2 && aWalk[0] == '1';
		m_TestBrush = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_BRUSH") == 0 && Length == 2 && aWalk[0] == '1';
		m_TestDraft = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_DRAFT") == 0 && Length == 2 && (aWalk[0] == '1' || aWalk[0] == '2');
		m_DraftEscape = m_TestDraft && aWalk[0] == '2';
		m_TestPointer = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_POINTER") == 0 && Length == 2 && aWalk[0] == '1';
		m_TestPresses = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_PRESSES") == 0 && Length == 2 && aWalk[0] == '1';
		m_TestPartner = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_PARTNER") == 0 && Length == 2 && aWalk[0] == '1';
		m_Practice = getenv_s(&Length, aWalk, sizeof(aWalk), "TW_TEST_PRACTICE") == 0 && Length == 2 && aWalk[0] == '1';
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
				if(Self.m_TestBrush)
					return Self.BrushTest(Game, pConsole);
				if(Self.m_TestDraft)
					return Self.DraftTest(Game, pConsole);
				if(Self.m_TestPresses)
					return Self.PressTest(Game, pConsole);
				if(Self.m_TestPartner)
					return Self.PartnerTest(Game, pConsole);
				const auto X = Game.m_LocalCharacterPos.x;
				if(Self.m_Practice && Game.Client()->DummyConnected() && Self.m_Frames <= 98)
				{
					// 练习占用控制时，真实输入历史和在线角色都不得执行这些移动、发射和钩。
					const int F = Self.m_Frames++;
					auto Stroke = [&](int Press, const char *pKey) {
						pConsole->ExecuteLineStroked(Press, pKey, IConsole::CLIENT_ID_UNSPECIFIED);
					};
					if(F == 0)
					{
						Self.m_Start = X;
						Stroke(1, "+right");
						Stroke(1, "+jump");
					}
					else if(F == 12)
						Stroke(0, "+jump");
					else if(F == 42)
						Stroke(1, "+fire");
					else if(F == 49)
						Stroke(0, "+fire");
					else if(F == 68)
						Stroke(0, "+right");
					else if(F == 76)
						Stroke(1, "+hook");
					else if(F == 86)
						Stroke(0, "+hook");
					if(F >= 8)
					{
						const auto *pInput = reinterpret_cast<const CNetObj_PlayerInput *>(Game.Client()->GetInput(Game.Client()->PredGameTick(0)));
						if(pInput)
						{
							if(pInput->m_Direction || pInput->m_Hook || pInput->m_Jump || (pInput->m_Fire & 1) ||
								pInput->m_WantedWeapon || absolute(X - Self.m_Start) > 2.f)
								return TwError("practice input leaked to real character");
							Self.m_SawNeutral = true;
						}
					}
					if(F == 98)
					{
						Self.m_Host.Log(Self.m_SawNeutral ? "TW_PRACTICE_NEUTRAL" : "TW_PRACTICE_NO_INPUT");
						Self.m_Finished = true;
					}
					return TwNil();
				}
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
