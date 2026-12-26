#include "bridge.h"

#include <base/hash_ctxt.h>
#include <base/str.h>
#include <base/time.h>

#include <engine/client/keyboard.h>
#include <engine/keys.h>

#include <game/client/gameclient.h>
#include <mods/catalog.h>

#include <algorithm>
#include <cstring>

namespace tw
{
namespace
{
using TAction = CBindingMap::SAction;

static_assert(CBindingMap::MAX_KEY == KEY_LAST && CBindingMap::MAX_MASK == KeyModifier::COMBINATION_COUNT && CBindingMap::CANCEL_KEY == KEY_ESCAPE);

constexpr std::string_view PREFIX = "+tw_action ";

bool ManualCommand(const CBinds &Binds, const TAction &Action)
{
	if(!Action.m_Manual.m_Key)
		return false;
	const std::string_view Command = Binds.Get(Action.m_Manual.m_Key, Action.m_Manual.m_Mask);
	return Command.starts_with(PREFIX) && Command.substr(PREFIX.size()) == Action.m_Name;
}

// 带修饰键的按键若未单独绑定，DDNet 在多数情况下会回退到不带修饰键的绑定。
std::string_view Original(const CBinds &Binds, SShortcut Slot)
{
	const std::string_view Command = Binds.Get(Slot.m_Key, Slot.m_Mask);
	if(Command.empty() && Slot.m_Mask &&
		Slot.m_Mask != ((1 << KeyModifier::CTRL) | (1 << KeyModifier::SHIFT)) &&
		Slot.m_Mask != ((1 << KeyModifier::GUI) | (1 << KeyModifier::SHIFT)))
		return Binds.Get(Slot.m_Key, KeyModifier::NONE);
	return Command;
}

std::string Fingerprint(const CCatalog &Catalog, const TAction &Action, std::string_view Command)
{
	if(Command.empty())
		return {};
	const auto *pMod = Catalog.Find(Action.m_Id);
	if(!pMod)
		return "unavailable";
	// 接管许可限定到当前代码、动作与原绑定。插件更新、玩家改绑后都重新确认。
	SHA256_CTX State;
	sha256_init(&State);
	for(const auto *pPart : {&Action.m_Id, &Action.m_Name, &pMod->m_Digest, &pMod->m_ManifestDigest})
		sha256_update(&State, pPart->c_str(), pPart->size() + 1);
	sha256_update(&State, Command.data(), Command.size());
	char aDigest[SHA256_MAXSTRSIZE];
	sha256_str(sha256_finish(&State), aDigest, sizeof(aDigest));
	return aDigest;
}

void FillText(CLineInput &Input, const std::string &Saved)
{
	if(Saved.size() <= 512 && Saved.find('\0') == Saved.npos && !std::strpbrk(Saved.c_str(), "\r\n") && str_utf8_check(Saved.c_str()))
		Input.Set(Saved.c_str());
	else
		Input.Clear();
}

bool Visible(const CUi &Ui, const CUIRect &Row)
{
	if(!Ui.IsClipped())
		return true;
	const auto &Clip = *Ui.ClipArea();
	return Row.y + Row.h > Clip.y && Row.y < Clip.y + Clip.h && Row.x + Row.w > Clip.x && Row.x < Clip.x + Clip.w;
}

void ReleaseTextFocus(CUi &Ui, SBindingEditor &Editor)
{
	if(Editor.m_pEditing && Editor.m_pEditing->IsActive())
	{
		// DoEditBox 会根据上次活动控件自动恢复焦点。隐藏后也要清掉其记录，
		// 否则切换插件时复用同一行会让未选中的输入框开始收集按键。
		if(!Ui.ActiveItem() || Ui.ActiveItem() == Editor.m_pEditing)
		{
			Ui.SetActiveItem(&Editor);
			Ui.SetActiveItem(nullptr);
		}
		Editor.m_pEditing->Deactivate();
	}
	Editor.m_pEditing = nullptr;
	Editor.m_EditShown = false;
}

std::string Peer(const TAction *pAction)
{
	return pAction ? pAction->m_Id + "/" + pAction->m_Name : "";
}

void Label(CUi &Ui, const CUIRect &Row, const char *pText, int Align = TEXTALIGN_ML, float Size = 13.f)
{
	SLabelProperties Props;
	Props.m_MaxWidth = Row.w;
	Props.m_EllipsisAtEnd = true;
	Props.m_MinimumFontSize = 10.f;
	Ui.DoLabel(&Row, pText, Size, Align, Props);
}

bool Button(CUi &Ui, CButtonContainer &ButtonId, const CUIRect &Rect, const char *pLabel, bool Primary)
{
	const bool Clicked = Ui.DoButtonLogic(&ButtonId, 0, &Rect, BUTTONFLAG_LEFT) == 1;
	const float Alpha = Ui.ButtonColorMul(&ButtonId);
	Rect.Draw(Primary ? ColorRGBA(0.16f, 0.65f, 0.57f, 0.62f * Alpha) : ColorRGBA(1.f, 1.f, 1.f, 0.13f * Alpha), IGraphics::CORNER_ALL, 5.f);
	Label(Ui, Rect, pLabel, TEXTALIGN_MC, 12.f);
	return Clicked;
}
}

void CBridge::RefreshBindings()
{
	m_BindingsDirty = false;
	CancelBindings();
	ClearBindingEditor();
	m_Bindings.Clear();
	for(const auto &Mod : m_Platform.Catalog().Mods())
	{
		if(Mod.m_vActions.empty() || m_Platform.Catalog().Find(Mod.m_Id) != &Mod)
			continue;
		const bool Ready = m_Platform.Listening("game.binding", Mod.m_Id) && Mod.Allows("game.bind");
		for(const auto &[Name, DisplayName] : Mod.m_vActions)
			m_Bindings.Declare(Mod.m_Id, Name, Ready);
		std::string Saved;
		if(Ready && m_Platform.ReadSetting(Mod.m_Id, "tw.bindings", Saved))
			m_Bindings.Restore(Mod.m_Id, Saved, KEY_LAST, KeyModifier::COMBINATION_COUNT, KEY_ESCAPE);
	}
	SyncManualKeys();
}

// 只在加载和查看设置时查找手工 bind 的动作，游戏输入路径不遍历 DDNet 键位表。
void CBridge::SyncManualKeys()
{
	m_Bindings.ClearManual();
	for(int Mask = 0; Mask < KeyModifier::COMBINATION_COUNT; Mask += 2)
		for(int Key = KEY_FIRST + 1; Key < KEY_LAST; ++Key)
		{
			const std::string_view Command = m_Game.m_Binds.Get(Key, Mask);
			if(!Command.starts_with(PREFIX))
				continue;
			auto *pEntry = m_Bindings.Route(Command.substr(PREFIX.size()));
			if(pEntry && !pEntry->m_Manual.m_Key)
				pEntry->m_Manual = {Key, Mask};
		}
	m_BindingEditor.m_NextScan = time_get() + time_freq();
}

void CBridge::CancelBindings()
{
	m_Strokes.Clear();
	while(!m_BindingFocus.empty())
	{
		const auto Owner = m_BindingFocus.extract(m_BindingFocus.begin());
		m_Platform.EmitTo(Owner.value(), "game.binding_lost", {}, &m_Context);
	}
}

void CBridge::BindingFrame()
{
	if(m_BindingsDirty)
		RefreshBindings();
	if((!m_BindingFocus.empty() || !m_Strokes.Empty()) && !Playing())
		CancelBindings();

	auto &Editor = m_BindingEditor;
	if(Editor.m_Id.empty())
		return;
	if(!m_Game.m_Menus.ReviewingTeeWeave() || m_Game.m_GameConsole.IsActive())
	{
		ClearBindingEditor();
		return;
	}
	if(Editor.m_Capture >= 0 && !Editor.m_CaptureShown)
	{
		m_Game.m_KeyBinder.AbortPendingKey();
		Editor.m_Capture = -1;
	}
	if(!Editor.m_ConflictShown)
		Editor.m_Conflict = {};
	if(!Editor.m_EditShown)
		ReleaseTextFocus(*m_Game.Ui(), Editor);
	Editor.m_EditShown = false;
	Editor.m_CaptureShown = Editor.m_ConflictShown = false;
	if(time_get() >= Editor.m_NextScan)
		SyncManualKeys();
}

void CBridge::LegacyAction(const char *pAction, bool Down)
{
	if(!m_Running || !Playing() || !*pAction || std::strlen(pAction) > 128 || !m_Strokes.Command(pAction, Down))
		return;
	if(m_Bindings.Declared(pAction))
	{
		if(const auto *pActionOwner = m_Bindings.Route(pAction))
		{
			m_BindingFocus.insert(pActionOwner->m_Id);
			m_Platform.EmitTo(pActionOwner->m_Id, "game.binding", {TwString(pAction), TwBool(Down)}, &m_Context);
		}
		return;
	}
	// 未声明动作的老插件保留 game.input 权限下的兼容通道，新插件不能旁听。
	if(m_Platform.Listening("game.action"))
		for(const auto &Mod : m_Platform.Catalog().Mods())
			if(Mod.m_vActions.empty() && Mod.Allows("game.input") && m_Platform.Listening("game.action", Mod.m_Id))
				m_Platform.EmitTo(Mod.m_Id, "game.action", {TwString(pAction), TwBool(Down)}, &m_Context);
}

bool CBridge::ShortcutInput(const IInput::CEvent &Event)
{
	if(Event.m_Key == KEY_ESCAPE)
		return false;
	const int Modifier = CBinds::GetModifierMaskOfKey(Event.m_Key);
	bool Consumed = false;
	if(Event.m_Flags & IInput::FLAG_PRESS)
	{
		const SShortcut Slot{Event.m_Key, CBinds::GetModifierMask(m_Game.Input()) & ~Modifier};
		if(m_Strokes.Held(Event.m_Key))
			Consumed = true;
		else if(const auto *pAction = m_Bindings.Match(Slot); pAction && m_Platform.Active(pAction->m_Id.c_str()) &&
			pAction->Accepts(Fingerprint(m_Platform.Catalog(), *pAction, Original(m_Game.m_Binds, Slot))))
		{
			if(m_Strokes.Press(Slot, (Event.m_Flags & IInput::FLAG_REPEAT) != 0))
			{
				m_BindingFocus.insert(pAction->m_Id);
				m_Platform.EmitTo(pAction->m_Id, "game.binding", {TwString(pAction->m_Name.c_str()), TwBool(true)}, &m_Context);
			}
			Consumed = true;
		}
		else if((Event.m_Flags & IInput::FLAG_REPEAT) && !(Event.m_Flags & IInput::FLAG_RELEASE))
		{
			// 失焦时会丢弃按下记录。重新切回时，单条旧绑定的系统连发不能算一次新按下。
			// 复合命令仍由 DDNet 解释，避免同时拦截其他原版操作。
			const auto Command = Original(m_Game.m_Binds, Slot);
			Consumed = Command.starts_with(PREFIX) && Command.find(';') == Command.npos;
		}
	}
	if(Event.m_Flags & IInput::FLAG_RELEASE)
	{
		// 修饰键先松开时也交还动作。普通 release 仍要传给原版组件以清理各自的按键状态。
		m_Strokes.Release(Event.m_Key, Modifier, [this](SShortcut Slot) {
			if(const auto *pAction = m_Bindings.Match(Slot))
				m_Platform.EmitTo(pAction->m_Id, "game.binding", {TwString(pAction->m_Name.c_str()), TwBool(false)}, &m_Context);
		});
	}
	return Consumed;
}

bool CBridge::Bound(const SMod &Mod, size_t Index) const
{
	const auto *pAction = Index < Mod.m_vActions.size() ? m_Bindings.Find(Mod.m_Id, Mod.m_vActions[Index].first) : nullptr;
	return pAction && (pAction->m_Slot.m_Key || ManualCommand(m_Game.m_Binds, *pAction)) && !BindingConflict(Mod, Index);
}

bool CBridge::BindingConflict(const SMod &Mod, size_t Index) const
{
	const auto *pAction = Index < Mod.m_vActions.size() ? m_Bindings.Find(Mod.m_Id, Mod.m_vActions[Index].first) : nullptr;
	if(!pAction)
		return false;
	if(pAction->m_Slot.m_Key)
		return m_Bindings.Conflict(*pAction) || !pAction->Accepts(Fingerprint(m_Platform.Catalog(), *pAction, Original(m_Game.m_Binds, pAction->m_Slot)));
	const auto *pOther = m_Bindings.Match(pAction->m_Manual);
	return pOther && ManualCommand(m_Game.m_Binds, *pAction) &&
		pOther->Accepts(Fingerprint(m_Platform.Catalog(), *pOther, Original(m_Game.m_Binds, pAction->m_Manual)));
}

bool CBridge::SaveBinding(TAction &Action, SShortcut Slot, const std::string &Consent)
{
	const bool ReplacingManual = !Action.m_Slot.m_Key && Slot != Action.m_Manual && ManualCommand(m_Game.m_Binds, Action);
	if(!m_Bindings.Change(Action, Slot, Consent, [this](const std::string &Id, const std::string &Value) {
		return m_Platform.WriteBindings(Id, Value);
	}))
		return false;
	// 用户在快捷键行明确清除或改绑原有的单条 +tw_action 时才清理它。
	// 不碰手工写的复合命令、刚被玩家改掉的命令或被临时覆盖的普通原版绑定。
	if(ReplacingManual)
	{
		m_Game.m_Binds.Bind(Action.m_Manual.m_Key, "", false, Action.m_Manual.m_Mask);
		SyncManualKeys();
	}
	return true;
}

void CBridge::ClearBindingEditor()
{
	auto &Editor = m_BindingEditor;
	if(Editor.m_Id.empty())
		return;
	if(Editor.m_Capture >= 0)
		m_Game.m_KeyBinder.AbortPendingKey();
	Editor.m_Capture = -1;
	Editor.m_Id.clear();
	Editor.m_Digest.clear();
	Editor.m_Conflict = {};
	Editor.m_CaptureShown = Editor.m_ConflictShown = false;
	auto &Ui = *m_Game.Ui();
	ReleaseTextFocus(Ui, Editor);
	const auto *pActive = Ui.ActiveItem();
	for(auto &Row : Editor.m_aKeys)
	{
		if(pActive == &Row.m_Read || pActive == &Row.m_Clear || pActive == &Row.m_Confirm || pActive == &Row.m_Cancel)
			Ui.SetActiveItem(nullptr);
		Row.m_ErrorUntil = 0;
	}
	for(auto &Row : Editor.m_aTexts)
	{
		if(pActive == &Row.m_Apply || pActive == &Row.m_Input)
			Ui.SetActiveItem(nullptr);
		Row.m_Input.Deactivate();
		Row.m_Input.Clear();
		Row.m_Loaded = false;
		Row.m_pFeedback = nullptr;
		Row.m_Until = 0;
	}
}

void CBridge::PrepareBindingEditor(const SMod &Mod)
{
	auto &Editor = m_BindingEditor;
	if(Editor.m_Id == Mod.m_Id && Editor.m_Digest == Mod.m_Digest)
		return;
	ClearBindingEditor();
	Editor.m_Id = Mod.m_Id;
	Editor.m_Digest = Mod.m_Digest;
	if(time_get() >= Editor.m_NextScan)
		SyncManualKeys();
}

void CBridge::BindingRow(const CUIRect &Row, const SMod &Mod, size_t Index, bool Chinese)
{
	auto &Editor = m_BindingEditor;
	if(Index >= Mod.m_vActions.size() || Index >= Editor.m_aKeys.size() || !Visible(*m_Game.Ui(), Row))
		return;
	PrepareBindingEditor(Mod);
	auto &Ui = *m_Game.Ui();
	auto &Buttons = Editor.m_aKeys[Index];
	const auto &[Name, Title] = Mod.m_vActions[Index];
	auto *pAction = m_Bindings.Find(Mod.m_Id, Name);
	CUIRect Area;
	Row.HMargin(std::max(0.f, (Row.h - 23.f) * 0.5f), &Area);
	CUIRect Left, Right;
	Area.VSplitRight(std::min(165.f, Area.w * 0.53f), &Left, &Right);
	Left.VSplitRight(5.f, &Left, nullptr);
	if(!pAction || !m_Platform.Active(Mod.m_Id.c_str()))
	{
		Label(Ui, Left, Title.c_str());
		Label(Ui, Right, Mod.Allows("game.bind") ? (Chinese ? "尚未就绪" : "Not ready") :
			(Chinese ? "待授权快捷键" : "Grant shortcuts"), TEXTALIGN_MR, 12.f);
		return;
	}

	auto &Pending = Editor.m_Conflict;
	const auto Apply = [&](SShortcut Slot, const std::string &Approval) {
		Buttons.m_ErrorUntil = SaveBinding(*pAction, Slot, Approval) ? 0 : time_get() + 4 * time_freq();
	};
	const auto Review = [&](SShortcut Slot) {
		const auto Command = Slot.m_Key ? Original(m_Game.m_Binds, Slot) : std::string_view();
		const auto *pOther = m_Bindings.Other(*pAction, Slot);
		if(pOther || !Command.empty())
		{
			Pending = {Name, Slot, Peer(pOther), std::string(Command)};
			Editor.m_ConflictShown = true;
		}
		else
			Apply(Slot, "");
	};

	if(Pending.m_Action == Name)
	{
		Editor.m_ConflictShown = true;
		const auto Slot = Pending.m_Slot;
		const auto *pOther = m_Bindings.Other(*pAction, Slot);
		const auto Command = Original(m_Game.m_Binds, Slot);
		if(Pending.m_Command != Command || Pending.m_Peer != Peer(pOther) ||
			(Ui.MouseButtonClicked(0) && !Ui.MouseHovered(&Area)) || Ui.ConsumeHotkey(CUi::HOTKEY_ESCAPE))
		{
			Pending = {};
			return;
		}
		// 原命令可能带有私人消息，只显示命令名，不展示参数。
		char aKey[64], aCaption[256];
		m_Game.m_Binds.GetKeyBindName(Slot.m_Key, Slot.m_Mask, aKey, sizeof(aKey));
		std::string Source(Command.substr(0, Command.find_first_of(" ;\t")));
		if(pOther)
		{
			if(!Source.empty())
				Source += " + ";
			Source += pOther->m_Id;
		}
		str_format(aCaption, sizeof(aCaption), Chinese ? "%s 已用于 %s" : "%s used by %s", aKey, Source.c_str());
		Label(Ui, Left, aCaption, TEXTALIGN_ML, 12.f);
		CUIRect Ok, Cancel;
		Right.VSplitRight(Right.w * 0.38f, &Ok, &Cancel);
		Ok.VSplitRight(4.f, &Ok, nullptr);
		const char *pConfirm = pOther ? (Chinese ? "替换绑定" : "Replace") : (Chinese ? "临时接管" : "Override");
		if(Button(Ui, Buttons.m_Confirm, Ok, pConfirm, true))
		{
			Apply(Slot, Fingerprint(m_Platform.Catalog(), *pAction, Command));
			Pending = {};
		}
		if(Button(Ui, Buttons.m_Cancel, Cancel, Chinese ? "取消" : "Cancel", false))
			Pending = {};
		return;
	}

	const auto Slot = pAction->m_Slot.m_Key || !ManualCommand(m_Game.m_Binds, *pAction) ? pAction->m_Slot : pAction->m_Manual;
	const bool Conflict = BindingConflict(Mod, Index);
	if(Buttons.m_ErrorUntil > time_get())
		Label(Ui, Left, Chinese ? "更改失败，请检查冲突或存储" : "Check conflicts or storage", TEXTALIGN_ML, 12.f);
	else if(Conflict)
	{
		if(Button(Ui, Buttons.m_Confirm, Left, Chinese ? "解决键位冲突" : "Resolve conflict", false))
			Review(Slot);
	}
	else
		Label(Ui, Left, Title.c_str());

	auto &Binder = m_Game.m_KeyBinder;
	const bool WasActive = Binder.IsActive();
	const CBindSlot Current(Slot.m_Key, Slot.m_Mask);
	const auto Result = Binder.DoKeyReader(&Buttons.m_Read, &Buttons.m_Clear, &Right, Current, false);
	if(!WasActive && Binder.IsActive())
		Editor.m_Capture = static_cast<int>(Index);
	if(Editor.m_Capture == static_cast<int>(Index))
	{
		Editor.m_CaptureShown = true;
		if(!Binder.IsActive())
			Editor.m_Capture = -1;
	}
	if(!Result.m_Aborted && Result.m_Bind != Current)
		Review({Result.m_Bind.m_Key, Result.m_Bind.m_ModifierMask});
	if(!Slot.m_Key && Editor.m_Capture != static_cast<int>(Index))
	{
		CUIRect Empty;
		Right.VSplitRight(Right.h, &Empty, nullptr);
		Label(Ui, Empty, Chinese ? "点击绑定" : "Set shortcut", TEXTALIGN_MC, 12.f);
	}
}

void CBridge::TextRow(const CUIRect &Row, const SMod &Mod, size_t Index, bool Chinese)
{
	auto &Editor = m_BindingEditor;
	if(Index >= Mod.m_vTexts.size() || Index >= Editor.m_aTexts.size() || !Visible(*m_Game.Ui(), Row))
		return;
	PrepareBindingEditor(Mod);
	auto &Ui = *m_Game.Ui();
	auto &Field = Editor.m_aTexts[Index];
	const auto &[Key, Title] = Mod.m_vTexts[Index];
	const bool Follow = Mod.Allows("network.follow") && (Key == "player" || Key == "follow");
	const bool Current = Follow && m_Follow.m_Owner == Mod.m_Id;
	CUIRect Area, Left, Input, Apply;
	Row.HMargin(std::max(0.f, (Row.h - 23.f) * 0.5f), &Area);
	Area.VSplitLeft(std::min(155.f, Row.w * 0.32f), &Left, &Area);
	Area.VSplitRight(std::min(64.f, Row.w * 0.22f), &Input, &Apply);
	Input.VMargin(5.f, &Input);
	if(!m_Platform.Listening("options.text", Mod.m_Id))
	{
		Label(Ui, Left, Title.c_str());
		Label(Ui, Area, Chinese ? "等待插件就绪" : "Not ready", TEXTALIGN_MR, 12.f);
		return;
	}
	if(!Field.m_Loaded)
	{
		std::string Saved;
		if(!Follow && m_Platform.ReadSetting(Mod.m_Id, Key, Saved))
			FillText(Field.m_Input, Saved);
		else
			Field.m_Input.Clear();
		Field.m_Loaded = true;
	}
	const char *pHint = Chinese ? "留空应用可还原" : "Clear to reset";
	if(Follow)
		pHint = Key == "player" ? (Chinese ? "本服玩家编号" : "Player ID") : (Chinese ? "完整昵称" : "Exact name");
	if(Current && Key == "follow")
	{
		str_format(Field.m_aHint, sizeof(Field.m_aHint), Chinese ? "正在跟随 %s" : "Following %s", m_Follow.m_Target.m_Name.c_str());
		pHint = Field.m_aHint;
	}
	Field.m_Input.SetEmptyText(pHint);
	const bool Feedback = Field.m_pFeedback && time_get() < Field.m_Until;
	Label(Ui, Left, Feedback ? Field.m_pFeedback : Title.c_str(), TEXTALIGN_ML, Feedback ? 12.f : 13.f);
	Ui.DoEditBox(&Field.m_Input, &Input, 13.f);
	if(Field.m_Input.IsActive())
	{
		Editor.m_pEditing = &Field.m_Input;
		Editor.m_EditShown = true;
	}
	const bool Empty = Field.m_Input.IsEmpty() || !str_comp(Field.m_Input.GetString(), "-");
	const char *pLabel = Chinese ? "应用" : "Apply";
	if(Follow)
		pLabel = Current && Empty ? (Chinese ? "停止" : "Stop") : (Chinese ? "跟随" : "Follow");
	if(!Button(Ui, Field.m_Apply, Apply, pLabel, true))
		return;

	// 复制值后才调用脚本。编辑、滚动、切换插件和关闭页面都不会自动提交。
	const std::string Value = Empty ? "-" : Field.m_Input.GetString();
	Field.m_Input.Deactivate();
	const bool Accepted = (!Follow || !Empty || Current) && PlayerText(Mod.m_Id.c_str(), Key.c_str(), Value.c_str());
	const char *pStatus = Chinese ? "未应用" : "Not applied";
	if(Follow)
	{
		if(Accepted)
			pStatus = Empty ? (Chinese ? "已停止" : "Stopped") : (Chinese ? "目标已选" : "Selected");
		else
			pStatus = Chinese ? "请检查目标" : "Check target";
	}
	else if(Accepted)
	{
		std::string Saved;
		const bool Stored = m_Platform.ReadSetting(Mod.m_Id, Key, Saved);
		if(Stored)
			FillText(Field.m_Input, Saved);
		else if(Empty)
			Field.m_Input.Clear();
		Field.m_Loaded = true;
		if(Stored && (Saved == Value || (Empty && Saved.empty())))
			pStatus = Chinese ? "已保存" : "Saved";
		else
			pStatus = Stored && !Empty ? (Chinese ? "请核对实际值" : "Check value") : (Chinese ? "已提交" : "Submitted");
	}
	Field.m_pFeedback = pStatus;
	Field.m_Until = time_get() + 2 * time_freq();
}
}
