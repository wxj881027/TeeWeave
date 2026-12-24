#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <engine/shared/config.h>
#include <engine/textrender.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>
#include <game/client/ui_listbox.h>
#include <mods/catalog.h>
#include <teeweave/build.h>
#include <backend/loader.h>

#include <algorithm>

void CMenus::OpenTeeWeave(const char *pOptions, bool Original)
{
	// 通过控制台直接切换时，不能将上一页尚未松开的滑块提交给另一个 Mod。
	if(m_aTwOptions[0])
		Ui()->SetActiveItem(nullptr);
	str_copy(m_aTwOptions, pOptions && str_length(pOptions) < int(sizeof(m_aTwOptions)) ? pOptions : "");
	m_TwOriginal = Original;
	if(!pOptions)
		m_TwManagerSearch.Clear();
	m_aTwPressOwner[0] = 0;
	m_aTwFocus[0] = 0;
	m_TwManagerLastFrame = 0;
	m_TwOptionPage = 0;
	m_TwCustomOptions = false;
	m_TwOptionErrorUntil = 0;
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

void CMenus::RenderSettingsTeeWeave(CUIRect MainView)
{
	auto &Platform = GameClient()->m_pTeeWeave->Platform();
	const auto &Catalog = Platform.Catalog();
	const auto &vMods = Catalog.Mods();
	const bool Chinese = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
	const auto Text = [Chinese](const char *pEn, const char *pZh) { return Chinese ? pZh : pEn; };
	auto Label = [this](const CUIRect &Rect, const char *pText, float Size, int Align = TEXTALIGN_ML) {
		SLabelProperties Props;
		Props.m_MaxWidth = Rect.w;
		Props.m_EllipsisAtEnd = true;
		Props.m_MinimumFontSize = Size;
		Ui()->DoLabel(&Rect, pText, Size, Align, Props);
	};
	const auto IsBackend = [](const tw::SMod &Mod) {
		return std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), "backend") != Mod.m_vReplaces.end();
	};
	const auto RunningNow = [&](const tw::SMod &Mod) {
		return Platform.Active(Mod.m_Id.c_str()) || tw::ActiveBackend(Mod.m_Id, Mod.m_Digest);
	};
	const auto Status = [&](const tw::SMod &Mod) {
		if(IsBackend(Mod) && RunningNow(Mod))
			return Mod.m_Enabled && Mod.m_Trusted && Catalog.Selected("backend") == Mod.m_Id ?
				Text("Running", "运行中") : Text("Until restart", "重启停用");
		if(!Mod.m_Enabled)
			return Text("Disabled", "已关闭");
		if(Mod.m_Native && !Mod.m_Trusted)
			return Text("Untrusted", "未信任");
		if(!Mod.m_Error.empty())
			return Text("Unavailable", "不可用");
		if(IsBackend(Mod))
			return Text("On restart", "重启生效");
		return Platform.Active(Mod.m_Id.c_str()) ? Text("Running", "运行中") : Text("Stopped", "已停止");
	};

	static CListBox s_List;
	static CButtonContainer s_Folder, s_Reload, s_Export, s_Toggle;
	static int64_t s_FeedbackUntil = 0;
	static bool s_Exported = false;
	char aText[512];
	const auto HasOptions = [&](const char *pId) {
		return *pId && (!Platform.Options(pId).empty() || Platform.Listening("settings.draw", pId));
	};
	if(HasOptions(m_aTwOptions))
	{
		// 页面标题、来源与返回按钮由宿主绘制。脚本只接收内容区内的指针状态。
		static CButtonContainer s_Back;
		CUIRect Row, Back;
		MainView.HSplitTop(27.0f, &Row, &MainView);
		Row.VSplitRight(118.f, &Row, &Back);
		const bool Automatic = !Platform.Options(m_aTwOptions).empty();
		const bool Custom = Platform.Listening("settings.draw", m_aTwOptions);
		if(Automatic && Custom)
		{
			static CButtonContainer s_Switch;
			CUIRect Switch;
			Row.VSplitRight(6.f, &Row, nullptr);
			Row.VSplitRight(112.f, &Row, &Switch);
			if(DoButton_Menu(&s_Switch, m_TwCustomOptions ? Text("Parameters", "参数") : Text("Custom", "自定义"), 0, &Switch))
				m_TwCustomOptions = !m_TwCustomOptions;
		}
		const auto *pOwner = Catalog.Find(m_aTwOptions);
		// 标题允许截断，来源 ID 不能被任意长度的 Mod 名称挤出画面。
		const char *pTitle = pOwner ? pOwner->m_Name.c_str() : Text("Mod options", "Mod 选项");
		const float TitleWidth = std::max(0.f, std::min(TextRender()->TextWidth(17.f, pTitle),
			Row.w - TextRender()->TextWidth(17.f, m_aTwOptions) - 30.f));
		if(TitleWidth > 24.f)
		{
			CUIRect Title;
			Row.VSplitLeft(TitleWidth + 2.f, &Title, &Row);
			Row.VSplitLeft(24.f, nullptr, &Row);
			Label(Title, pTitle, 17.f);
		}
		Label(Row, m_aTwOptions, 17.f);
		if(DoButton_Menu(&s_Back, Text("Back", "返回"), 0, &Back))
		{
			m_aTwOptions[0] = '\0';
			return;
		}
		MainView.HSplitTop(10.f, nullptr, &MainView);
		MainView.Draw(ColorRGBA(0, 0, 0, 0.25f), IGraphics::CORNER_ALL, 6.f);
		MainView.Margin(8.f, &MainView);
		if(Automatic && !(Custom && m_TwCustomOptions))
		{
			RenderTeeWeaveOptions(MainView);
			return;
		}
		const bool Inside = m_Popup == POPUP_NONE && !GameClient()->m_GameConsole.IsActive() &&
			!Ui()->ActiveItem() && Ui()->MouseHovered(&MainView);
		const auto Cursor = Inside ? vec2(Ui()->MouseX() - MainView.x, Ui()->MouseY() - MainView.y) : vec2(-1, -1);
		GameClient()->m_pTeeWeave->Options(m_aTwOptions, CScreenRect(MainView.x, MainView.y, MainView.w, MainView.h),
			Cursor, Inside && Ui()->MouseButtonClicked(0), Inside && Ui()->MouseButton(0));
		return;
	}
	m_aTwOptions[0] = '\0';
	CUIRect Header, Title, Folder, Reload, Export, Details;
	MainView.HSplitTop(27.0f, &Header, &MainView);
	MainView.HSplitTop(10.0f, nullptr, &MainView);
	Header.VSplitRight(109.0f, &Header, &Export);
	Header.VSplitRight(6.0f, &Header, nullptr);
	Header.VSplitRight(109.0f, &Header, &Reload);
	Header.VSplitRight(6.0f, &Header, nullptr);
	Header.VSplitRight(109.0f, &Title, &Folder);
	const int Count = static_cast<int>(std::count_if(vMods.begin(), vMods.end(),
		RunningNow));
	str_format(aText, sizeof(aText), Text("TeeWeave " TW_VERSION "    %d / %d running", "TeeWeave " TW_VERSION "    %d / %d 运行中"), Count, static_cast<int>(vMods.size()));
	const auto *pProvider = GameClient()->m_pTeeWeave->ManagerProvider();
	const bool Page = pProvider && !m_TwOriginal;
	if(pProvider)
	{
		// 搜索、退出替换页和目录操作始终在宿主区域，页面没有键盘、路径或授权弹窗的所有权。
		static CButtonContainer s_SwitchPage;
		CUIRect Switch;
		Title.VSplitRight(100.f, &Title, &Switch);
		Title.VSplitRight(8.f, &Title, nullptr);
		if(DoButton_Menu(&s_SwitchPage, Page ? Text("Original", "原版管理") : Text("Mod page", "插件中心"), 0, &Switch))
		{
			m_TwOriginal = Page;
			m_TwManagerSearch.Clear();
			m_TwManagerSearch.Deactivate();
			if(!Page)
				str_copy(m_aTwFocus, m_aTwSelected);
			return;
		}
	}
	if(Page)
		Ui()->DoEditBox_Search(&m_TwManagerSearch, &Title, 14.f, !GameClient()->m_GameConsole.IsActive());
	else
		Label(Title, aText, 17.0f);
	if(DoButton_Menu(&s_Folder, Text("Mods folder", "打开目录"), 0, &Folder))
	{
		const auto Root = tw::CCatalog::DefaultRoot();
		if(!Root.empty())
		{
			const auto Path = (Root / "mods").u8string();
			Client()->ViewFile(reinterpret_cast<const char *>(Path.c_str()));
		}
	}
	if(DoButton_Menu(&s_Reload, Text("Scan mods", "刷新目录"), 0, &Reload))
	{
		Platform.Command("scan");
		s_FeedbackUntil = 0;
	}
	if(DoButton_Menu(&s_Export, Text("Export API", "导出 API"), 0, &Export))
	{
		s_Exported = Platform.ExportApi();
		s_FeedbackUntil = time_get() + time_freq() * 4;
	}

	const char *pHint = Text("Add a .luau file and scan mods. Use F1 tw_reload to restart all mods. Trust DLLs via twctl only.", "放入 .luau 后刷新目录。F1 输入 tw_reload 可重启全部 Mod。原生 DLL 拥有进程权限，需用 twctl 信任。");
	if(time_get() < s_FeedbackUntil)
		pHint = s_Exported ? Text("Saved TeeWeave/api.md and TeeWeave/weave.d.luau", "已导出 TeeWeave/api.md 和 TeeWeave/weave.d.luau") : Text("Export failed. Check folder permissions.", "导出失败，请检查目录写入权限。");
	if(Page)
	{
		if(RenderTeeWeaveManager(MainView, time_get() < s_FeedbackUntil ? pHint : ""))
			return;
		// 失败页可能已提交绘制。立即覆盖内容区，并从下一帧保留宿主入口。
		m_TwOriginal = true;
		MainView.Draw(ColorRGBA(0.07f, 0.1f, 0.14f, 1.f), IGraphics::CORNER_ALL, 0.f);
	}
	CUIRect Hint;
	MainView.HSplitBottom(24.0f, &MainView, &Hint);
	Label(Hint, pHint, 13.0f);
	if(vMods.empty())
	{
		MainView.Draw(ColorRGBA(0, 0, 0, 0.20f), IGraphics::CORNER_ALL, 6.0f);
		Label(MainView, Catalog.Error().empty() ? Text("No mods installed", "尚未安装 Mod") : Catalog.Error().c_str(), 18.0f, TEXTALIGN_MC);
		return;
	}

	MainView.HSplitBottom(151.0f, &MainView, &Details);
	MainView.HSplitBottom(8.0f, &MainView, nullptr);
	// 以稳定 ID 保留选择。目录刷新后列表下标和对象地址都可能变化。
	const auto Found = std::find_if(vMods.begin(), vMods.end(), [this](const auto &Mod) { return Mod.m_Id == m_aTwSelected; });
	int Selected = Found == vMods.end() ? 0 : static_cast<int>(Found - vMods.begin());
	s_List.DoStart(40.0f, static_cast<int>(vMods.size()), 1, 3, Selected, &MainView);
	for(const auto &Mod : vMods)
	{
		const auto Item = s_List.DoNextItem(&Mod, &Mod == &vMods[Selected]);
		if(!Item.m_Visible)
			continue;
		CUIRect Row, Dot, Name, Id, Kind, State;
		Item.m_Rect.VMargin(12.0f, &Row);
		Row.VSplitLeft(8.0f, &Dot, &Row);
		Dot.HMargin((Dot.h - Dot.w) * 0.5f, &Dot);
		const bool Running = RunningNow(Mod);
		Dot.Draw(Running ? ColorRGBA(0.40f, 0.95f, 0.72f, 1.0f) : Mod.m_Enabled ? ColorRGBA(1.0f, 0.76f, 0.35f, 1.0f) : ColorRGBA(1, 1, 1, 0.35f), IGraphics::CORNER_ALL, 4.0f);
		Row.VSplitLeft(10.0f, nullptr, &Row);
		Row.VSplitRight(100.0f, &Row, &State);
		Row.VSplitRight(90.0f, &Row, &Kind);
		Row.VSplitLeft(Row.w * 0.53f, &Name, &Id);
		Label(Name, Mod.m_Name.empty() ? Text("Invalid package", "无效 Mod") : Mod.m_Name.c_str(), 16.0f);
		TextRender()->TextColor(0.80f, 0.85f, 0.90f, 1.0f);
		Label(Id, Mod.m_Id.c_str(), 13.0f);
		Label(Kind, Mod.m_Native ? "DLL" : Mod.m_Runtime == "luau" ? "Luau" : Mod.m_Runtime.c_str(), 13.0f, TEXTALIGN_MC);
		TextRender()->TextColor(TextRender()->DefaultTextColor());
		Label(State, Status(Mod), 14.0f, TEXTALIGN_MR);
	}
	Selected = std::clamp(s_List.DoEnd(), 0, static_cast<int>(vMods.size() - 1));
	const auto &Mod = vMods[Selected];
	str_copy(m_aTwSelected, Mod.m_Id.c_str());
	Details.Draw(ColorRGBA(0, 0, 0, 0.23f), IGraphics::CORNER_ALL, 6.0f);
	Details.Margin(10.0f, &Details);
	CUIRect Row, Name, Toggle;
	Details.HSplitTop(25.0f, &Row, &Details);
	Row.VSplitRight(118.0f, &Name, &Toggle);
	if(HasOptions(Mod.m_Id.c_str()))
	{
		static CButtonContainer s_Options;
		CUIRect Options;
		Name.VSplitRight(6.f, &Name, nullptr);
		Name.VSplitRight(118.f, &Name, &Options);
		if(DoButton_Menu(&s_Options, Text("Options", "选项"), 0, &Options))
			OpenTeeWeave(Mod.m_Id.c_str());
	}
	str_format(aText, sizeof(aText), "%s  %s", Mod.m_Id.c_str(), Mod.m_Version.c_str());
	Label(Name, aText, 16.0f);
	if(Catalog.Find(Mod.m_Id) == &Mod &&
		DoButton_Menu(&s_Toggle, Mod.m_Enabled ? Text("Disable", "禁用") : Text("Enable", "启用"), 0, &Toggle))
		Platform.Command(Mod.m_Enabled ? "disable" : "enable", Mod.m_Id);
	Details.HSplitTop(4.0f, nullptr, &Details);
	Details.HSplitTop(22.0f, &Row, &Details);
	const auto Error = Platform.Error(Mod.m_Id);
	if(!Mod.m_Enabled)
		Label(Row, Text("Disabled. Enabling does not grant permissions.", "已关闭。启用时不会自动授予额外权限。"), 13.0f);
	else if(Mod.m_Native && !Mod.m_Trusted && !Mod.m_Id.empty())
	{
		str_format(aText, sizeof(aText), Text("Verify source and hash with twctl info %s before trusting.", "请先用 twctl info %s 检查来源和摘要，再决定是否信任。"), Mod.m_Id.c_str());
		Label(Row, aText, 13.0f);
	}
	else if(!Mod.m_Error.empty() || !Error.empty())
	{
		const char *pError = !Mod.m_Error.empty() ? Mod.m_Error.c_str() : Error.data();
		Label(Row, str_utf8_check(pError) ? pError : Text("Invalid diagnostic. See F1.", "诊断内容编码有误。按 F1 查看。"), 13.f);
	}
	else if(IsBackend(Mod))
		Label(Row, Text("Backend changes take effect on restart.", "图形后端选择在下次启动时生效。"), 13.0f);
	else
		Label(Row, Platform.Active(Mod.m_Id.c_str()) ? Text("Running. See F1 for messages.", "运行中。按 F1 查看日志。") : Text("Stopped after an error. See F1.", "遇到错误，已停止。按 F1 查看详情。"), 13.0f);
	auto List = [&](const char *pTitle, const auto &vEntries) {
		Details.HSplitTop(21.0f, &Row, &Details);
		str_copy(aText, pTitle);
		if(vEntries.empty())
			str_append(aText, Text("None", "无"));
		for(size_t i = 0; i < vEntries.size(); ++i)
		{
			if(i)
				str_append(aText, ", ");
			str_append(aText, vEntries[i].c_str());
		}
		Label(Row, aText, 13.0f);
	};
	List(Text("Requires   ", "依赖    "), Mod.m_vRequires);
	if(Mod.m_Native || Mod.m_vPermissions.empty() || Catalog.Find(Mod.m_Id) != &Mod)
		List(Text("Requested permissions   ", "申请权限    "), Mod.m_vPermissions);
	else
	{
		Details.HSplitTop(25.0f, &Row, &Details);
		RenderTeeWeavePermission(Row, Selected);
	}

	static constexpr const char *s_apNames[] = {"hud", "scoreboard", "map", "backend", "manager"};
	static CButtonContainer s_aSlots[std::size(s_apNames)];
	const float Width = Details.w / std::size(s_apNames);
	for(size_t i = 0; i < std::size(s_apNames); ++i)
	{
		const auto *pSlot = s_apNames[i];
		CUIRect Slot;
		Details.VSplitLeft(Width, &Slot, &Details);
		if(std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), pSlot) == Mod.m_vReplaces.end())
			continue;
		Slot.Margin(3.0f, &Slot);
		const bool Chosen = Catalog.Selected(pSlot) == Mod.m_Id;
		str_format(aText, sizeof(aText), Chosen ? Text("Reset %s", "恢复 %s") : Text("Use for %s", "接管 %s"), pSlot);
		if((Chosen || Platform.Active(Mod.m_Id.c_str()) || (IsBackend(Mod) && Mod.m_Error.empty())) &&
			DoButton_Menu(&s_aSlots[i], aText, Chosen, &Slot))
			Platform.Select(pSlot, Chosen ? "" : Mod.m_Id);
	}
}
