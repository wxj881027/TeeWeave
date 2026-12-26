#include "bridge.h"

#include <base/time.h>
#include <engine/serverbrowser.h>
#include <engine/shared/config.h>
#include <game/client/gameclient.h>

#include <algorithm>
#include <cstring>

namespace tw
{
// 只保存本轮四个游戏动作最近的按下时刻，不收集原始按键，也不在绑定处理栈内调用插件。
void CBridge::ControlPress(int Index)
{
	if(Index < 0 || Index >= 4 || !m_Running || !m_Platform.Listening("control.presses") ||
		!Playing() || !m_Game.m_Snap.m_pLocalCharacter || m_Game.m_Snap.m_SpecInfo.m_Active)
		return;
	const int Conn = g_Config.m_ClDummy;
	if(m_Presses[0] != Conn)
		m_Presses = {double(Conn), -1., -1., -1., -1., 0.};
	m_Presses[1 + Index] = time_get() * 1000.0 / time_freq();
	if(Index <= 1)
		m_Presses[5] = Index == 0 ? -1. : 1.;
}

int CBridge::Controls(int *pData, int Size)
{
	if(m_Practice.Active() && (!m_Platform.Active(m_Practice.Owner()) || !m_Practice.Valid(m_Game)))
	{
		StopPractice();
		Size = sizeof(CNetObj_PlayerInput);
		std::memcpy(pData, &m_Game.m_Controls.m_aInputData[g_Config.m_ClDummy], Size);
	}
	const int Conn = g_Config.m_ClDummy;
	auto &Changes = m_Changes[Conn];
	auto &Fire = m_aFire[Conn];
	bool Press = false;
	m_Partner = {};
	m_Hammer = false;
	const bool Restore = Changes != std::array<int, 6>{};
	const bool WantsSample = m_Running && m_Platform.Listening("control.sample");
	const bool Focused = (WantsSample || m_Presses[0] >= 0) && Playing() &&
		m_Game.m_Snap.m_pLocalCharacter && !m_Game.m_Snap.m_SpecInfo.m_Active;
	if(m_Presses[0] >= 0)
	{
		const auto Presses = m_Presses;
		m_Presses[0] = -1.;
		if(Focused && Presses[0] == Conn && m_Platform.Listening("control.presses"))
			m_Platform.Emit("control.presses", {TwNumbers(Presses.data(), Presses.size())}, &m_Context);
	}
	const bool Sample = WantsSample && Focused;
	if(!Sample && !Restore && !m_Practice.Active() && Fire.Empty())
		return Size;

	// DDNet 已完成按键采集、分身复制与次帧瞄准。只改发往本次输入历史的副本。
	const auto &Controls = m_Game.m_Controls;
	const auto &Raw = Controls.m_aInputData[Conn];
	auto Out = Raw;
	if(Sample)
	{
		SControl Frame;
		m_pControl = &Frame;
		// 使用独立数组，脚本回调里读取其他服务也不会覆盖下一个订阅者的数据。
		const double aSample[]{
			double(Conn), double(Controls.m_aInputDirectionLeft[Conn]), double(Controls.m_aInputDirectionRight[Conn]),
			double(Raw.m_Direction), double(Raw.m_Jump), double(Raw.m_Hook), double(Raw.m_Fire & 1),
			double(Raw.m_TargetX), double(Raw.m_TargetY), double(Raw.m_WantedWeapon),
			time_get() * 1000.0 / time_freq(), double(m_Game.Client()->PredGameTick(Conn))};
		m_Platform.Emit("control.sample", {TwNumbers(aSample, std::size(aSample))}, &m_Context);
		m_pControl = nullptr;
		Out.m_Direction = Frame.m_Direction.Resolve(m_Platform, Raw.m_Direction);
		Out.m_Jump = Frame.m_Jump.Resolve(m_Platform, Raw.m_Jump);
		Out.m_Hook = Frame.m_Hook.Resolve(m_Platform, Raw.m_Hook);
		Out.m_WantedWeapon = Frame.m_Weapon.Resolve(m_Platform, Raw.m_WantedWeapon);
		const auto Aim = Frame.m_Aim.Resolve(m_Platform, {Raw.m_TargetX, Raw.m_TargetY});
		Out.m_TargetX = Aim[0];
		Out.m_TargetY = Aim[1];
		m_Hammer = Frame.m_Hammer.Resolve(m_Platform, false) && m_Game.Client()->DummyConnected();
		Press = Frame.m_Fire.Resolve(m_Platform, false);
		if(m_Game.Client()->DummyConnected() && !m_Hammer && !m_Practice.Active() &&
			!g_Config.m_ClDummyControl && !g_Config.m_ClDummyCopyMoves && !g_Config.m_ClDummyHammer)
		{
			m_Partner.m_Direction = Frame.m_PartnerDirection.Resolve(m_Platform, -2);
			m_Partner.m_Jump = Frame.m_PartnerJump.Resolve(m_Platform, -1);
			m_Partner.m_Hook = Frame.m_PartnerHook.Resolve(m_Platform, -1);
			m_Partner.m_Fire = Frame.m_PartnerFire.Resolve(m_Platform, false);
			m_Partner.m_Aim = Frame.m_PartnerAim.Resolve(m_Platform, {});
		}
	}

	if(m_Practice.Active())
	{
		m_Practice.Process(m_Game, Out, Playing(), m_Hammer);
		m_Hammer = false;
	}
	// 方向、跳跃、钩、选枪变化需要立即提交，单纯的瞄准更新沿用原有发包频率。
	const std::array<int, 6> Next{Out.m_Direction - Raw.m_Direction, Out.m_Jump - Raw.m_Jump, Out.m_Hook - Raw.m_Hook,
		Out.m_WantedWeapon - Raw.m_WantedWeapon, int(Out.m_TargetX != Raw.m_TargetX), int(Out.m_TargetY != Raw.m_TargetY)};
	const bool Changed = Fire.Apply(Out.m_Fire, Press && !m_Practice.Active(), INPUT_STATE_MASK) || Changes != Next;
	Changes = Next;
	if(!Changed && !Size)
		return 0;
	std::memcpy(pData, &Out, sizeof(Out));
	return sizeof(Out);
}

int CBridge::PartnerInput(int *pData, int Size, bool Hammer)
{
	const int Conn = !g_Config.m_ClDummy;
	auto &Fire = m_aFire[Conn];
	auto &Changes = m_Changes[Conn];
	if(Fire.Empty() && m_Partner == SPartner{} && Changes == std::array<int, 6>{})
		return Size;
	const auto &Raw = Hammer ? m_Game.m_HammerInput : m_Game.m_DummyInput;
	auto Out = Raw;
	if(!Hammer)
	{
		if(m_Partner.m_Direction != -2)
			Out.m_Direction = m_Partner.m_Direction;
		if(m_Partner.m_Jump != -1)
			Out.m_Jump = m_Partner.m_Jump;
		if(m_Partner.m_Hook != -1)
			Out.m_Hook = m_Partner.m_Hook;
		if(m_Partner.m_Aim[0] || m_Partner.m_Aim[1])
		{
			Out.m_TargetX = m_Partner.m_Aim[0];
			Out.m_TargetY = m_Partner.m_Aim[1];
		}
	}
	const std::array<int, 6> Next{Out.m_Direction - Raw.m_Direction, Out.m_Jump - Raw.m_Jump, Out.m_Hook - Raw.m_Hook,
		0, int(Out.m_TargetX != Raw.m_TargetX), int(Out.m_TargetY != Raw.m_TargetY)};
	const bool Changed = Fire.Apply(Out.m_Fire, !Hammer && m_Partner.m_Fire, INPUT_STATE_MASK) || Changes != Next;
	Changes = Next;
	if(!Changed && !Size)
		return 0;
	std::memcpy(pData, &Out, sizeof(Out));
	return sizeof(Out);
}

void CBridge::DummyDisconnected()
{
	m_Presses[0] = -1.;
	m_Partner = {};
	m_aFire[1] = {};
	m_aProfile[1] = {};
	m_Changes[1] = {};
	m_Hammer = false;
	m_Swap.Clear();
}

vec2 CBridge::MouseDelta(vec2 Delta) const
{
	// 鼠标事件不直接调用脚本。每帧更新倍率，失焦、换手或停用后使用原始增量。
	if(m_PointerConnection != g_Config.m_ClDummy || !Playing() || !m_Game.m_Snap.m_pLocalCharacter || m_Game.m_Snap.m_SpecInfo.m_Active)
		return Delta;
	const auto Value = m_Pointer.Resolve(m_Platform, {1., 1.});
	return Delta * vec2(float(Value[0]), float(Value[1]));
}

void CBridge::LimitPointer(vec2 &Pos) const
{
	if(m_PointerConnection != g_Config.m_ClDummy)
		return;
	const auto Bounds = m_PointerBounds.Resolve(m_Platform, {0., 0.});
	if(Bounds[0] <= 0 || !Playing() || !m_Game.m_Snap.m_pLocalCharacter || m_Game.m_Snap.m_SpecInfo.m_Active)
		return;
	Pos.x = std::clamp(Pos.x, -float(Bounds[0]), float(Bounds[0]));
	Pos.y = std::clamp(Pos.y, -float(Bounds[1]), float(Bounds[1]));
}

void CBridge::Focus()
{
	m_PointerConnection = -1;
	if(m_Platform.Listening("control.pointer") && Playing() && m_Game.m_Snap.m_pLocalCharacter && !m_Game.m_Snap.m_SpecInfo.m_Active)
	{
		m_Pointer.Clear();
		m_PointerBounds.Clear();
		m_PointerConnection = g_Config.m_ClDummy;
		m_PreparingPointer = true;
		m_Platform.Emit("control.pointer", {TwNumber(m_PointerConnection)}, &m_Context);
		m_PreparingPointer = false;
	}
	if(m_Presses[0] >= 0 && (m_Presses[0] != g_Config.m_ClDummy || !Playing() || !m_Game.m_Snap.m_pLocalCharacter || m_Game.m_Snap.m_SpecInfo.m_Active))
		m_Presses[0] = -1.;
	if(!m_Platform.Listening("control.lost"))
	{
		m_HadFocus = false;
		return;
	}
	const bool Focused = Playing() && m_Game.m_Snap.m_pLocalCharacter && !m_Game.m_Snap.m_SpecInfo.m_Active;
	if(!Focused && m_HadFocus)
		m_Platform.Emit("control.lost", {}, &m_Context);
	m_HadFocus = Focused;
}

void CBridge::FinishControls()
{
	RefreshProfiles();
	SubmitActions();
	if(!m_Practice.Active() && m_Swap.Resolve(m_Platform, false) && Playing() && m_Game.Client()->DummyConnected() &&
		m_Game.m_aLocalIds[!g_Config.m_ClDummy] >= 0 && m_Game.m_Snap.m_LocalClientId == m_Game.m_aLocalIds[g_Config.m_ClDummy])
		g_Config.m_ClDummy ^= 1;
	m_Swap.Clear();
}

bool CBridge::BlockKill()
{
	if(m_Practice.Active())
	{
		m_Platform.EmitTo(m_Practice.Owner(), "practice.kill", {}, &m_Context);
		return true;
	}
	if(!m_Running || !m_HasMap || !m_Platform.Listening("control.kill") ||
		m_Game.Client()->State() != IClient::STATE_ONLINE || m_pKill)
		return false;
	CRequest<bool> Block;
	m_pKill = &Block;
	m_Platform.Emit("control.kill", {TwNumber(g_Config.m_ClDummy), TwBool(g_Config.m_ClDummyCopyMoves != 0),
		TwNumber(time_get() * 1000.0 / time_freq())}, &m_Context);
	m_pKill = nullptr;
	return Block.Resolve(m_Platform, false);
}

void CBridge::Death(int Victim, int Killer, int Weapon)
{
	if(InWorld() && Victim >= 0 && Victim < MAX_CLIENTS && m_Platform.Listening("game.death"))
		m_Platform.Emit("game.death", {TwNumber(Victim), TwNumber(Killer), TwNumber(Weapon)}, &m_Context);
}

void CBridge::RegisterControls()
{
	m_Platform.Event("control.pointer", "number", "game.pointer", "Active connection, once per frame during play. Only relative gameplay mouse motion is affected.");
	m_Platform.Register("control.sensitivity", "number,number->bool", "game.pointer", "Request X/Y scale (0.05..8) during control.pointer. Conflicting requests leave both axes unchanged.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto X = pCall->args[0].number;
		const auto Y = pCall->args[1].number;
		return TwBool(Self.m_PreparingPointer && X >= .05 && X <= 8 && Y >= .05 && Y <= 8 && Self.m_Pointer.Set(pCall->caller, {X, Y}));
	}, this);
	m_Platform.Register("control.limit", "number,number,bool->bool", "game.pointer", "During control.pointer, clamp the gameplay mouse to fractions (0.1..1) of the visible width and height. True uses the smaller side for both axes. Mouse motion only.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_PreparingPointer || !(p[0].number >= .1 && p[0].number <= 1 && p[1].number >= .1 && p[1].number <= 1))
			return TwBool(false);
		auto *pGraphics = Self.m_Game.Graphics();
		float Width, Height;
		pGraphics->CalcScreenParams(pGraphics->ScreenAspect(), 1.f, &Width, &Height);
		if(p[2].number != 0)
			Width = Height = std::min(Width, Height);
		return TwBool(Self.m_PointerBounds.Set(pCall->caller, {Width * .5 * p[0].number, Height * .5 * p[1].number}));
	}, this);
	m_Platform.Register("game.cursor_world", "->numbers", "game.input", "During world drawing, map the displayed crosshair to the current world including camera zoom, pan and tilt. Empty outside active play.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_Drawing || Self.m_ScreenDraw || Self.m_Panel.m_pOwner || !Self.Playing() ||
			!Self.m_Game.m_Snap.m_pLocalCharacter || Self.m_Game.m_Snap.m_SpecInfo.m_Active)
			return Self.Values({});
		const auto Target = Self.m_Game.m_Controls.m_aTargetPos[g_Config.m_ClDummy];
		const auto &Camera = Self.m_Game.m_Camera;
		const vec2 Origin = Self.m_WorldBasis == vec4(1.f, 0.f, 0.f, 1.f) ? Self.m_OriginalCenter : Camera.m_Center;
		const auto Pos = Camera.m_Center + (Target - Origin) * Self.m_CursorWorldScale * Camera.m_Zoom;
		return Self.Values({Pos.x, Pos.y});
	}, this);
	m_Platform.Register("game.hook_line", "number->bool", "game.input", "Whether the original hook collision guide is held on main (0) or dummy (1) in gameplay.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Conn = pCall->args[0].number;
		return TwBool(Self.Playing() && Index(Conn, NUM_DUMMIES) && Self.m_Game.m_aLocalIds[int(Conn)] >= 0 &&
			Self.m_Game.m_Controls.m_aShowHookColl[int(Conn)] != 0);
	}, this);
	m_Platform.Register("game.aim_world", "->numbers", "game.input", "Current active gameplay cursor in world coordinates, empty in menus or while spectating.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.Playing() || !Self.m_Game.m_Snap.m_pLocalCharacter || Self.m_Game.m_Snap.m_SpecInfo.m_Active)
			return Self.Values({});
		const auto Target = Self.m_Game.m_Controls.m_aTargetPos[g_Config.m_ClDummy];
		return Self.Values({Target.x, Target.y});
	}, this);
	m_Platform.Event("control.presses", "numbers", "game.input", "Before the next input sample with new gameplay presses: connection, last left, right, jump and hook press times (monotonic ms or -1), last direction pressed (-1, 0, 1). No raw keys.");
	m_Platform.Event("control.sample", "numbers", "game.input", "Active play only: connection, left, right, direction, jump, hook, fire held, aim x/y, wanted weapon (1-5, 0 none), monotonic ms, predicted tick. Changes affect only this input.");
	m_Platform.Event("control.lost", "", "game.input", "Active play ended or a text field, console or menu took input. Clear held actions.");
	m_Platform.Event("control.kill", "number,bool,number", "game.guard", "A kill command: connection, copy moves, monotonic ms. Can cancel this command only.");
	m_Platform.Event("game.death", "number,number,number", "", "Server kill event: victim ID, killer ID (-1 for team wipe), weapon.");
	m_Platform.Register("game.map_name", "->string", "", "Map title announced by the current server. No filesystem paths.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwString(Self.InWorld() && Self.m_Game.Client()->State() == IClient::STATE_ONLINE ? Self.m_Game.Client()->ServerInfo().m_aMap : "");
	}, this);
	m_Platform.Register("game.mode", "->string", "", "Current public game type or an empty string.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwString(Self.InWorld() ? Self.m_Game.Client()->ServerInfo().m_aGameType : "");
	}, this);
	m_Platform.Register("game.race", "->numbers", "", "Race start tick (-1 if unknown), elapsed seconds, spectating, copy moves flag, tick speed. Empty outside a game.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		auto &Game = Self.m_Game;
		if(!Self.InWorld())
			return Self.Values({});
		return Self.Values({double(Game.LastRaceTick()), double(Game.CurrentRaceTime()), double(Game.m_Snap.m_SpecInfo.m_Active),
			double(g_Config.m_ClDummyCopyMoves), double(Game.Client()->GameTickSpeed())});
	}, this);
	m_Platform.Register("world.weapons", "number->number", "", "Character inventory mask: hammer 1, gun 2, shotgun 4, grenade 8, laser 16, ninja 32. -1 if unknown.", [](void *pUser, const TwCall *pCall) {
		const auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		if(!Self.InWorld() || !Index(Id, MAX_CLIENTS))
			return TwNumber(-1);
		const auto &Snap = Self.m_Game.m_Snap.m_aCharacters[int(Id)];
		if(!Snap.m_Active || !Snap.m_HasExtendedData)
			return TwNumber(-1);
		return TwNumber((unsigned(Snap.m_ExtendedData.m_Flags) / CHARACTERFLAG_WEAPON_HAMMER) & 63U);
	}, this);
	m_Platform.Register("control.move", "number->bool", "game.control", "During control.sample only: -1 left, 0 stop, 1 right. Conflicting changes use the player's input.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pControl;
		const double Dir = pCall->args[0].number;
		return TwBool(pFrame && Index(Dir + 1, 3) && pFrame->m_Direction.Set(pCall->caller, int(Dir)));
	}, this);
	m_Platform.Register("control.aim", "number,number->bool", "game.control", "During control.sample only: set nonzero target x/y within +/-4096, rounded to integers.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pControl;
		const double X = pCall->args[0].number, Y = pCall->args[1].number;
		if(!pFrame || !Fits(X, 4096) || !Fits(Y, 4096))
			return TwBool(false);
		const std::array<int, 2> Aim{int(std::round(X)), int(std::round(Y))};
		return TwBool((Aim[0] || Aim[1]) && pFrame->m_Aim.Set(pCall->caller, Aim));
	}, this);
	m_Platform.Register("control.jump", "bool->bool", "game.control", "During control.sample only: change jump held state.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pControl;
		return TwBool(pFrame && pFrame->m_Jump.Set(pCall->caller, pCall->args[0].number != 0.));
	}, this);
	m_Platform.Register("control.hook", "bool->bool", "game.control", "During control.sample only: change hook held state.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pControl;
		return TwBool(pFrame && pFrame->m_Hook.Set(pCall->caller, pCall->args[0].number != 0.));
	}, this);
	m_Platform.Register("control.weapon", "number->bool", "game.weapon", "During control.sample only: request weapon 1-5 without changing the player's held choice.", [](void *pUser, const TwCall *pCall) {
		auto *pFrame = static_cast<CBridge *>(pUser)->m_pControl;
		const double Id = pCall->args[0].number;
		return TwBool(pFrame && Index(Id - 1, 5) && pFrame->m_Weapon.Set(pCall->caller, int(Id)));
	}, this);
	m_Platform.Register("control.fire", "->bool", "game.fire", "During control.sample add a fire press on the active tee. Repeat to hold. Does not suppress manual fire. Inactive in local practice.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwBool(Self.m_pControl && !Self.m_Practice.Active() && Self.m_pControl->m_Fire.Set(pCall->caller, true));
	}, this);
	m_Platform.Register("control.partner", "number,number,number,bool,number,number->bool", "game.partner", "During control.sample set the other connection: direction (-2 unchanged), jump and hook (-1 unchanged), add fire, aim x/y (0,0 unchanged). Original dummy controls, hammer and local practice take priority.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		auto *pFrame = Self.m_pControl;
		const auto *p = pCall->args;
		if(!pFrame || !Self.m_Game.Client()->DummyConnected() || Self.m_Practice.Active() ||
			g_Config.m_ClDummyControl || g_Config.m_ClDummyCopyMoves || g_Config.m_ClDummyHammer ||
			!Index(p[0].number + 2, 4) || !Index(p[1].number + 1, 3) || !Index(p[2].number + 1, 3) ||
			!Fits(p[4].number, 4096) || !Fits(p[5].number, 4096))
			return TwBool(false);
		bool Ok = true;
		if(p[0].number != -2)
			Ok &= pFrame->m_PartnerDirection.Set(pCall->caller, int(p[0].number));
		if(p[1].number != -1)
			Ok &= pFrame->m_PartnerJump.Set(pCall->caller, int(p[1].number));
		if(p[2].number != -1)
			Ok &= pFrame->m_PartnerHook.Set(pCall->caller, int(p[2].number));
		if(p[3].number != 0.)
			Ok &= pFrame->m_PartnerFire.Set(pCall->caller, true);
		const std::array<int, 2> Aim{int(std::round(p[4].number)), int(std::round(p[5].number))};
		if(Aim[0] || Aim[1])
			Ok &= pFrame->m_PartnerAim.Set(pCall->caller, Aim);
		return TwBool(Ok);
	}, this);
	m_Platform.Register("control.hammer", "->bool", "game.dummy", "During control.sample only: request the usual DDNet dummy hammer for this sample. No binding or config changes.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwBool(Self.m_pControl && Self.m_Game.Client()->DummyConnected() && Self.m_pControl->m_Hammer.Set(pCall->caller, true));
	}, this);
	m_Platform.Register("control.swap", "->bool", "game.dummy", "Request one switch to the other connected tee after the frame. No switching while UI owns input.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwBool(Self.Playing() && Self.m_Game.Client()->DummyConnected() && Self.m_Swap.Set(pCall->caller, true));
	}, this);
	m_Platform.Register("control.cancel_kill", "->bool", "game.guard", "During control.kill only: cancel a kill command. Cannot trigger a kill.", [](void *pUser, const TwCall *pCall) {
		auto *pBlock = static_cast<CBridge *>(pUser)->m_pKill;
		return TwBool(pBlock && pBlock->Set(pCall->caller, true));
	}, this);
}
}
