#include "browser.h"
#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <core/metrics.h>
#include <engine/font_icons.h>
#include <engine/shared/config.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>
#include <teeweave/build.h>

#include <algorithm>

tw::SBrowser &CMenus::TwBrowser()
{
	if(!m_pTwBrowser)
		m_pTwBrowser = std::make_shared<tw::SBrowser>(*this);
	m_pTwBrowser->m_Zh = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
	return *m_pTwBrowser;
}

void CMenus::OpenTeeWeave(const char *pOptions, bool Original)
{
	if(m_Popup != POPUP_NONE)
		return;
	auto &Browser = TwBrowser();
	Browser.m_Tools = false;
	m_aTwOptions[0] = 0;
	m_aTwPressOwner[0] = 0;
	m_aTwFocus[0] = 0;
	m_TwManagerLastFrame = 0;
	m_TwOriginal = Original;
	Ui()->SetActiveItem(nullptr);
	if(pOptions && str_length(pOptions) < int(sizeof(m_aTwOptions)))
	{
		const auto &Platform = GameClient()->m_pTeeWeave->Platform();
		Browser.Focus(pOptions, true);
		if(Platform.Listening("settings.draw", pOptions) && Platform.Options(pOptions).empty())
			str_copy(m_aTwOptions, pOptions);
		else
			m_TwOriginal = true;
	}
	g_Config.m_UiSettingsPage = SETTINGS_TEEWEAVE;
	if(Client()->State() == IClient::STATE_OFFLINE)
	{
		m_ShowStart = false;
		SetMenuPage(PAGE_SETTINGS);
	}
	else
		m_GamePage = PAGE_SETTINGS;
	SetActive(true);
}

void CMenus::RequestTeeWeaveEnable(const char *pId)
{
	auto &Platform = GameClient()->m_pTeeWeave->Platform();
	const auto *pMod = Platform.Catalog().Find(pId);
	if(!pMod || !tw::SGrantSelection{}.NeedsReview(*pMod))
	{
		Platform.Command("enable", pId);
		return;
	}
	if(m_Popup != POPUP_NONE)
	{
		Console()->Print(IConsole::OUTPUT_LEVEL_STANDARD, "teeweave", "Finish the current dialog before enabling a mod.");
		return;
	}
	OpenTeeWeave(nullptr, true);
	TwBrowser().Focus(pId, true);
	TwBrowser().Review(*pMod, true);
}

void CMenus::CloseTeeWeaveEditor()
{
	if(m_pTwBrowser && m_pTwBrowser->m_Editing)
	{
		m_TwManagerSearch.Deactivate();
		if(GameClient()->m_pTeeWeave)
			GameClient()->m_pTeeWeave->ClearBindingEditor();
		m_pTwBrowser->m_Editing = false;
	}
	if(m_Popup == POPUP_TEEWEAVE && m_pTwBrowser)
		m_pTwBrowser->Close();
}

void CMenus::RenderSettingsTeeWeave(CUIRect MainView)
{
	TwBrowser().Show(MainView);
}

