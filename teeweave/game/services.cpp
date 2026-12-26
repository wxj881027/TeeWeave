#include "bridge.h"

#include <base/str.h>
#include <base/time.h>

#include <engine/keys.h>
#include <engine/shared/config.h>
#include <engine/shared/snapshot.h>
#include <engine/sound.h>

#include <game/client/gameclient.h>

#include <algorithm>
#include <cstring>
#include <string_view>

namespace tw
{
TwValue CBridge::Values(std::initializer_list<double> Data)
{
	std::copy(Data.begin(), Data.end(), m_aResult.begin());
	return TwNumbers(m_aResult.data(), Data.size());
}

CBridge::SSetting *CBridge::FindSetting(const TwValue &Key)
{
	if(!Key.data || Key.size > 64)
		return nullptr;
	const std::string_view Name(static_cast<const char *>(Key.data), Key.size);
	for(auto &Setting : m_aSettings)
		if(Name == Setting.m_pName)
			return &Setting;
	return nullptr;
}

void CBridge::RegisterGame()
{
	m_Platform.Event("session.reset", "", "", "Disconnect or client reset. Drop references to players and maps.");
	m_Platform.Event("frame", "number", "", "Animation delta seconds, including playback speed. Not a drawing event.");
	m_Platform.Event("tick", "number,bool", "", "Accepted snapshot tick and whether dummy control switched.");
	m_Platform.Event("game.input", "number,bool,string", "game.input", "Game key code, pressed and name; no text fields or repeated keys.");
	m_Platform.Event("game.binding", "string,bool", "game.bind", "A declared action owned by this mod. Name, down. Repeated keydown events are suppressed.");
	m_Platform.Event("game.binding_lost", "", "game.bind", "Clear held actions on blur or when gameplay input stops.");
	m_Platform.Event("game.action", "string,bool", "game.input", "Name and press/release from a player binding such as bind f8 \"+tw_action example.toggle\".");
	m_Platform.Event("chat.message", "number,string", "", "Accepted public player chat: player ID and text, including repeats.");
	m_Platform.Event("chat.team", "number,string", "chat.team", "Accepted team chat: player ID and text.");
	m_Platform.Event("chat.whisper", "number,string", "chat.whisper", "Accepted private chat: player ID and text.");

	m_Platform.Register("audio.levels", "->numbers", "audio.output", "Last requested game mix peaks (left, right, 0..1). Arms the next mix; no microphone or other apps.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const vec2 Peaks = Self.m_Game.Sound()->ReadOutputPeaks();
		return Self.Values({Peaks.x, Peaks.y});
	}, this);
	m_Platform.Register("audio.samples", "->numbers", "audio.samples", "Request next game mix window. Returns sample rate, sequence, then up to 512 left/right pairs (-1..1), or empty until available.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto Count = Self.m_Game.Sound()->ReadOutputSamples(Self.m_aResult.data(), unsigned(Self.m_aResult.size()));
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("game.local_id", "->number", "", "ID of the controlled player, or -1.", [](void *pUser, const TwCall *) {
		const auto &Self = *static_cast<CBridge *>(pUser);
		return TwNumber(Self.InWorld() ? Self.m_Game.m_Snap.m_LocalClientId : -1);
	}, this);
	m_Platform.Register("game.connection", "->number", "", "Active connection: 0 main, 1 dummy, -1 offline.", [](void *pUser, const TwCall *) {
		return TwNumber(static_cast<CBridge *>(pUser)->InWorld() ? g_Config.m_ClDummy : -1);
	}, this);
	m_Platform.Register("game.snapshot", "number->numbers", "", "0 main or 1 dummy -> tick, local id, then visible characters: id, x, y, vx, vy, weapon, hook state, hook x, hook y. Raw snapshot, no prediction. Empty if disconnected.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number, NUM_DUMMIES))
			return Self.Values({});
		const int Conn = int(pCall->args[0].number);
		const auto *pClient = Self.m_Game.Client();
		if(Conn == IClient::CONN_DUMMY && !pClient->DummyConnected())
			return Self.Values({});
		const CSnapshot *pSnap = pClient->ConnectionSnapshot(Conn);
		if(!pSnap)
			return Self.Values({});
		// 直接访问指定连接的已验证快照，不切换控制角色。副连接可能处在另一片可见区域。
		auto &aValues = Self.m_aResult;
		aValues[0] = pClient->GameTick(Conn);
		aValues[1] = -1;
		size_t Count = 2;
		bool aSeen[MAX_CLIENTS]{};
		for(int i = 0; i < pSnap->NumItems(); ++i)
		{
			const auto *pItem = pSnap->GetItem(i);
			const int Id = pItem->Id();
			if(Id < 0 || Id >= MAX_CLIENTS)
				continue;
			if(pItem->InternalType() == NETOBJTYPE_PLAYERINFO && pSnap->GetItemSize(i) >= int(sizeof(CNetObj_PlayerInfo)))
			{
				const auto *pInfo = reinterpret_cast<const CNetObj_PlayerInfo *>(pItem->Data());
				if(pInfo->m_Local)
					aValues[1] = Id;
			}
			if(pItem->InternalType() != NETOBJTYPE_CHARACTER || aSeen[Id] || pSnap->GetItemSize(i) < int(sizeof(CNetObj_Character)))
				continue;
			aSeen[Id] = true;
			const auto *pCharacter = reinterpret_cast<const CNetObj_Character *>(pItem->Data());
			aValues[Count++] = Id;
			aValues[Count++] = pCharacter->m_X;
			aValues[Count++] = pCharacter->m_Y;
			aValues[Count++] = pCharacter->m_VelX / 256.;
			aValues[Count++] = pCharacter->m_VelY / 256.;
			aValues[Count++] = pCharacter->m_Weapon;
			aValues[Count++] = pCharacter->m_HookState;
			aValues[Count++] = pCharacter->m_HookX;
			aValues[Count++] = pCharacter->m_HookY;
		}
		return TwNumbers(aValues.data(), Count);
	}, this);
	m_Platform.Register("game.players", "->numbers", "", "Player IDs in server score order, including spectators.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		size_t Count = 0;
		if(Self.InWorld())
			for(const auto *pInfo : Self.m_Game.m_Snap.m_apInfoByScore)
				if(pInfo)
					Self.m_aResult[Count++] = pInfo->m_ClientId;
		return TwNumbers(Self.m_aResult.data(), Count);
	}, this);
	m_Platform.Register("game.name", "number->string", "", "Display name by player ID, empty if absent.", [](void *pUser, const TwCall *pCall) {
		const auto &Self = *static_cast<CBridge *>(pUser);
		const double Id = pCall->args[0].number;
		if(!Self.InWorld() || !Index(Id, MAX_CLIENTS) || !Self.m_Game.m_Snap.m_apPlayerInfos[static_cast<int>(Id)])
			return TwString("");
		return TwString(Self.m_Game.m_aClients[static_cast<int>(Id)].m_aName);
	}, this);
	m_Platform.Register("game.player", "number->numbers", "", "ID -> render x,y, velocity x,y per tick, team, score, latency, active, freeze end, freeze start, snapshot x,y, extended data (1/0). Empty if absent.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return Self.Values({});
		const int Id = static_cast<int>(pCall->args[0].number);
		const auto *pInfo = Self.m_Game.m_Snap.m_apPlayerInfos[Id];
		if(!pInfo)
			return Self.Values({});
		const auto &Character = Self.m_Game.m_Snap.m_aCharacters[Id];
		const auto &Data = Self.m_Game.m_aClients[Id];
		const bool Active = Character.m_Active;
		const bool Extended = Active && Character.m_HasExtendedData;
		return Self.Values({
			Active ? Data.m_RenderPos.x : 0., Active ? Data.m_RenderPos.y : 0.,
			Active ? Character.m_Cur.m_VelX / 256. : 0., Active ? Character.m_Cur.m_VelY / 256. : 0.,
			double(pInfo->m_Team), double(pInfo->m_Score), double(pInfo->m_Latency), Active ? 1. : 0.,
			Extended ? Character.m_ExtendedData.m_FreezeEnd : 0., Extended ? Character.m_ExtendedData.m_FreezeStart : 0.,
			Active ? Character.m_Cur.m_X : 0., Active ? Character.m_Cur.m_Y : 0., Extended ? 1. : 0.});
	}, this);
	m_Platform.Register("game.anchor", "number->numbers", "", "Player ID -> world x,y above rendered nameplate, use during world.after_names.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return Self.Values({});
		const int Id = static_cast<int>(pCall->args[0].number);
		const auto &Data = Self.m_Game.m_aClients[Id];
		if(!Self.m_Game.m_Snap.m_aCharacters[Id].m_Active && !Data.m_SpecCharPresent)
			return Self.Values({});
		const auto Position = Self.m_Game.m_Snap.m_aCharacters[Id].m_Active ? Data.m_RenderPos : Data.m_SpecChar;
		return Self.Values({Position.x, Position.y - Self.m_Game.m_NamePlates.AnchorOffset(Id)});
	}, this);
	m_Platform.Register("game.prediction", "number->numbers", "", "Player ID -> predicted position x,y, velocity x,y and prediction tick. Empty when not predicted.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Index(pCall->args[0].number, MAX_CLIENTS))
			return Self.Values({});
		const int Id = static_cast<int>(pCall->args[0].number);
		const auto &Player = Self.m_Game.m_aClients[Id];
		if(!Self.m_Game.m_Snap.m_aCharacters[Id].m_Active || !Player.m_IsPredicted)
			return Self.Values({});
		const auto &Core = Player.m_Predicted;
		return Self.Values({Core.m_Pos.x, Core.m_Pos.y, Core.m_Vel.x, Core.m_Vel.y, double(Self.m_Game.Client()->PredGameTick(g_Config.m_ClDummy))});
	}, this);
	m_Platform.Register("game.controls", "->numbers", "", "Current gameplay inputs: direction, jump, hook, fire, aim x,y. Empty outside active gameplay.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.Playing())
			return Self.Values({});
		const auto &Controls = Self.m_Game.m_Controls;
		const auto &Input = Controls.m_aInputData[g_Config.m_ClDummy];
		const auto Aim = Controls.m_aMousePos[g_Config.m_ClDummy];
		return Self.Values({double(Input.m_Direction), double(Input.m_Jump), double(Input.m_Hook), double(Input.m_Fire & 1), Aim.x, Aim.y});
	}, this);
	m_Platform.Register("game.key_down", "string->bool", "game.input", "Check a DDNet key by name while gameplay owns input.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Arg = pCall->args[0];
		char aKey[64];
		if(!Self.Playing() || !Arg.data || Arg.size == 0 || Arg.size >= sizeof(aKey))
			return TwBool(false);
		std::memcpy(aKey, Arg.data, Arg.size);
		aKey[Arg.size] = '\0';
		const int Key = Self.m_Game.Input()->FindKeyByName(aKey);
		return TwBool(Key > KEY_FIRST && Key < KEY_LAST && Self.m_Game.Input()->KeyIsPressed(Key));
	}, this);
	m_Platform.Register("game.weapon", "number->bool", "game.weapon", "Request a weapon 1..5, using the selected connection.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Weapon = pCall->args[0].number;
		if(!Self.Playing() || !Self.m_Game.m_Snap.m_pLocalCharacter || !Index(Weapon - 1, 5))
			return TwBool(false);
		Self.m_Game.m_Controls.m_aInputData[g_Config.m_ClDummy].m_WantedWeapon = static_cast<int>(Weapon);
		return TwBool(true);
	}, this);
	m_Platform.Register("chat.send", "string->bool", "chat.send", "Send one plain public message; no slash commands, limited to one per second.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Arg = pCall->args[0];
		char aMessage[MAX_CHAT_LENGTH];
		if(!Self.Playing() || !Arg.data || Arg.size == 0 || Arg.size >= sizeof(aMessage))
			return TwBool(false);
		std::memcpy(aMessage, Arg.data, Arg.size);
		aMessage[Arg.size] = '\0';
		if(!str_utf8_check(aMessage) || std::strlen(aMessage) != Arg.size || std::strpbrk(aMessage, "\r\n"))
			return TwBool(false);
		const char *pText = str_utf8_skip_whitespaces(aMessage);
		return TwBool(*pText && *pText != '/' && Self.SendAction(g_Config.m_ClDummy, pText));
	}, this);

	m_Platform.Register("config.get", "string->number", "", "Read a supported visual cl_* setting.", [](void *pUser, const TwCall *pCall) {
		const auto *pSetting = static_cast<CBridge *>(pUser)->FindSetting(pCall->args[0]);
		return pSetting ? TwNumber(*pSetting->m_pTarget) : TwError("unsupported setting");
	}, this);
	m_Platform.Register("config.overlay", "string,number->bool", "config.overlay", "Override a visual setting while rendering. Player edits take priority.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		auto *pSetting = Self.FindSetting(pCall->args[0]);
		const double Value = pCall->args[1].number;
		if(!pSetting || !pCall->caller || !Index(Value - pSetting->m_Min, pSetting->m_Max - pSetting->m_Min + 1))
			return TwBool(false);
		if(!pSetting->m_Owner.empty() && pSetting->m_Owner != pCall->caller && Self.m_Platform.Active(pSetting->m_Owner.c_str()))
			return TwBool(false);
		if(pSetting->m_Owner.empty() || pSetting->m_Owner != pCall->caller)
		{
			pSetting->m_Owner = pCall->caller;
			pSetting->m_PlayerValue = *pSetting->m_pTarget;
			pSetting->m_PlayerChanged = false;
		}
		if(pSetting->m_PlayerChanged)
			return TwBool(false);
		pSetting->m_Value = static_cast<int>(Value);
		return TwBool(true);
	}, this);
	m_Platform.Register("config.release", "string->bool", "config.overlay", "Release your visual override.", [](void *pUser, const TwCall *pCall) {
		auto *pSetting = static_cast<CBridge *>(pUser)->FindSetting(pCall->args[0]);
		if(!pSetting || !pCall->caller || pSetting->m_Owner != pCall->caller)
			return TwBool(false);
		pSetting->m_Owner.clear();
		return TwBool(true);
	}, this);
}
}
