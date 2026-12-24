#include "bridge.h"

#include <base/str.h>
#include <engine/shared/config.h>
#include <engine/textrender.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>
#include <mods/catalog.h>

namespace
{
const char *Explain(std::string_view Name, bool Chinese)
{
	// 风险说明来自客户端，不能让请求权限的 Mod 自己编写授权提示。
	if(Name == "ui.manager")
		return Chinese ? "接管插件页，读取已安装插件和公开参数，点击时可调参及开关普通脚本。仅信任可靠的页面。可用 tw_settings original 返回原版。" : "Show installed mods and their public options. A click on this page can edit options or switch ordinary scripts. Use tw_settings original to bypass.";
	if(Name == "game.input")
		return Chinese ? "在游戏操作期间读取按键和绑定动作。" : "Read keys and named bindings during gameplay.";
	if(Name == "chat.send")
		return Chinese ? "以你的身份自动发送公开聊天消息，其他玩家可以看到。" : "Send public chat as you without asking again.";
	if(Name == "chat.team")
		return Chinese ? "读取你收到的队伍聊天。" : "Read incoming team chat.";
	if(Name == "chat.whisper")
		return Chinese ? "读取私聊消息，可能包含隐私信息。" : "Read private messages, including sensitive text.";
	if(Name == "game.weapon")
		return Chinese ? "游戏中主动切换当前操作角色的武器。" : "Change the current player's weapon during gameplay.";
	if(Name == "config.overlay")
		return Chinese ? "在绘制期间临时覆盖部分 HUD 和名称牌设置。" : "Override selected HUD and nameplate settings while drawing.";
	if(Name == "audio.samples")
		return Chinese ? "读取游戏输出的立体声音频片段，可用于波形和频谱。不包含麦克风或其他应用。" : "Read short samples of game audio. No microphone or other apps.";
	if(Name == "audio.output")
		return Chinese ? "读取游戏输出的左右声道峰值。此能力不包含麦克风。" : "Read left and right game audio levels. No microphone access.";
	if(Name.starts_with("runtime."))
		return Chinese ? "由第三方运行时执行此脚本。隔离措施取决于运行时实现。" : "Use a third-party runtime. Its own sandbox rules apply.";
	return Chinese ? "此能力由第三方扩展提供。请先核对提供者和文档。" : "Third-party permission. Verify the provider and its documentation first.";
}
}

bool CMenus::ReviewingTeeWeave() const
{
	if(!m_MenuActive)
		return false;
	if(m_Popup == POPUP_CONFIRM && m_aPopupButtons[BUTTON_CONFIRM].m_pfnCallback == &CMenus::ConfirmTeeWeavePermission)
		return true;
	const bool Settings = Client()->State() == IClient::STATE_OFFLINE ?
		(!m_ShowStart && m_MenuPage == PAGE_SETTINGS) : (m_GamePage == PAGE_SETTINGS);
	return Settings && g_Config.m_UiSettingsPage == SETTINGS_TEEWEAVE;
}

void CMenus::ConfirmTeeWeavePermission()
{
	if(!GameClient()->m_pTeeWeave->Platform().Permission(m_aTwReviewId, m_aTwReviewDigest, m_aTwReviewPermission, true))
	{
		const bool Chinese = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
		PopupMessage("TeeWeave", Chinese ? "授权未生效。请重载并重新核对脚本和权限。" : "Permission not granted. Reload and verify the file and permission.", Chinese ? "关闭" : "Close");
	}
}

void CMenus::RenderTeeWeavePermission(CUIRect Row, size_t ModIndex)
{
	auto &Platform = GameClient()->m_pTeeWeave->Platform();
	const auto &Mod = Platform.Catalog().Mods()[ModIndex];
	const bool Chinese = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
	static std::string s_Mod;
	static size_t s_Index = 0;
	if(s_Mod != Mod.m_Id || s_Index >= Mod.m_vPermissions.size())
	{
		s_Mod = Mod.m_Id;
		s_Index = 0;
	}
	static CButtonContainer s_Back, s_Next, s_Grant, s_Revoke;
	CUIRect Action, Left, Right;
	Row.HMargin(1.5f, &Row);
	Row.VSplitRight(118.f, &Row, &Action);
	Row.VSplitRight(8.f, &Row, nullptr);
	const size_t Count = Mod.m_vPermissions.size();
	if(Count > 1)
	{
		Row.VSplitRight(24.f, &Row, &Right);
		Row.VSplitRight(4.f, &Row, nullptr);
		Row.VSplitRight(24.f, &Row, &Left);
		if(DoButton_Menu(&s_Back, "<", 0, &Left))
			s_Index = (s_Index + Count - 1) % Count;
		if(DoButton_Menu(&s_Next, ">", 0, &Right))
			s_Index = (s_Index + 1) % Count;
	}
	const auto &Name = Mod.m_vPermissions[s_Index];
	const bool Granted = Mod.Allows(Name);
	char aLabel[224];
	str_format(aLabel, sizeof(aLabel), Chinese ? "权限  %d/%d    %s    %s" : "Permission  %d/%d    %s    %s",
		int(s_Index + 1), int(Count), Name.c_str(), Granted ? (Chinese ? "已允许" : "Granted") : (Chinese ? "未授权" : "Not granted"));
	Ui()->DoLabel(&Row, aLabel, 13.f, TEXTALIGN_ML);
	if(Granted)
	{
		if(DoButton_Menu(&s_Revoke, Chinese ? "撤销" : "Revoke", 0, &Action) &&
			!Platform.Permission(Mod.m_Id, Mod.m_Digest, Name, false))
			PopupMessage("TeeWeave", Chinese ? "撤销失败。请重载后重试。" : "Could not revoke. Reload and try again.", Chinese ? "关闭" : "Close");
		return;
	}
	if(DoButton_Menu(&s_Grant, Chinese ? "查看并授权" : "Review", 0, &Action))
	{
		str_copy(m_aTwReviewId, Mod.m_Id.c_str());
		str_copy(m_aTwReviewDigest, Mod.m_Digest.c_str());
		str_copy(m_aTwReviewPermission, Name.c_str());
		char aBody[768];
		str_format(aBody, sizeof(aBody), Chinese ?
			"脚本 %s 申请 %s\n\n%s\n\n仅授权这份脚本。内容更新后需要重新确认。\nSHA-256  %.16s…" :
			"Script %s requests %s\n\n%s\n\nOnly this script is authorized. Changes require a new grant.\nSHA-256  %.16s…",
			m_aTwReviewId, m_aTwReviewPermission, Explain(Name, Chinese), m_aTwReviewDigest);
		PopupConfirm(Chinese ? "允许脚本使用这项权限？" : "Allow this permission?", aBody,
			Chinese ? "允许" : "Allow", Chinese ? "取消" : "Cancel", &CMenus::ConfirmTeeWeavePermission);
	}
}
