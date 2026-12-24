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
	if(Name == "game.control")
		return Chinese ? "每次游戏输入可改方向、瞄准、跳跃和钩。不同插件对同一项的请求冲突时保留原输入。" : "Change movement, aim, jump and hook for each input. Conflicts keep your input.";
	if(Name == "game.dummy")
		return Chinese ? "主动切换当前控制的角色，或让分身按游戏原有节奏上锤。" : "Switch the controlled character or request dummy hammering during play.";
	if(Name == "game.team")
		return Chinese ? "接收邀请队号，代本体或分身加入、退出或锁定队伍。可能影响当前跑图。" : "Read invitations and join, leave or lock a team on either connection. Can affect the current run.";
	if(Name == "game.vote")
		return Chinese ? "读取投票标题和已知发起人，在未投票时代表你投赞成或反对票。" : "Read vote descriptions and known callers and cast an undecided vote as you.";
	if(Name == "game.contacts")
		return Chinese ? "读取本服玩家在你本地的好友、屏蔽、敌人标记和暂离状态。" : "See your friend, mute, foe and AFK flags for players on this server.";
	if(Name == "chat.filter")
		return Chinese ? "隐藏或用星号遮盖他人的公开聊天。后续公开聊天事件不会收到被隐藏的部分。" : "Hide or mask other players' public messages before display and regular chat events.";
	if(Name == "chat.respond")
		return Chinese ? "公开聊天提及你时读取作者、屏蔽和后台状态，可在后台私聊回复对方。" : "See who mentions you publicly, mute and focus state, and whisper a reply even in the background.";
	if(Name == "chat.direct")
		return Chinese ? "代你的本体或分身向本服玩家发送私聊。无权读取收到的私聊。" : "Whisper as your main or dummy. Does not allow reading private messages.";
	if(Name == "camera.control")
		return Chinese ? "每帧改变世界画面的镜头中心和缩放。镜头偏移可能影响瞄准判断，停用后恢复。" : "Pan and zoom the rendered world. May affect aiming. Resets when disabled.";
	if(Name == "render.style")
		return Chinese ? "临时改变角色、武器和钩的外观、大小、位置与可见性，仅对本地画面生效。" : "Temporarily change the local appearance and visibility of characters, weapons and hooks.";
	if(Name == "game.practice")
		return Chinese ? "可将游戏操作转到本地练习世界。服务器仍在运行，你的真实角色仍可能死亡。F1 输入 tw_practice_exit 退出。" : "Route controls to a private practice world. Online play continues and the real tee can still die. Use tw_practice_exit to exit.";
	if(Name == "game.spectate")
		return Chinese ? "在游戏中为本体或分身发送 /spec 退出当前观战或暂停。" : "Use /spec to return a spectating or paused character to play.";
	if(Name == "game.rescue")
		return Chinese ? "代本体或分身向当前服务器发送 /r，仅限服务器明确标为练习模式的角色。" : "Use /r on either connection in a server practice team.";
	if(Name == "game.kill")
		return Chinese ? "主动对当前角色发出自杀请求。可能丢失跑图进度。复制动作和本地练习期间不可用。" : "Request a kill of the active tee. Can lose race progress. Blocked during copy moves or local practice.";
	if(Name == "game.emote")
		return Chinese ? "代你在当前服务器发送表情。开启复制动作时分身也会发送。" : "Send emoticons, also on the other connection when copying moves.";
	if(Name == "network.dummy")
		return Chinese ? "主动向当前服务器连接分身，服务器会收到你的分身信息。不能指定其他地址。" : "Connect your dummy to the current server and share its player information. Cannot choose an address.";
	if(Name == "game.fire")
		return Chinese ? "主动让当前角色开火。不会取消玩家的手动开火，本地练习时不生效。" : "Press fire on the active tee. Cannot block manual fire. Inactive during local practice.";
	if(Name == "game.partner")
		return Chinese ? "代你控制另一连接的方向、跳跃、出钩、瞄准和开火。原版分身控制、复制动作和上锤优先。" : "Move, jump, hook, aim and fire with your other tee. Original dummy controls, copy moves and hammer take priority.";
	if(Name == "profile.alias")
		return Chinese ? "在当前 0.6 服务器上临时改本体或分身的公开名称，可能影响排名、好友识别和当前成绩。不会保存配置。" : "Temporarily change your public name on a 0.6 server. Can affect rankings, recognition and runs. Does not save settings.";
	if(Name == "render.filter")
		return Chinese ? "减少原版粒子、装饰图层或枪口特效，仅影响本机画面。" : "Suppress categories of stock particles, decorative layers or muzzle flashes on this client.";
	if(Name == "sound.filter")
		return Chinese ? "静音指定的游戏音效分组，不读取声音或麦克风。" : "Mute selected game sound categories without reading audio or accessing the microphone.";
	if(Name == "assets.skin")
		return Chinese ? "按名称请求客户端已登记的本地 0.6 皮肤，用于当前画面。不能访问自选路径、枚举文件或触发下载。" : "Request indexed local 0.6 skins by name. No arbitrary file paths, file enumeration or downloads.";
	if(Name == "clock.local")
		return Chinese ? "只读取本机当前小时数（0 至 23），用于按时段调色。" : "Read only the local hour of the day (0 to 23) for time-based effects.";
	if(Name == "game.practice_move")
		return Chinese ? "只在当前服务器已标记为练习的队伍内发送 /tpxy 移动受控角色。不会开启练习。" : "Send /tpxy only to move the current tee in an existing server practice team. Cannot start practice.";
	if(Name == "practice.assist")
		return Chinese ? "经本地练习插件同意后，可读取当前练习角色的位置和冻结状态，并移动冻结的练习角色。不能控制真实角色。" : "With owner consent, read the local practice position and move that frozen tee. No real server actions.";
	if(Name == "files.chat")
		return Chinese ? "把已显示的玩家聊天按天存为本地明文，按保留天数清理此插件同版本创建的旧记录。不能指定路径或读取日志。" : "Save displayed player chat as local plaintext and expire this build's own archives according to retention. No custom paths or log access.";
	if(Name == "game.pointer")
		return Chinese ? "调整游戏内鼠标移动灵敏度或限制准星范围，不改设置、菜单、手柄或系统鼠标。" : "Scale or clamp relative gameplay mouse movement. Does not change preferences, menus, controllers or the system pointer.";
	if(Name == "chat.dismiss")
		return Chinese ? "在游戏中收起聊天输入，按频道暂存草稿。不能读取草稿或发消息。" : "Dismiss in-game chat, keeping private drafts by channel. Cannot read drafts or send messages.";
	if(Name == "chat.drafts")
		return Chinese ? "按 Esc 后由游戏分频道暂存聊天草稿。脚本不能读取、写入或发送草稿。" : "Let the game keep per-channel chat drafts after Escape. No script access to read, edit or send drafts.";
	if(Name == "practice.observe")
		return Chinese ? "练习所有者同意后读取练习角色的位置、速度、武器、钩线和冻结状态，可用于录制。不能控制角色。" : "Read local practice positions, velocity, weapon, hooks and freeze status with owner consent, including for recording. No control.";
	if(Name == "game.guard")
		return Chinese ? "收到你的 kill 指令并可阻止自杀。不会主动发出 kill。" : "Observe and cancel your kill command. Does not initiate a kill.";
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
