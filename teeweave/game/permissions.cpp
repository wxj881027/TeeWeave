#include "bridge.h"
#include "browser.h"

#include <engine/font_icons.h>
#include <algorithm>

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
	if(Name == "game.bind")
		return Chinese ? "接收你为这个插件绑定的动作和松开通知，无法查看其他按键。" : "Receive only the actions you bind to this mod, including releases. No access to other keys.";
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
		return Chinese ? "每帧调整世界镜头、缩放、倾斜和宽高比。镜头偏移可能影响瞄准判断，停用后恢复。" : "Pan, zoom, tilt or adjust the aspect of the world. May affect aiming. Resets when disabled.";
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
		return Chinese ? "可隐藏原版特效和装饰，或缩小角色、物件、粒子和地图的绘制范围。只影响本机画面。" : "Hide stock effects or decorative layers, or reduce the draw distance of players, objects, particles and tiles.";
	if(Name == "sound.filter")
		return Chinese ? "降低音量或静音指定的游戏音效分组，无法录音。" : "Reduce or mute selected game sound categories without reading audio or accessing the microphone.";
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
	if(Name == "network.follow")
		return Chinese ? "自动换到你选定玩家所在的公开服务器。即使比赛计时中也会断开本体和分身，进度可能丢失。目标服务器会收到你的连接信息。" : "Switch to the selected player's public server, even mid-race. Disconnects you and your dummy. Progress can be lost. The destination sees your connection.";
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
	if(m_Popup == POPUP_TEEWEAVE)
		return true;
	const bool Settings = Client()->State() == IClient::STATE_OFFLINE ?
		(!m_ShowStart && m_MenuPage == PAGE_SETTINGS) : (m_GamePage == PAGE_SETTINGS);
	return Settings && g_Config.m_UiSettingsPage == SETTINGS_TEEWEAVE;
}

void CMenus::RenderTeeWeavePopup(CUIRect Screen)
{
	TwBrowser().Popup(Screen);
}

