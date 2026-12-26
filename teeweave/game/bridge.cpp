#include "bridge.h"

#include <base/str.h>
#include <base/time.h>

#include <engine/client/keyboard.h>
#include <engine/console.h>
#include <engine/graphics.h>
#include <engine/keys.h>
#include <engine/shared/config.h>
#include <engine/textrender.h>

#include <game/client/gameclient.h>
#include <game/client/lineinput.h>

#include <mods/catalog.h>

#include <algorithm>

namespace tw
{
CBridge::CBridge(CGameClient &Game) :
	m_Game(Game),
	m_ModPage(m_Platform),
	m_Context{&Game, nullptr},
	m_aSettings{{
		{"cl_showhud", &g_Config.m_ClShowhud, 0, 1, {}},
		{"cl_showhud_score", &g_Config.m_ClShowhudScore, 0, 1, {}},
		{"cl_showhud_timer", &g_Config.m_ClShowhudTimer, 0, 1, {}},
		{"cl_nameplates", &g_Config.m_ClNamePlates, 0, 1, {}},
		{"cl_nameplates_own", &g_Config.m_ClNamePlatesOwn, 0, 1, {}},
		{"cl_nameplates_offset", &g_Config.m_ClNamePlatesOffset, 10, 50, {}},
	}},
	m_Journal(CCatalog::DefaultRoot())
{
	m_Platform.ConsoleInit(Game.Console());
	Game.Console()->Register("tw_enable", "s[id]", CFGFLAG_CLIENT, [](IConsole::IResult *pResult, void *pUser) {
		static_cast<CBridge *>(pUser)->m_Game.m_Menus.RequestTeeWeaveEnable(pResult->GetString(0));
	}, this, "Enable a mod, opening the permission dialog when needed");
	Game.Console()->Register("tw_settings", "?s[view]", CFGFLAG_CLIENT | CFGFLAG_STORE, [](IConsole::IResult *pResult, void *pUser) {
		const bool Original = pResult->NumArguments() && !str_comp(pResult->GetString(0), "original");
		static_cast<CBridge *>(pUser)->m_Game.m_Menus.OpenTeeWeave(nullptr, Original);
	}, this, "Open the TeeWeave mod settings. Use tw_settings original to bypass page mods");
	Game.Console()->Register("tw_options", "s[id]", CFGFLAG_CLIENT | CFGFLAG_STORE, [](IConsole::IResult *pResult, void *pUser) {
		auto &Self = *static_cast<CBridge *>(pUser);
		Self.m_Game.m_Menus.OpenTeeWeave(pResult->GetString(0));
	}, this, "Open the selected mod's own settings");
	// 兼容旧版 DDNet 绑定。声明过的动作只交给唯一的所属插件。
	Game.Console()->Register("+tw_action", "s[action]", CFGFLAG_CLIENT, [](IConsole::IResult *pResult, void *pUser) {
		auto &Self = *static_cast<CBridge *>(pUser);
		Self.LegacyAction(pResult->GetString(1), pResult->GetInteger(0) != 0);
	}, this, "Notify authorized TeeWeave mods of a named key action");
	m_Platform.SetBeforeReload([](void *pUser, bool ResetMap) {
		auto &Self = *static_cast<CBridge *>(pUser);
		Self.m_BindingsDirty = true;
		std::erase_if(Self.m_BindingFocus, [&](const auto &Owner) { return !Self.m_Platform.Retained(Owner); });
		if(ResetMap)
			Self.DropRenderer();
		Self.ClearBatches(true);
		if(!Self.m_Follow.m_Owner.empty() && !Self.m_Platform.Retained(Self.m_Follow.m_Owner))
			Self.m_Follow = {};
		if(Self.m_Practice.Active() && !Self.m_Platform.Retained(Self.m_Practice.Owner()) &&
			!Self.m_Platform.RefreshingPermissions(Self.m_Practice.Owner()))
			Self.StopPractice();
		for(auto &State : Self.m_aProfile)
			if(!State.m_Owner.empty() && !Self.m_Platform.Retained(State.m_Owner))
				State.m_Name.clear();
		Self.m_RefreshMap = Self.m_HasMap;
		for(auto &Setting : Self.m_aSettings)
		{
			if(Self.m_Platform.Retained(Setting.m_Owner))
				continue;
			Setting.m_Owner.clear();
			Setting.m_PlayerChanged = false;
		}
	}, this);
	RegisterGame();
	RegisterWorld();
	RegisterControls();
	RegisterSocial();
	RegisterFollow();
	RegisterActions();
	RegisterProfile();
	RegisterPractice();
	RegisterMap();
	RegisterGeometry();
	RegisterDraw();
	RegisterScene();
	RegisterView();
	RegisterFilters();
	RegisterTextures();
	RegisterBatches();
}

void CBridge::Start()
{
	m_Running = true;
	m_Platform.Start();
	RefreshBindings();
}

void CBridge::Shutdown()
{
	if(!m_Running)
		return;
	Reset();
	ClearBindingEditor();
	m_Running = false;
	m_Platform.Shutdown();
	m_Journal.Stop();
}

bool CBridge::InWorld() const
{
	const auto State = m_Game.Client()->State();
	return m_HasMap && (State == IClient::STATE_ONLINE || State == IClient::STATE_DEMOPLAYBACK);
}

bool CBridge::Playing() const
{
	// 控制台、聊天、口令、菜单编辑和输入法事件均不能进入游戏按键接口。
	if(!m_HasMap || m_Game.Client()->State() != IClient::STATE_ONLINE)
		return false;
	auto *pGraphics = dynamic_cast<IEngineGraphics *>(m_Game.Graphics());
	return pGraphics && pGraphics->WindowActive() &&
	       !m_Game.m_GameConsole.IsActive() && !m_Game.m_Menus.IsActive() &&
	       !m_Game.m_Chat.IsActive() && !CLineInput::GetActiveInput();
}

bool CBridge::ShowHud() const
{
	if(!InWorld() || !m_Game.m_Snap.m_pGameInfoObj)
		return false;
#if defined(CONF_VIDEORECORDER)
	if(IVideo::Current())
		return g_Config.m_ClVideoShowhud;
#endif
	return g_Config.m_ClShowhud;
}

bool CBridge::Input(const IInput::CEvent &Event)
{
	if((Event.m_Flags & IInput::FLAG_TEXT) != 0 ||
		(Event.m_Flags & (IInput::FLAG_PRESS | IInput::FLAG_RELEASE)) == 0 ||
		Event.m_Key <= KEY_FIRST || Event.m_Key >= KEY_LAST || !m_Running)
		return false;
	const bool Raw = !(Event.m_Flags & IInput::FLAG_REPEAT) && m_Platform.Listening("game.input");
	if(!Raw && !m_Bindings.HasMappings() && m_Strokes.Empty() && m_BindingFocus.empty() && !(Event.m_Flags & IInput::FLAG_REPEAT))
		return false;
	if(!Playing() || m_Game.m_KeyBinder.IsActive())
	{
		CancelBindings();
		return false;
	}
	if(Raw)
		m_Platform.Emit("game.input", {TwNumber(Event.m_Key), TwBool(Event.m_Flags & IInput::FLAG_PRESS), TwString(KeyName(Event.m_Key))}, &m_Context);
	return ShortcutInput(Event);
}

void CBridge::Snapshot(bool DummySwapped)
{
	m_Preview.NewSnapshot();
	m_Drafts.Clear();
	if(!m_HasMap || !m_Platform.Listening("tick"))
		return;
	CRequest<bool> Dismiss;
	m_pDismiss = &Dismiss;
	m_Platform.Emit("tick", {TwNumber(m_Game.Client()->GameTick(g_Config.m_ClDummy)), TwBool(DummySwapped)}, &m_Context);
	m_pDismiss = nullptr;
	m_Game.m_Chat.SetDraftChannels(m_Drafts.Resolve(m_Platform));
	if(Dismiss.Resolve(m_Platform, false) && !DummySwapped && m_Game.Client()->State() == IClient::STATE_ONLINE &&
		!m_Game.m_GameConsole.IsActive() && !m_Game.m_Menus.IsActive() && !m_Practice.Active())
	{
		auto *pGraphics = dynamic_cast<IEngineGraphics *>(m_Game.Graphics());
		if(pGraphics && pGraphics->WindowActive())
			m_Game.m_Chat.SuspendInput();
	}
}

void CBridge::Reset()
{
	m_OutlineMasks.Reclaim(m_Game.Graphics(), true);
	if(!m_Running)
		return;
	CancelBindings();
	StopPractice();
	m_Preview.Reset();
	m_LastPractice = 0;
	DropRenderer();
	ClearBatches(false);
	m_HasMap = false;
	m_RefreshMap = false;
	m_LastFrame = 0;
	m_Drafts.Clear();
	m_Game.m_Chat.SetDraftChannels(0);
	m_aLastMessage = {};
	m_aProfile = {};
	ClearActions();
	m_VoteCaller = m_Mention = -1;
	m_Swap.Clear();
	m_Presses[0] = -1.;
	m_Changes = {};
	m_Partner = {};
	m_aFire = {};
	m_Hammer = m_HadFocus = false;
	m_PointerConnection = -1;
	m_Pointer.Clear();
	m_PointerBounds.Clear();
	m_Suppressed = 0;
	m_ChangingRange = false;
	m_aRanges = {};
	for(auto &Request : m_aRangeRequests)
		Request.Clear();
	m_ChangingVolume = false;
	m_aAttenuation.fill(0.f);
	for(auto &Volume : m_aVolumes)
		Volume.Clear();
	m_Platform.Emit("session.reset", {}, &m_Context);
}

void CBridge::Frame()
{
	if(!m_Running)
		return;
	// 只在两轮事件分发之间切换插件，回调栈内不能卸载自身或依赖。
	m_Uploads = 0;
	m_SceneCount = 0;
	m_Platform.Pump();
	BindingFrame();
	m_Game.m_Chat.SetDraftChannels(m_Drafts.Resolve(m_Platform));
	if(m_Journal.TakeError())
		m_Game.Console()->Print(IConsole::OUTPUT_LEVEL_STANDARD, "teeweave", "Chat archive write failed. Check path, permissions and daily limit.");
	if(m_Practice.Active() && (!m_Platform.Active(m_Practice.Owner()) || !m_Practice.Valid(m_Game)))
		StopPractice();
	Focus();
	PrepareFilters();
	if(m_RefreshMap)
		Ready();
	if(m_Platform.Listening("frame") || m_Platform.Listening("camera.update"))
	{
		const int64_t Now = time_get();
		const double Delta = m_LastFrame ? (Now - m_LastFrame) / static_cast<double>(time_freq()) : 0.0;
		m_LastFrame = Now;
		m_FrameTime = Delta * m_Game.GetAnimationPlaybackSpeed();
		if(m_Platform.Listening("frame"))
			m_Platform.Emit("frame", {TwNumber(m_FrameTime)}, &m_Context);
	}
}

bool CBridge::Draw(const char *pEvent, const char *pSlot, bool WorldSpace, std::initializer_list<TwValue> Args, SPageDraw *pPage)
{
	auto *pGraphics = m_Game.Graphics();
	if(!pGraphics->BeginExtensionDraw())
		return false;
	auto *pText = m_Game.TextRender();
	struct SDrawScope
	{
		CBridge &m_Bridge;
		IGraphics *m_pGraphics;
		ITextRender *m_pText;
		ColorRGBA m_Color, m_Outline;
		unsigned m_Flags;
		~SDrawScope()
		{
			m_Bridge.m_Drawing = false;
			m_Bridge.m_ScreenDraw = false;
			m_Bridge.m_View.m_pOwner = nullptr;
			m_pText->TextColor(m_Color);
			m_pText->TextOutlineColor(m_Outline);
			m_pText->SetRenderFlags(m_Flags);
			m_pGraphics->EndExtensionDraw();
		}
	} Scope{*this, pGraphics, pText, pText->GetTextColor(), pText->GetTextOutlineColor(), pText->GetRenderFlags()};

	if(m_Panel.m_pOwner)
	{
		const auto *pScreen = m_Game.Ui()->Screen();
		pGraphics->MapScreenToSize(pScreen->w, pScreen->h);
	}
	else if(WorldSpace)
		pGraphics->MapScreenToInterface(m_Game.m_Camera.m_Center.x, m_Game.m_Camera.m_Center.y, m_Game.m_Camera.m_Zoom);
	else
		pGraphics->MapScreenToSize(300.f * pGraphics->ScreenAspect(), 300.f);
	pText->SetRenderFlags(0);
	pText->TextOutlineColor(pText->DefaultTextOutlineColor());
	m_Drawing = true;
	m_ScreenDraw = !WorldSpace && !m_Panel.m_pOwner;
	if(pPage)
		return m_ModPage.Render(pPage->m_Frame, pPage->m_Action);
	if(m_Panel.m_pOwner)
	{
		m_Platform.EmitTo(m_Panel.m_pOwner, pEvent, Args, &m_Context);
		return true;
	}
	if(pSlot)
		return m_Platform.Replace(pSlot, pEvent, Args, &m_Context);
	return m_Platform.Emit(pEvent, Args, &m_Context);
}

bool CBridge::ManagerPage(const CScreenRect &Area, const SPageFrame &Frame, CModPage::SAction &Action)
{
	const char *pOwner = ManagerProvider();
	if(!pOwner || m_Drawing || Area.Width() <= 0.f || Area.Height() <= 0.f)
		return false;
	SPageDraw Page{Frame, Action};
	m_Panel = {pOwner, Area, CScreenRect(0, 0, Area.Width(), Area.Height())};
	const bool Handled = Draw("manager.replace", "manager", false, {}, &Page);
	m_Panel.m_pOwner = nullptr;
	return Handled;
}

void CBridge::Options(const char *pId, const CScreenRect &Area, vec2 Cursor, bool Clicked, bool Held)
{
	if(m_Drawing || !pId || !*pId || Area.Width() <= 0 || Area.Height() <= 0)
		return;
	m_Panel = {pId, Area, CScreenRect(0, 0, Area.Width(), Area.Height())};
	Draw("settings.draw", nullptr, false, {TwNumber(Area.Width()), TwNumber(Area.Height()),
		TwNumber(Cursor.x), TwNumber(Cursor.y), TwBool(Clicked), TwBool(Held)});
	m_Panel.m_pOwner = nullptr;
}

bool CBridge::Screen(const char *pEvent, const char *pSlot)
{
	if(pSlot ? !m_Platform.Selected(pSlot, pEvent) : !m_Platform.Listening(pEvent))
		return false;
	return Draw(pEvent, pSlot, false, {TwNumber(300.f * m_Game.Graphics()->ScreenAspect()), TwNumber(300)});
}

bool CBridge::ReplaceScoreboard()
{
	return Screen("scoreboard.replace", "scoreboard");
}

void CBridge::World(const char *pEvent)
{
	if(InWorld() && m_Platform.Listening(pEvent))
		Draw(pEvent, nullptr, true, {});
}

void CBridge::RenderComponent(CComponent *pComponent)
{
	if(pComponent == &m_Game.m_Background)
		BeginWorld();
	if(pComponent == &m_Game.m_Hud)
		m_ApplyCamera = false;

	struct SCameraScope
	{
		CCamera *m_pCamera;
		IGraphics *m_pGraphics;
		vec2 m_Center;
		float m_Zoom;
		float m_Aspect = 0.f;
		~SCameraScope()
		{
			if(m_pCamera)
			{
				m_pCamera->m_Center = m_Center;
				m_pCamera->m_Zoom = m_Zoom;
				m_pGraphics->SetWorldAspect(m_Aspect);
				m_pGraphics->SetViewBasis(vec4(1.f, 0.f, 0.f, 1.f));
			}
		}
	};
	auto &Camera = m_Game.m_Camera;
	SCameraScope Saved{m_ApplyCamera ? &Camera : nullptr, m_Game.Graphics(), m_ApplyCamera ? Camera.m_Center : vec2(0.f, 0.f), m_ApplyCamera ? Camera.m_Zoom : 1.f};
	if(m_ApplyCamera)
	{
		Camera.m_Center = m_WorldCenter;
		Camera.m_Zoom = m_WorldZoom;
		Saved.m_Aspect = m_Game.Graphics()->SetWorldAspect(m_WorldAspect);
		m_Game.Graphics()->SetViewBasis(m_WorldBasis);
	}

	if(pComponent == &m_Game.m_Players)
	{
		PrepareLooks();
		World("world.before_players");
	}

	if(pComponent == &m_Game.m_Hud || pComponent == &m_Game.m_NamePlates)
	{
		// 只在目标组件绘制时借用配置。持久化、菜单和其他组件始终读取玩家自己的值。
		struct SOverride
		{
			int *m_pTarget = nullptr;
			int m_Original = 0;
			~SOverride()
			{
				if(m_pTarget)
					*m_pTarget = m_Original;
			}
		};
		std::array<SOverride, std::tuple_size_v<decltype(m_aSettings)>> aOverrides;
		for(size_t i = 0; i < m_aSettings.size(); ++i)
		{
			auto &Setting = m_aSettings[i];
			if(Setting.m_Owner.empty() || !m_Platform.Active(Setting.m_Owner.c_str()))
				continue;
			if(*Setting.m_pTarget != Setting.m_PlayerValue)
				Setting.m_PlayerChanged = true;
			if(Setting.m_PlayerChanged)
				continue;
			aOverrides[i].m_pTarget = Setting.m_pTarget;
			aOverrides[i].m_Original = *Setting.m_pTarget;
			*Setting.m_pTarget = Setting.m_Value;
		}
		if(pComponent == &m_Game.m_Hud)
		{
			const bool Visible = ShowHud();
			if(!Visible || !Screen("hud.replace", "hud"))
				pComponent->OnRender();
			if(Visible)
				Screen("hud.draw");
		}
		else
		{
			pComponent->OnRender();
			World("world.after_names");
		}
		return;
	}

	pComponent->OnRender();
	if(pComponent == &m_Game.m_Players)
	{
		m_ApplyingLook = false;
		World("world.after_players");
	}
	else if(pComponent == &m_Game.m_MapLayersBackground)
		World("world.after_background");
	else if(pComponent == &m_Game.m_MapLayersForeground)
		World("world.after_foreground");
	else if(pComponent == &m_Game.m_Menus && !m_Game.m_Menus.ReviewingTeeWeave())
		Screen("overlay.draw");
}
}
