#include "bridge.h"
#include "browser.h"

#include <base/str.h>
#include <base/time.h>
#include <engine/shared/config.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>

#include <backend/loader.h>
#include <mods/catalog.h>

#include <algorithm>
#include <array>

bool CMenus::RenderTeeWeaveManager(CUIRect MainView, const char *pFeedback)
{
	auto &Bridge = *GameClient()->m_pTeeWeave;
	auto &Platform = Bridge.Platform();
	const auto &Catalog = Platform.Catalog();
	const char *pOwner = Bridge.ManagerProvider();
	if(!pOwner)
		return false;

	tw::SPageFrame Frame;
	const auto Now = time_get();
	const auto Elapsed = Now - m_TwManagerLastFrame;
	Frame.m_Delta = Elapsed > 0 && Elapsed <= time_freq() / 4 ? double(Elapsed) / time_freq() : 0.0;
	m_TwManagerLastFrame = Now;
	Frame.m_Width = MainView.w;
	Frame.m_Height = MainView.h;
	Frame.m_Chinese = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
	Frame.m_pFeedback = Now < m_TwPageMessageUntil ? m_aTwPageMessage : pFeedback;
	Frame.m_pFocus = m_aTwFocus;

	// 必须在同一个页面按下并松开。控制台、弹窗、失焦和跨页拖动均取消本次操作。
	const bool Available = m_Popup == POPUP_NONE && !GameClient()->m_GameConsole.IsActive();
	const bool Inside = Available && Ui()->MouseHovered(&MainView);
	const bool Captured = Ui()->CheckActiveItem(m_aTwPressOwner);
	if(Captured && (!Available || str_comp(m_aTwPressOwner, pOwner) != 0 || !Frame.m_Delta))
	{
		Ui()->SetActiveItem(nullptr);
		m_aTwPressOwner[0] = 0;
	}
	else if(Captured)
	{
		Frame.m_Held = Ui()->MouseButton(0);
		if(!Frame.m_Held)
		{
			Frame.m_Released = Inside;
			Ui()->SetActiveItem(nullptr);
			m_aTwPressOwner[0] = 0;
		}
	}
	else if(Inside && !Ui()->ActiveItem() && Ui()->MouseButtonClicked(0))
	{
		m_TwManagerSearch.Deactivate();
		str_copy(m_aTwPressOwner, pOwner);
		Ui()->SetActiveItem(m_aTwPressOwner);
		Frame.m_Clicked = true;
		Frame.m_Held = true;
	}
	if((Inside && !Ui()->ActiveItem()) || Frame.m_Held)
	{
		Frame.m_X = Ui()->MouseX() - MainView.x;
		Frame.m_Y = Ui()->MouseY() - MainView.y;
		if(!Frame.m_Held)
			Frame.m_Wheel = int(Ui()->ConsumeHotkey(CUi::HOTKEY_SCROLL_UP)) - int(Ui()->ConsumeHotkey(CUi::HOTKEY_SCROLL_DOWN));
	}

	// 在宿主过滤。脚本只知道匹配行号，看不到搜索框中的原始输入。
	std::array<double, tw::CCatalog::MAX_MODS> aRows, aStates;
	size_t Count = 0, Matches = 0;
	const auto &Browser = TwBrowser();
	for(const auto &Mod : Catalog.Mods())
	{
		const bool Backend = std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), "backend") != Mod.m_vReplaces.end();
		const bool Running = Platform.Active(Mod.m_Id.c_str()) || (Backend && tw::ActiveBackend(Mod.m_Id, Mod.m_Digest));
		if(Backend && Running)
			aStates[Count] = Mod.m_Enabled && Mod.m_Trusted && Catalog.Selected("backend") == Mod.m_Id ? 1 : 4;
		else if(!Mod.m_Enabled)
			aStates[Count] = 0;
		else if(Backend)
			aStates[Count] = Mod.m_Trusted && Mod.m_Error.empty() ? 3 : 2;
		else
			aStates[Count] = Running ? 1 : 2;
		if(Running && Browser.NeedsBinding(Mod))
			aStates[Count] = 2;
		if(Browser.m_vIndex[Count].Matches(Browser.m_vTerms))
			aRows[Matches++] = double(Count + 1);
		++Count;
	}
	Frame.m_Rows = {aRows.data(), Matches};
	Frame.m_States = {aStates.data(), Count};

	tw::CModPage::SAction Action;
	if(!Bridge.ManagerPage(CScreenRect(MainView.x, MainView.y, MainView.w, MainView.h), Frame, Action))
		return false;
	m_aTwFocus[0] = 0;

	// 回调返回以后再修改策略或发送 options.changed，避免在脚本执行途中重载。
	using EAction = tw::CModPage::EAction;
	switch(Action.m_Type)
	{
	case EAction::TOGGLE:
		if(const auto *pMod = Catalog.Find(Action.m_Id))
			Platform.Command(pMod->m_Enabled ? "disable" : "enable", Action.m_Id);
		break;
	case EAction::SET:
	case EAction::RESET:
	{
		const bool Saved = Action.m_Type == EAction::SET ?
			Platform.SetOption(Action.m_Id, Action.m_Key, Action.m_Value) : Platform.ResetOptions(Action.m_Id);
		str_copy(m_aTwPageMessage, Saved ? (Frame.m_Chinese ? "已保存" : "Saved") : (Frame.m_Chinese ? "保存失败" : "Save failed"));
		m_TwPageMessageUntil = Now + time_freq() * (Saved ? 2 : 5);
		break;
	}
	case EAction::CUSTOM:
		str_copy(m_aTwOptions, Action.m_Id.c_str());
		break;
	case EAction::REVIEW:
		if(const auto *pMod = Catalog.Find(Action.m_Id))
			TwBrowser().Review(*pMod, !pMod->m_Enabled || pMod->MissingRequired());
		break;
	case EAction::DETAILS:
		TwBrowser().Focus(Action.m_Id.c_str(), false);
		TwBrowser().m_Category.m_Selected.clear();
		TwBrowser().m_Source.m_Selected.clear();
		TwBrowser().m_Filter = 0;
		m_TwOriginal = true;
		break;
	case EAction::NONE:
		break;
	}
	return true;
}