namespace tw
{
void SBrowser::Enable(const SMod &Mod)
{
	if(m_Stage.NeedsReview(Mod))
	{
		Review(Mod, true);
		return;
	}
	if(m_Filter == 3)
		m_Filter = 0;
	Platform().Command("enable", Mod.m_Id);
}

void SBrowser::Review(const SMod &Mod, bool Enabling)
{
	m_Stage.Start(Mod, Enabling);
	Open(Mod, Mod.m_Native ? EDialog::NATIVE : EDialog::PERMISSIONS);
}

void SBrowser::Migrate(const SMod &Mod)
{
	m_vHistory = Platform().Migrations(Mod.m_Id);
	if(m_vHistory.empty())
	{
		Message(T("没有兼容的旧版记录", "No compatible data found"));
		return;
	}
	m_HistoryIndex = 0;
	m_aTransfer.fill(false);
	Open(Mod, EDialog::MIGRATION);
}

void SBrowser::Open(const SMod &Mod, EDialog Dialog)
{
	if(m_Menus.m_Popup != CMenus::POPUP_NONE || !Mod.m_Valid || Platform().Catalog().Find(Mod.m_Id) != &Mod)
		return;
	m_Owner = Mod.m_Id;
	m_Digest = Mod.m_Digest;
	m_ReviewGeneration = Platform().Generation();
	m_Dialog = Dialog;
	m_Acknowledged = false;
	m_Permissions.Reset();
	m_Menus.m_aTwPressOwner[0] = 0;
	m_Menus.m_TwManagerSearch.Deactivate();
	Bridge().ClearBindingEditor();
	Ui()->ClosePopupMenus();
	Ui()->SetActiveItem(nullptr);
	Ui()->SetHotItem(nullptr);
	m_Menus.m_Popup = CMenus::POPUP_TEEWEAVE;
}

void SBrowser::Close()
{
	m_Owner.clear();
	m_Digest.clear();
	m_Stage = {};
	m_vHistory.clear();
	m_Menus.m_Popup = CMenus::POPUP_NONE;
	Ui()->SetActiveItem(nullptr);
	Ui()->SetHotItem(nullptr);
}

void SBrowser::Popup(CUIRect Screen)
{
	auto &Host = Platform();
	const auto *pMod = Host.Catalog().Find(m_Owner);
	// 不沿用文件刷新前的对话框，也不允许在控制台输入回车完成授权。
	if(!pMod || pMod->m_Digest != m_Digest || m_ReviewGeneration != Host.Generation())
	{
		Message(T("目录已变更，请重新核对插件", "Catalog changed. Review the mod again."));
		Close();
		return;
	}
	if(Ui()->ConsumeHotkey(CUi::HOTKEY_ESCAPE))
	{
		Close();
		return;
	}
	const bool Dll = m_Dialog == EDialog::NATIVE;
	const bool Transfer = m_Dialog == EDialog::MIGRATION;
	const bool Revoking = Dll && pMod->m_Trusted;
	const bool Enabling = !Transfer && m_Stage.m_Enabling;
	const char *pTitle = Transfer ? T("迁移旧版数据", "Import previous data") :
		Dll ? (Revoking ? T("撤销原生插件信任", "Revoke native trust") : T("信任并运行原生插件", "Trust and run native code")) :
		Enabling ? T("启用前确认权限", "Review access before enabling") : T("管理插件权限", "Manage mod access");
	const ColorRGBA Tint = Dll ? ALERT : ACCENT;
	Screen.Draw(ColorRGBA(0.012f, 0.021f, 0.04f, 0.76f), IGraphics::CORNER_ALL, 0.f);
	const float Height = Dll || Transfer ? 429.f : std::clamp(255.f + 79.f * pMod->m_vPermissions.size(), 334.f, 510.f);
	CUIRect Body = Screen;
	Body.VMargin(std::max(12.f, (Body.w - 548.f) * 0.5f), &Body);
	Body.HMargin(std::max(10.f, (Body.h - Height) * 0.5f), &Body);
	Body.Draw(ColorRGBA(Tint.r, Tint.g, Tint.b, 0.42f), IGraphics::CORNER_ALL, 13.f);
	Body.Margin(1.f, &Body);
	Body.Draw(ColorRGBA(0.064f, 0.098f, 0.14f, 1.f), IGraphics::CORNER_ALL, 12.f);
	Body.Margin(19.f, &Body);
	CUIRect Row, Glyph, Buttons, Confirm, Cancel;
	Body.HSplitTop(26.f, &Row, &Body);
	Row.VSplitLeft(22.f, &Glyph, &Row);
	Icon(Glyph, Dll ? FontIcon::TRIANGLE_EXCLAMATION : Transfer ? FontIcon::ARROWS_ROTATE : FontIcon::LOCK, 17.f, Tint);
	Row.VSplitLeft(8.f, nullptr, &Row);
	Label(Row, pTitle, 19.f);
	Body.HSplitTop(10.f, nullptr, &Body);
	Body.HSplitTop(22.f, &Row, &Body);
	Label(Row, pMod->m_Name.c_str(), 16.f, Tint);
	Body.HSplitTop(19.f, &Row, &Body);
	Label(Row, m_Owner.c_str(), 13.f, MUTED);
	Body.HSplitTop(8.f, nullptr, &Body);
	Body.HSplitBottom(32.f, &Body, &Buttons);
	Body.HSplitBottom(12.f, &Body, nullptr);
	const bool Allowed = Transfer ? MigrationRows(Body) : Dll ? NativeRows(Body, *pMod) : PermissionRows(Body, *pMod);
	Buttons.VSplitRight(172.f, &Buttons, &Confirm);
	Buttons.VSplitRight(8.f, &Buttons, nullptr);
	Buttons.VSplitRight(100.f, &Buttons, &Cancel);
	if(Button(&m_Cancel, Cancel, T("取消", "Cancel")))
	{
		Close();
		return;
	}
	const char *pSubmit = Transfer ? T("导入所选数据", "Import selected") :
		Dll ? (Revoking ? T("撤销并禁用", "Revoke and disable") : T("信任并启用", "Trust and enable")) :
		!Enabling ? T("保存权限", "Save access") :
		m_Stage.m_vGranted.empty() ? T("不授权并启用", "Enable without access") : T("允许所选并启用", "Allow and enable");
	if(!Allowed)
	{
		Confirm.Draw(RAISED, IGraphics::CORNER_ALL, 6.f);
		Label(Confirm, pSubmit, 14.f, MUTED, TEXTALIGN_MC);
		return;
	}
	if(!Button(&m_Submit, Confirm, pSubmit, Tint, true))
		return;

	bool Saved;
	if(Transfer)
		Saved = Host.Migrate(m_Owner, m_Digest, m_vHistory[m_HistoryIndex].m_Digest, m_aTransfer[0], m_aTransfer[2], m_aTransfer[1], m_vHistory[m_HistoryIndex].m_FromId);
	else if(Dll)
		Saved = Host.ReviewNative(m_Owner, m_Digest, !Revoking);
	else
		Saved = Host.Review(m_Owner, m_Digest, m_Stage.m_vGranted, Enabling);
	if(Saved)
	{
		if(!Transfer)
			m_Filter = 0;
		Message(Transfer ? T("已导入所选数据，权限未改变", "Imported. Permissions unchanged.") : T("已保存", "Saved"));
	}
	else
		Message(T("未保存，请刷新目录并检查 F1 日志", "Not saved. Scan and check F1."));
	Close();
}

bool SBrowser::PermissionRows(CUIRect Area, const SMod &Mod)
{
	CUIRect Row;
	const char *pText = m_Stage.m_Enabling ?
		T("仅在确认后生效。必需权限随启用一起确认，可选项可留空。", "Required access is part of enabling. Optional access can stay off.") :
		T("撤销必需权限会停止插件和依赖它的功能。取消可放弃本次更改。", "Revoking required access stops this mod and its dependents. Cancel discards edits.");
	Area.HSplitTop(Measure(Area.w, pText) + 11.f, &Row, &Area);
	Paragraph(Row, pText, MUTED);
	Begin(m_Permissions, Area, 66.f);
	for(size_t i = 0; i < Mod.m_vPermissions.size(); ++i)
	{
		const auto &Name = Mod.m_vPermissions[i];
		const bool Mandatory = Mod.Required(Name);
		const bool Locked = Mandatory && m_Stage.m_Enabling;
		const bool Granted = m_Stage.Contains(Name);
		const char *pWhy = Explain(Name, m_Zh);
		const float Width = Area.w - 22.f;
		const float Code = Measure(Width - 149.f, Name.c_str(), 13.f);
		const float Explanation = Measure(Width, pWhy, 13.f);
		Area.HSplitTop(44.f + std::max(Code, 18.f) + Explanation, &Row, &Area);
		if(!m_Permissions.AddRect(Row))
			continue;
		Row.HSplitBottom(6.f, &Row, nullptr);
		Row.Draw(ColorRGBA(1, 1, 1, 0.046f), IGraphics::CORNER_ALL, 6.f);
		Row.VMargin(11.f, &Row);
		Row.HSplitTop(8.f, nullptr, &Row);
		CUIRect Top, Type, Check;
		Row.HSplitTop(std::max(Code, 18.f) + 5.f, &Top, &Row);
		Top.VSplitRight(83.f, &Top, &Check);
		Top.VSplitLeft(62.f, &Type, &Top);
		Type.h = Check.h = 22.f;
		Label(Type, Mandatory ? T("必需", "Required") : T("可选", "Optional"), 12.5f, Mandatory ? ALERT : MUTED);
		Top.y += 4.f;
		Paragraph(Top, Name.c_str(), WHITE, 13.f);
		if(Locked)
			Label(Check, Mod.Allows(Name) ? T("已允许", "Allowed") : T("随启用允许", "On enable"), 12.5f, ACCENT, TEXTALIGN_MR);
		else if(Button(&m_aPermissionIds[i], Check, Granted ? T("允许", "Allow") : T("不允许", "Deny"), Granted ? ACCENT : MUTED, Granted))
			m_Stage.Toggle(Mod, Name);
		Row.y += 4.f;
		Paragraph(Row, pWhy, MUTED);
	}
	m_Permissions.End();
	return true;
}

bool SBrowser::NativeRows(CUIRect Area, const SMod &Mod)
{
	CUIRect Row;
	const char *pText = Mod.m_Trusted ?
		T("撤销信任会关闭插件。已执行的原生代码无法被撤回，渲染后端需要重启才能停用。", "Revoke trust and disable the DLL. This cannot undo code already run. A graphics backend stops on restart.") :
		T("原生 DLL 可以用客户端的系统权限读写文件、访问网络或执行其他代码。它不受脚本沙箱限制，声明的权限也无法限制它。请核对文件来源和 SHA-256。", "This native DLL can read or modify files, access the network and run code as the client. Script restrictions and declared permissions do not constrain it. Verify its source and SHA-256.");
	Area.HSplitTop(Measure(Area.w, pText, 14.f) + 16.f, &Row, &Area);
	Paragraph(Row, pText, ALERT, 14.f);
	// 固定两行显示完整摘要，避免省略号破坏核验。
	for(int i = 0; i < 2; ++i)
	{
		Area.HSplitTop(20.f, &Row, &Area);
		Label(Row, m_Digest.substr(i * 32, 32).c_str(), 14.f);
	}
	if(Mod.m_Trusted)
		return true;
	Area.HSplitTop(14.f, nullptr, &Area);
	Area.HSplitTop(32.f, &Row, &Area);
	if(Button(&m_Accept, Row, m_Acknowledged ?
		T("已确认信任此来源，点击取消勾选", "Source trusted. Click to uncheck") :
		T("我信任此来源，理解 DLL 拥有进程权限", "I trust this source and accept full process access"), m_Acknowledged ? ACCENT : WHITE, m_Acknowledged))
		m_Acknowledged = !m_Acknowledged;
	return m_Acknowledged;
}

bool SBrowser::MigrationRows(CUIRect Area)
{
	CUIRect Row, Previous, Next;
	Area.HSplitTop(25.f, &Row, &Area);
	Row.VSplitLeft(31.f, &Previous, &Row);
	Row.VSplitRight(31.f, &Row, &Next);
	if(m_vHistory.size() > 1)
	{
		const bool Older = Button(&m_Older, Next, ">");
		if(Older || Button(&m_Newer, Previous, "<"))
		{
			m_HistoryIndex = (m_HistoryIndex + (Older ? 1 : m_vHistory.size() - 1)) % m_vHistory.size();
			m_aTransfer.fill(false);
		}
	}
	const auto &Source = m_vHistory[m_HistoryIndex];
	char aText[192];
	str_format(aText, sizeof(aText), T("旧版 %d / %d   摘要 %.20s", "Source %d / %d   SHA-256 %.20s"), int(m_HistoryIndex + 1), int(m_vHistory.size()), Source.m_Digest.c_str());
	Label(Row, aText, 14.f, MUTED, TEXTALIGN_MC);
	Area.HSplitTop(6.f, nullptr, &Area);
	const float IdHeight = Measure(Area.w, Source.m_FromId.c_str(), 14.f);
	Area.HSplitTop(IdHeight + 8.f, &Row, &Area);
	Paragraph(Row, Source.m_FromId.c_str(), ACCENT, 14.f);
	const char *pBody = Source.m_FromId != m_Owner ?
		T("此插件合并了其他插件。只导入上方旧 ID 已映射的兼容参数，会覆盖对应值。不会导入私人数据、按键或权限。", "This mod replaces an older ID. Import only mapped compatible settings and overwrite those values. Private data, keys and access are excluded.") :
		T("只从自己信任的旧版导入。兼容参数会覆盖当前值，既有键位与私人记录保留。导入私人数据会重启此插件，新版本可读取这些数据。权限不会迁移。", "Import only from versions you trust. Compatible settings overwrite current values. Existing keys and private records are kept. Private imports restart the mod and expose those records to this version. Permissions stay separate.");
	Area.HSplitTop(Measure(Area.w, pBody) + 12.f, &Row, &Area);
	Paragraph(Row, pBody, MUTED);
	const char *apNames[] = {T("兼容参数", "Settings"), T("按键绑定", "Key bindings"), T("私人数据", "Private data")};
	const size_t aCounts[] = {Source.m_Options, Source.m_Bindings ? 1u : 0u, Source.m_Private};
	for(size_t i = 0; i < 3; ++i)
	{
		Area.HSplitTop(33.f, &Row, &Area);
		Area.HSplitTop(6.f, nullptr, &Area);
		CUIRect Check;
		Row.VSplitRight(115.f, &Row, &Check);
		str_format(aText, sizeof(aText), "%s    %d", apNames[i], int(aCounts[i]));
		Label(Row, i == 1 ? apNames[i] : aText, 14.f, aCounts[i] ? WHITE : MUTED);
		if(!aCounts[i])
			Label(Check, T("无可导入项", "Unavailable"), 13.f, MUTED, TEXTALIGN_MC);
		else if(Button(&m_aTransfers[i], Check, m_aTransfer[i] ? T("已选择", "Selected") : T("不导入", "Skip"), m_aTransfer[i] ? (i == 2 ? ALERT : ACCENT) : MUTED, m_aTransfer[i]))
			m_aTransfer[i] = !m_aTransfer[i];
	}
	return m_aTransfer[0] || m_aTransfer[1] || m_aTransfer[2];
}
}
