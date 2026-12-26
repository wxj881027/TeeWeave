#include "browser.h"
#include "bridge.h"

#include <base/str.h>
#include <base/time.h>
#include <engine/font_icons.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>

#include <algorithm>

namespace tw
{
void SBrowser::Details(CUIRect Area, const SMod &Mod)
{
	auto &Host = Platform();
	const auto &Catalog = Host.Catalog();
	const auto StateNow = State(Mod);
	const bool Valid = Mod.m_Valid && Catalog.Find(Mod.m_Id) == &Mod;
	const bool NeedsAccess = Mod.MissingRequired() || (Mod.m_Native && !Mod.m_Trusted);
	const bool HasActions = !Mod.m_vActions.empty();
	const bool Running = Valid && Host.Active(Mod.m_Id.c_str());
	const bool Setup = StateNow == EState::PENDING;
	const auto *pName = Mod.m_Name.empty() ? T("无效插件", "Invalid mod") : Mod.m_Name.c_str();
	const bool Tight = Area.w < 400.f;
	Area.Margin(Tight ? 11.f : 15.f, &Area);
	CUIRect Row, IconRect, Heading, Caption, Action, Info;
	Area.HSplitTop(44.f, &Row, &Area);
	if(!Tight)
	{
		Row.VSplitLeft(42.f, &IconRect, &Row);
		IconRect.h = IconRect.w;
		Logo(IconRect, Mod);
		Row.VSplitLeft(12.f, nullptr, &Row);
	}
	Row.VSplitRight(Tight ? 82.f : 96.f, &Row, &Action);
	Row.VSplitRight(8.f, &Row, nullptr);
	Row.HSplitTop(24.f, &Heading, &Caption);
	Label(Heading, pName, Tight ? 17.f : 20.f);
	char aText[512];
	str_format(aText, sizeof(aText), "%s    %s    %s", Mod.m_Id.c_str(), Mod.m_Version.c_str(), Mod.m_Native ? "DLL" : Mod.m_Runtime == "luau" ? "Luau" : Mod.m_Runtime.c_str());
	Label(Caption, aText, 12.5f, MUTED);
	Action.HMargin(6.f, &Action);
	if(Valid)
	{
		if(Button(&m_Toggle, Action, Mod.m_Enabled ? T("禁用", "Disable") : T("启用", "Enable"), Mod.m_Enabled ? WHITE : ACCENT, !Mod.m_Enabled))
		{
			if(Mod.m_Enabled)
			{
				Bridge().ClearBindingEditor();
				m_Filter = 0;
				Host.Command("disable", Mod.m_Id);
			}
			else
				Enable(Mod);
			return;
		}
	}
	else
		Label(Action, T("无法启用", "Invalid"), 13.f, DANGER, TEXTALIGN_MR);
	Area.HSplitTop(9.f, nullptr, &Area);
	Area.HSplitTop(24.f, &Row, &Area);
	Row.VSplitLeft(Tight ? 81.f : 106.f, &Caption, &Row);
	Label(Caption, Status(Mod), 13.5f, StateNow == EState::ACTIVE ? ACCENT : StateNow == EState::OFF ? MUTED : ALERT);
	if(time_get() < m_Menus.m_TwPageMessageUntil)
		Label(Row, m_Menus.m_aTwPageMessage, 12.5f, ACCENT, TEXTALIGN_MR);
	else
	{
		str_format(aText, sizeof(aText), "%s%s%s", Mod.m_Author.c_str(), Mod.m_Author.empty() || Mod.m_Category.empty() ? "" : "   /   ", Mod.m_Category.c_str());
		Label(Row, aText, 12.5f, MUTED, TEXTALIGN_MR);
	}
	Area.HSplitTop(7.f, nullptr, &Area);
	Area.HSplitTop(28.f, &Row, &Area);
	const char *apTabs[] = {T("使用与设置", "Setup"), T("权限与数据", "Access"), T("依赖与替换", "Providers")};
	const float Width = (Row.w - 8.f) / 3.f;
	for(int i = 0; i < 3; ++i)
	{
		CUIRect Tab;
		Row.VSplitLeft(Width, &Tab, &Row);
		Row.VSplitLeft(4.f, nullptr, &Row);
		if(Button(&m_aTabs[i], Tab, apTabs[i], m_Tab == i ? ACCENT : MUTED, false) && m_Tab != i)
		{
			Bridge().ClearBindingEditor();
			m_Tab = i;
			m_Detail.Reset();
			m_Menus.m_TwPageMessageUntil = 0;
		}
		if(m_Tab == i)
			CUIRect{Tab.x + 10.f, Tab.y + Tab.h - 2.f, Tab.w - 20.f, 2.f}.Draw(ACCENT, IGraphics::CORNER_ALL, 1.f);
	}
	Area.HSplitTop(11.f, nullptr, &Area);
	Begin(m_Detail, Area, 42.f);
	const auto Note = [&](const char *pText, ColorRGBA Color, float Size = 13.f) {
		if(!*pText)
			return;
		Area.HSplitTop(Measure(Area.w - 3.f, pText, Size) + 10.f, &Info, &Area);
		Info.w -= 3.f;
		if(m_Detail.AddRect(Info))
			Paragraph(Info, pText, Color, Size);
	};
	const auto Bar = [&](CButtonContainer &Id, const char *pTitle, const char *pAction, ColorRGBA Color) {
		Area.HSplitTop(35.f, &Row, &Area);
		if(!m_Detail.AddRect(Row))
			return false;
		Row.HSplitBottom(7.f, &Row, nullptr);
		Row.VSplitRight(std::min(133.f, Row.w * 0.45f), &Row, &Action);
		Label(Row, pTitle, 13.f, WHITE);
		return Button(&Id, Action, pAction, Color);
	};
	if(m_Tab == 0)
	{
		if(!Mod.m_Description.empty())
			Note(Mod.m_Description.c_str(), WHITE, 14.f);
		else if(Valid)
			Note(T("作者没有填写插件简介。", "The author has not added a description."), MUTED);
		if(Valid && Mod.m_Enabled && NeedsAccess)
		{
			if(Bar(m_Fix, T("尚未启动", "Not running"), Mod.m_Native ? T("核对来源", "Review DLL") : T("确认权限", "Review"), ALERT))
				Review(Mod, true);
		}
		else if(StateNow == EState::INVALID || (Mod.m_Enabled && (!Mod.m_Error.empty() || !Host.Error(Mod.m_Id).empty())))
		{
			const auto Error = Mod.m_Error.empty() ? Host.Error(Mod.m_Id) : std::string_view(Mod.m_Error);
			if(Error.starts_with("missing or unavailable dependency: "))
			{
				if(Bar(m_Fix, T("缺少可用的依赖", "Dependency unavailable"), T("查看依赖", "View providers"), ALERT))
				{
					m_Tab = 2;
					m_Detail.End();
					m_Detail.Reset();
					return;
				}
			}
			else if(Error == "duplicate mod id")
				Note(T("发现重复的插件 ID。请只保留一个版本，然后刷新。", "Duplicate ID. Keep just one version and scan again."), DANGER);
			else
				Note(Error.empty() || !str_utf8_check(Error.data()) ? T("加载失败，请在 F1 查看日志。", "Load failed. Check F1.") : Error.data(), DANGER);
		}
		if(!Mod.m_Usage.empty())
		{
			Area.HSplitTop(22.f, &Info, &Area);
			if(m_Detail.AddRect(Info))
				Label(Info, T("使用方法", "How to use"), 13.f, ACCENT);
			Note(Mod.m_Usage.c_str(), MUTED);
		}
		if(Valid && !Running && StateNow != EState::ACTIVE)
		{
			// 未启用时只读脚本头部，不为生成预览加载 DLL 或运行代码。
			const auto Preview = [&](const char *pTitle, const std::string &Body, const char *pIcon, ColorRGBA Color) {
				if(Body.empty())
					return;
				const float Width = Area.w - 24.f;
				Area.HSplitTop(Measure(Width, Body.c_str()) + 51.f, &Info, &Area);
				if(!m_Detail.AddRect(Info))
					return;
				Info.HSplitBottom(7.f, &Info, nullptr);
				Info.Draw(ColorRGBA(Color.r, Color.g, Color.b, 0.065f), IGraphics::CORNER_ALL, 7.f);
				Info.VMargin(12.f, &Info);
				Info.HSplitTop(4.f, nullptr, &Info);
				Info.HSplitTop(26.f, &Row, &Info);
				CUIRect Symbol;
				Row.VSplitLeft(14.f, &Symbol, &Row);
				Icon(Symbol, pIcon, 11.f, Color);
				Row.VSplitLeft(5.f, nullptr, &Row);
				Label(Row, pTitle, 13.f, Color);
				Paragraph(Info, Body.c_str(), WHITE);
			};
			Preview(T("启用后可调", "Available settings"), Mod.m_Parameters, FontIcon::GEAR, ACCENT);
			if(HasActions || !Mod.m_vTexts.empty())
			{
				std::string Controls;
				for(const auto *pFields : {&Mod.m_vActions, &Mod.m_vTexts})
					for(const auto &Field : *pFields)
					{
						if(!Controls.empty())
							Controls += T("、", ", ");
						Controls += Field.second;
					}
				Preview(T("按键与输入", "Shortcuts and inputs"), Controls, FontIcon::KEYBOARD, ACCENT);
			}
			if(!Mod.m_vPermissions.empty() || Mod.m_Native)
			{
				if(Mod.m_Native)
					Note(T("此 DLL 拥有进程权限。启用前请核对来源和文件摘要。", "Native code has process access. Check its source and hash before enabling."), ALERT);
				else
				{
					str_format(aText, sizeof(aText), T("必需 %d 项，可选 %d 项。启用前会列出未授权项，由你确认。", "%d required, %d optional. Review missing permissions before enabling."),
						int(Mod.m_vRequired.size()), int(Mod.m_vPermissions.size() - Mod.m_vRequired.size()));
					Preview(T("权限说明", "Access"), aText, FontIcon::LOCK, ALERT);
				}
			}
		}
		if(Running)
		{
			if(m_Stage.NeedsReview(Mod) && Bar(m_Fix, T("有可选权限未开启", "Optional permissions"), T("管理权限", "Review"), ALERT))
				Review(Mod, false);
			if(Host.Listening("settings.draw", Mod.m_Id) && Bar(m_Custom, T("插件专属面板", "Mod panel"), T("打开面板", "Open panel"), ACCENT))
			{
				Bridge().ClearBindingEditor();
				str_copy(m_Menus.m_aTwOptions, Mod.m_Id.c_str());
			}
			Options(Area, Mod);
			if(!HasActions && Mod.m_vTexts.empty() && Host.Options(Mod.m_Id).empty() && !Host.Listening("settings.draw", Mod.m_Id))
				Note(T("此插件没有可调参数。", "This mod has no adjustable options."), MUTED);
		}
		for(const auto &Id : Mod.m_vConflicts)
		{
			if(!Host.Active(Id.c_str()))
				continue;
			str_format(aText, sizeof(aText), T("可能与正在运行的 %s 冲突。请检查两个插件的设置。", "May conflict with %s. Check both mods."), Id.c_str());
			Note(aText, ALERT);
		}
		if(!Mod.m_vReplaces.empty() && (Setup || Running || Mod.m_Native))
			Note(T("在「依赖与替换」中选择接管组件，或恢复原版。", "Use Providers to select a replacement or restore the original."), MUTED);
	}
	else if(m_Tab == 1)
	{
		if(Valid && Mod.m_Native)
		{
			if(Bar(m_Review, Mod.m_Trusted ? T("已信任原生代码", "Native code trusted") : T("未信任原生代码", "Untrusted DLL"), Mod.m_Trusted ? T("撤销信任", "Revoke") : T("查看并信任", "Review DLL"), ALERT))
				Review(Mod, false);
			Note(T("原生 DLL 具有完整进程权限。停用插件不会撤回此前执行的操作。", "Native code has full process access. Disabling cannot undo prior actions."), ALERT);
		}
		else if(Valid && !Mod.m_vPermissions.empty())
		{
			const int Granted = int(std::count_if(Mod.m_vPermissions.begin(), Mod.m_vPermissions.end(), [&](const auto &Name) { return Mod.Allows(Name); }));
			str_format(aText, sizeof(aText), T("已允许 %d / %d 项", "%d / %d allowed"), Granted, int(Mod.m_vPermissions.size()));
			if(Bar(m_Review, aText, T("管理权限", "Edit access"), ACCENT))
				Review(Mod, false);
			Note(T("禁用会停止运行，保留当前版本的授权。文件变化后需要重新确认。", "Disabling stops the mod but keeps grants for this version. Updates require a new review."), MUTED);
		}
		else
			Note(T("没有申请额外权限。", "No extra permissions requested."), MUTED);
		for(const auto &Name : Mod.m_vPermissions)
		{
			Area.HSplitTop(24.f, &Row, &Area);
			if(!m_Detail.AddRect(Row))
				continue;
			Row.VSplitRight(83.f, &Row, &Action);
			Label(Row, Name.c_str(), 13.f);
			Label(Action, Mod.Allows(Name) ? T("已允许", "Allowed") : Mod.Required(Name) ? T("必需", "Required") : T("未授予", "Not granted"), 12.5f, Mod.Allows(Name) ? ACCENT : MUTED, TEXTALIGN_MR);
		}
		if(Valid)
		{
			Area.HSplitTop(12.f, nullptr, &Area);
			if(Running)
			{
				if(Bar(m_Migrate, T("从旧版迁移设置", "Previous version"), T("查找旧版数据", "Check data"), ACCENT))
					Migrate(Mod);
			}
			else
				Note(T("插件运行后，可以检查兼容的旧版设置和私人数据。", "Start this mod to check for settings and private data from previous versions."), MUTED);
			Note(T("参数、键位和私人数据分别选择。合并前的其他 ID 只能导入兼容参数。权限不会迁移。", "Choose settings, keys and private data separately. Other IDs can import mapped settings only. Access is never transferred."), MUTED);
		}
	}
	else
		Links(Area, Mod);
	m_Detail.End();
	if(m_Tab == 2 && m_Menus.m_aTwFocus[0])
	{
		Focus(m_Menus.m_aTwFocus, true);
		m_Menus.m_aTwFocus[0] = 0;
	}
}

void SBrowser::Options(CUIRect &Area, const SMod &Mod)
{
	auto &Host = Platform();
	const auto Fields = Host.Options(Mod.m_Id);
	CUIRect Row;
	const auto Title = [&](const char *pHeading) {
		Area.HSplitTop(25.f, &Row, &Area);
		if(m_Detail.AddRect(Row))
			Label(Row, pHeading, 13.f, ACCENT);
	};
	const auto Next = [&]() {
		Area.HSplitTop(38.f, &Row, &Area);
		if(!m_Detail.AddRect(Row))
			return false;
		Row.HSplitBottom(4.f, &Row, nullptr);
		Row.Draw(ColorRGBA(1, 1, 1, 0.047f), IGraphics::CORNER_ALL, 5.f);
		Row.VMargin(8.f, &Row);
		return true;
	};
	const auto Report = [&](bool Saved) {
		Message(Saved ? T("已保存", "Saved") : T("未保存，请检查 F1 日志", "Not saved. Check F1."));
	};
	if(!Mod.m_vActions.empty())
	{
		Title(T("按键绑定", "Shortcuts"));
		for(size_t i = 0; i < Mod.m_vActions.size(); ++i)
			if(Next())
				Bridge().BindingRow(Row, Mod, i, m_Zh);
	}
	if(!Mod.m_vTexts.empty())
	{
		Title(T("输入内容", "Text settings"));
		for(size_t i = 0; i < Mod.m_vTexts.size(); ++i)
			if(Next())
				Bridge().TextRow(Row, Mod, i, m_Zh);
	}
	if(Fields.empty())
		return;

	Area.HSplitTop(31.f, &Row, &Area);
	if(m_Detail.AddRect(Row))
	{
		CUIRect Reset;
		Row.VSplitRight(112.f, &Row, &Reset);
		Reset.HMargin(4.f, &Reset);
		Label(Row, T("参数 · 自动保存", "Options · Auto-save"), 13.f, ACCENT);
		if(Button(&m_Reset, Reset, T("恢复默认参数", "Reset options"), MUTED))
			Report(Host.ResetOptions(Mod.m_Id));
	}
	for(size_t i = 0; i < Fields.size(); ++i)
	{
		const auto &Option = Fields[i];
		for(const auto &[Key, Group] : Mod.m_vGroups)
			if(Key == Option.m_Key)
				Title(Group.c_str());
		if(!Next())
			continue;

		auto &Controls = m_aFields[i];
		Row.HMargin(5.f, &Row);
		CUIRect Less, More, Choice;
		if(!Option.Available(Mod))
		{
			Row.VSplitRight(105.f, &Row, &Choice);
			Label(Row, Option.m_Label.c_str(), 13.f, MUTED);
			if(Button(&Controls.m_Choice, Choice, T("需授权", "Review"), ALERT))
				Review(Mod, false);
			continue;
		}
		int Value = Option.m_Value;
		const auto &vChoices = Option.m_vChoices;
		const bool Slider = vChoices.empty();
		if(vChoices.size() == 2)
		{
			const float Space = std::clamp(Row.w * 0.51f, 116.f, 202.f);
			Row.VSplitRight(Space, &Row, &Choice);
			Row.VSplitRight(4.f, &Row, nullptr);
			Label(Row, Option.m_Label.c_str(), 13.5f);
			Choice.VSplitMid(&Less, &More, 3.f);
			if(Button(&Controls.m_Less, Less, vChoices[0].c_str(), Value == 1 ? ACCENT : MUTED, Value == 1))
				Value = 1;
			if(Button(&Controls.m_More, More, vChoices[1].c_str(), Value == 2 ? ACCENT : MUTED, Value == 2))
				Value = 2;
		}
		else
		{
			Row.VSplitRight(25.f, &Row, &More);
			Row.VSplitRight(4.f, &Row, nullptr);
			if(Slider)
			{
				Row.VSplitRight(25.f, &Row, &Less);
				Row.VSplitRight(8.f, &Row, nullptr);
				Row.HMargin(1.f, &Row);
				Ui()->DoScrollbarOption(&Controls.m_Slider, &Value, &Row, Option.m_Label.c_str(), Option.m_Min, Option.m_Max,
					&CUi::ms_LinearScrollbarScale, CUi::SCROLLBAR_OPTION_DELAYUPDATE);
			}
			else
			{
				Row.VSplitRight(std::min(153.f, Row.w * 0.42f), &Row, &Choice);
				Row.VSplitRight(4.f, &Row, nullptr);
				Row.VSplitRight(25.f, &Row, &Less);
				Row.VSplitRight(5.f, &Row, nullptr);
				Label(Row, Option.m_Label.c_str(), 13.5f);
				if(Button(&Controls.m_Choice, Choice, vChoices[Value - 1].c_str(), ACCENT))
					Value = Value == Option.m_Max ? Option.m_Min : Value + 1;
			}
			if(Button(&Controls.m_Less, Less, Slider ? "-" : "<"))
				Value = !Slider && Value == Option.m_Min ? Option.m_Max : std::max(Option.m_Min, Value - 1);
			if(Button(&Controls.m_More, More, Slider ? "+" : ">"))
				Value = !Slider && Value == Option.m_Max ? Option.m_Min : std::min(Option.m_Max, Value + 1);
		}
		if(Value != Option.m_Value)
			Report(Host.SetOption(Mod.m_Id, Option.m_Key, Value));
	}
}

void SBrowser::Links(CUIRect &Area, const SMod &Mod)
{
	auto &Host = Platform();
	const auto &Catalog = Host.Catalog();
	CUIRect Row, ButtonRect;
	const auto RowText = [&](const char *pText, ColorRGBA Tint) {
		Area.HSplitTop(Measure(Area.w, pText) + 10.f, &Row, &Area);
		if(m_Detail.AddRect(Row))
			Paragraph(Row, pText, Tint);
	};
	RowText(T("依赖的插件", "Required mods"), ACCENT);
	if(Mod.m_vRequires.empty())
		RowText(T("可独立运行。", "No dependencies."), MUTED);
	for(size_t i = 0; i < Mod.m_vRequires.size(); ++i)
	{
		const auto &Id = Mod.m_vRequires[i];
		const auto *pDependency = Catalog.Find(Id);
		Area.HSplitTop(35.f, &Row, &Area);
		if(!m_Detail.AddRect(Row))
			continue;
		Row.VSplitRight(105.f, &Row, &ButtonRect);
		ButtonRect.HMargin(4.f, &ButtonRect);
		Label(Row, Id.c_str(), 14.f);
		if(!pDependency)
			Label(ButtonRect, T("未安装", "Not found"), 13.f, ALERT, TEXTALIGN_MR);
		else if(Button(&m_aLinkIds[i], ButtonRect, Status(*pDependency), Host.Active(Id.c_str()) ? ACCENT : ALERT))
		{
			// 延迟到滚动区域关闭后跳转，保持当前帧的裁剪配对。
			str_copy(m_Menus.m_aTwFocus, Id.c_str());
			return;
		}
	}
	if(!Mod.m_vReplaces.empty())
	{
		RowText(T("组件替换", "Replacements"), ACCENT);
		RowText(T("每个位置只保留一个选择。多个插件竞争且没有有效选择时，使用原版。图形后端在下次启动时切换。", "Only one provider per slot. When choices conflict, the original stays active until you pick. Backends change on restart."), MUTED);
	}
	for(size_t i = 0; i < Mod.m_vReplaces.size(); ++i)
	{
		const auto &Slot = Mod.m_vReplaces[i];
		const auto Owner = Catalog.Selected(Slot);
		const bool Chosen = Owner == Mod.m_Id;
		Area.HSplitTop(36.f, &Row, &Area);
		if(!m_Detail.AddRect(Row))
			continue;
		Row.VSplitRight(114.f, &Row, &ButtonRect);
		ButtonRect.HMargin(4.f, &ButtonRect);
		char aText[192];
		str_format(aText, sizeof(aText), "%s    %s", Slot.c_str(), Owner.empty() ? T("原版", "Original") : Owner.data());
		Label(Row, aText, 13.f);
		if(!Chosen && !Host.Active(Mod.m_Id.c_str()) && !(Slot == "backend" && Mod.m_Trusted && Mod.m_Error.empty()))
			Label(ButtonRect, T("需启用", "Enable first"), 13.f, MUTED, TEXTALIGN_MC);
		else if(Button(&m_aSlots[i], ButtonRect, Chosen ? T("恢复原版", "Restore") : T("使用此插件", "Select"), Chosen ? WHITE : ACCENT))
			Message(Host.Select(Slot, Chosen ? "" : Mod.m_Id) ? T("已保存选择", "Saved") : T("选择失败", "Selection failed"));
	}
	if(!Mod.m_vConflicts.empty())
		RowText(T("作者标记的潜在冲突", "Declared conflicts"), ACCENT);
	for(const auto &Id : Mod.m_vConflicts)
		RowText(Id.c_str(), Host.Active(Id.c_str()) ? ALERT : MUTED);
}
}