namespace tw
{
void SBrowser::Show(CUIRect MainView)
{
	m_Editing = true;
	auto &Menus = m_Menus;
	auto &Search = Menus.m_TwManagerSearch;
	auto &Host = Platform();
	CUIRect Header, Row, ButtonRect;
	MainView.HSplitTop(32.f, &Header, &MainView);
	MainView.HSplitTop(9.f, nullptr, &MainView);
	if(Menus.m_aTwOptions[0] && Host.Listening("settings.draw", Menus.m_aTwOptions))
	{
		// 自绘内容只有自己的绘制区，不包含授权、搜索、来源与返回按钮。
		Header.VSplitRight(108.f, &Header, &ButtonRect);
		Label(Header, Menus.m_aTwOptions, 17.f, WHITE);
		if(Button(&m_Back, ButtonRect, T("返回", "Back"), ACCENT))
		{
			Menus.m_aTwOptions[0] = 0;
			return;
		}
		MainView.Draw(PANEL, IGraphics::CORNER_ALL, 8.f);
		MainView.Margin(8.f, &MainView);
		const bool Inside = Menus.m_Popup == CMenus::POPUP_NONE && !Menus.GameClient()->m_GameConsole.IsActive() &&
			!Ui()->ActiveItem() && Ui()->MouseHovered(&MainView);
		const auto Cursor = Inside ? vec2(Ui()->MouseX() - MainView.x, Ui()->MouseY() - MainView.y) : vec2(-1, -1);
		Bridge().Options(Menus.m_aTwOptions, CScreenRect(MainView.x, MainView.y, MainView.w, MainView.h),
			Cursor, Inside && Ui()->MouseButtonClicked(0), Inside && Ui()->MouseButton(0));
		return;
	}
	Menus.m_aTwOptions[0] = 0;
	const bool Provider = Bridge().ManagerProvider() != nullptr;
	const bool Page = Provider && !Menus.m_TwOriginal;
	const bool Tight = Header.w < (Provider ? 675.f : 585.f);
	const auto Take = [&](float Width) {
		Header.VSplitRight(Width, &Header, &ButtonRect);
		Header.VSplitRight(6.f, &Header, nullptr);
	};
	Take(Tight ? 63.f : 84.f);
	if(Button(&m_Tool, ButtonRect, m_Tools ? T("返回", "Back") : T("工具", "Tools"), m_Tools ? ACCENT : WHITE, m_Tools, FontIcon::GEAR))
	{
		m_Tools = !m_Tools;
		Bridge().ClearBindingEditor();
		Search.Deactivate();
		Menus.m_TwPageMessageUntil = 0;
	}
	Take(Tight ? 60.f : 86.f);
	if(Button(&m_Again, ButtonRect, T("刷新", "Scan"), WHITE, false, FontIcon::ARROWS_ROTATE))
	{
		Host.Command("scan");
		Message(T("正在重新读取插件目录", "Scanning the mods folder"));
	}
	Take(Tight ? 81.f : 112.f);
	if(Button(&m_Open, ButtonRect, T("打开目录", "Folder"), WHITE, false, FontIcon::FOLDER_OPEN))
	{
		const auto Root = CCatalog::DefaultRoot();
		if(!Root.empty())
		{
			const auto Path = (Root / "mods").u8string();
			Menus.Client()->ViewFile(reinterpret_cast<const char *>(Path.c_str()));
		}
	}
	if(Provider && !m_Tools)
	{
		Take(Tight ? 77.f : 101.f);
		if(Button(&m_Switch, ButtonRect, Page ? T("内置管理", "Built-in") : T("插件页面", "Custom page"), ACCENT))
		{
			Menus.m_TwOriginal = Page;
			Search.Deactivate();
			Bridge().ClearBindingEditor();
			if(!Page)
				str_copy(Menus.m_aTwFocus, Menus.m_aTwSelected);
			return;
		}
	}
	if(m_Tools)
		Label(Header, "TeeWeave  " TW_VERSION, 18.f);
	else
	{
		Header.Draw(PANEL, IGraphics::CORNER_ALL, 6.f);
		Header.Margin(4.f, &Header);
		Header.VSplitLeft(25.f, &Row, &Header);
		Icon(Row, FontIcon::MAGNIFYING_GLASS, 13.f, MUTED);
		if(!Menus.GameClient()->m_GameConsole.IsActive() && !Ui()->IsPopupOpen() && Menus.Input()->ModifierIsPressed() && Menus.Input()->KeyPress(KEY_F))
		{
			Bridge().ClearBindingEditor();
			Ui()->SetActiveItem(&Search);
			Search.SelectAll();
		}
		Search.SetEmptyText(Header.w > 258.f ? T("搜索名称、功能、命令或按键   Ctrl+F", "Search mods, actions or commands   Ctrl+F") : T("搜索插件   Ctrl+F", "Search   Ctrl+F"));
		Ui()->DoClearableEditBox(&Search, &Header, 14.f);
	}
	Refresh();
	if(Page && !m_Tools)
	{
		if(Menus.RenderTeeWeaveManager(MainView, ""))
			return;
		// 失败页可能已提交绘制，先用不透明底色覆盖。
		Menus.m_TwOriginal = true;
		MainView.Draw(ColorRGBA(0.06f, 0.10f, 0.14f, 1.f), IGraphics::CORNER_ALL, 0.f);
	}
	if(m_Tools)
		Tools(MainView);
	else
		Library(MainView);
}

void SBrowser::Tools(CUIRect Area)
{
	Area.Draw(PANEL, IGraphics::CORNER_ALL, 9.f);
	Area.Margin(16.f, &Area);
	auto &Host = Platform();
	CUIRect Row, Start, Export, Text;
	Area.HSplitTop(30.f, &Row, &Area);
	Row.VSplitRight(112.f, &Row, &Export);
	Row.VSplitRight(6.f, &Row, nullptr);
	Row.VSplitRight(120.f, &Row, &Start);
	Label(Row, T("插件性能", "Mod performance"), 19.f);
	if(Button(&m_Export, Export, T("导出 API", "Export API")))
		Message(Host.ExportApi() ? T("已导出 TeeWeave/api.md 和 weave.d.luau", "Saved TeeWeave/api.md and weave.d.luau") : T("导出失败，请检查目录权限", "Cannot export. Check folder permissions."));
	if(Button(&m_ProfileId, Start, m_Profile ? T("停止并清空", "Stop and reset") : T("开始采样", "Start"), ACCENT, !m_Profile))
	{
		m_Profile = !m_Profile;
		Host.Profile(m_Profile);
	}
	Area.HSplitTop(32.f, &Row, &Area);
	if(time_get() < m_Menus.m_TwPageMessageUntil)
		Label(Row, m_Menus.m_aTwPageMessage, 13.f, ACCENT);
	else
		Label(Row, T("采样只统计插件回调的主线程耗时。同步服务耗时计入调用者，内存仅统计 Luau。", "Main-thread callback time. Nested work is charged to callers. Heap figures cover Luau only."), 13.f, MUTED);
	Area.HSplitTop(27.f, &Row, &Area);
	Row.VSplitLeft(151.f, &Text, &Row);
	Label(Text, T("附加绘制预算", "Extra draw budget"), 14.f);
	const unsigned aLimits[] = {0, 250, 500, 1000};
	const char *apLimits[] = {T("关闭", "Off"), "250 µs", "500 µs", "1 ms"};
	const float Width = std::min(84.f, Row.w / 4.f - 5.f);
	for(size_t i = 0; i < 4; ++i)
	{
		CUIRect Limit;
		Row.VSplitLeft(Width, &Limit, &Row);
		Row.VSplitLeft(5.f, nullptr, &Row);
		if(Button(&m_aBudgets[i], Limit, apLimits[i], m_Budget == aLimits[i] ? ACCENT : WHITE, m_Budget == aLimits[i]))
		{
			m_Budget = aLimits[i];
			Host.DrawBudget(m_Budget);
		}
	}
	Area.HSplitTop(6.f, nullptr, &Area);
	const char *pInfo = T("达到预算后跳过本帧后续的世界叠加和 HUD 绘制。不会打断正在运行的回调，不影响输入或替换组件。此设置仅本次启动有效。", "Skip remaining world overlays and HUD draws this frame once the budget is spent. Running callbacks, input and replacements are unaffected. Session only.");
	Area.HSplitTop(Measure(Area.w, pInfo) + 12.f, &Text, &Area);
	Paragraph(Text, pInfo, MUTED);
	const auto MetricsRow = [&](CUIRect Line, const char *pTitle, const SModMetrics *pData, ColorRGBA Tint) {
		char aText[64];
		for(int i = 4; i >= 0; --i)
		{
			CUIRect Value;
			Line.VSplitRight(Area.w * 0.131f, &Line, &Value);
			const char *apHead[] = {T("均值 µs", "Avg µs"), T("峰值 µs", "Max µs"), T("调用", "Calls"), T("跳过", "Skipped"), T("堆 KiB", "KiB")};
			if(pData)
			{
				switch(i)
				{
				case 0: str_format(aText, sizeof(aText), "%.2f", pData->AverageUs()); break;
				case 1: str_format(aText, sizeof(aText), "%.2f", double(pData->m_PeakNs) / 1000.0); break;
				case 2: str_format(aText, sizeof(aText), "%llu", (unsigned long long)pData->m_Calls); break;
				case 3: str_format(aText, sizeof(aText), "%llu", (unsigned long long)pData->m_Skipped); break;
				case 4: str_format(aText, sizeof(aText), "%.1f", double(pData->m_Heap) / 1024.0); break;
				}
			}
			Label(Value, pData ? aText : apHead[i], 12.5f, Tint, TEXTALIGN_MR);
		}
		Label(Line, pTitle, 13.f, Tint);
	};
	Begin(m_Inspector, Area, 52.f);
	Area.HSplitTop(28.f, &Row, &Area);
	if(m_Inspector.AddRect(Row))
		MetricsRow(Row, T("每帧回调耗时", "Per frame"), nullptr, MUTED);
	const auto Total = Host.Metrics("");
	Area.HSplitTop(28.f, &Row, &Area);
	if(m_Inspector.AddRect(Row))
		MetricsRow(Row, T("合计", "All mods"), &Total, ACCENT);
	for(const auto &Mod : Host.Catalog().Mods())
	{
		if(!Host.Active(Mod.m_Id.c_str()))
			continue;
		Area.HSplitTop(27.f, &Row, &Area);
		if(!m_Inspector.AddRect(Row))
			continue;
		const auto Data = Host.Metrics(Mod.m_Id);
		MetricsRow(Row, Mod.m_Name.c_str(), &Data, Data.m_Skipped ? ALERT : WHITE);
	}
	m_Inspector.End();
}
}
