#include "bridge.h"

#include <generated/client_data.h>
#include <generated/protocol.h>
#include <game/client/components/sounds.h>
#include <game/client/gameclient.h>

#include <algorithm>
#include <string_view>

namespace tw
{
namespace
{
EFilter Lookup(const TwCall *pCall, bool Sound)
{
	if(!pCall->args[0].data || pCall->args[0].size > 16)
		return EFilter::COUNT;
	constexpr std::string_view s_aKeys[]{
		"particles", "jump", "death", "explosion", "freeze", "hammer", "muzzle", "sparkle", "trail", "detail", "quads", "spawn",
		"jump", "death", "hammer", "hook", "gun", "grenade", "laser", "shotgun", "ninja", "move", "pain", "spawn", "switch", "noammo", "pickup", "flag",
		"map", "other_hook", "other_hammer", "other_airjump"};
	static_assert(std::size(s_aKeys) == unsigned(EFilter::COUNT));
	const std::string_view Key(static_cast<const char *>(pCall->args[0].data), pCall->args[0].size);
	const auto *pSplit = s_aKeys + unsigned(EFilter::SOUND_JUMP);
	const auto *pEnd = Sound ? std::end(s_aKeys) : pSplit;
	const auto *pFound = std::find(Sound ? pSplit : s_aKeys, pEnd, Key);
	return pFound == pEnd ? EFilter::COUNT : EFilter(pFound - s_aKeys);
}
}

void CBridge::RegisterFilters()
{
	m_Platform.Event("render.filters", "", "render.filter", "Choose categories of stock world visuals to skip for this frame.");
	m_Platform.Event("sound.filters", "", "sound.filter", "Choose stock game sound categories to mute until the next frame. No audio data is exposed.");
	m_Platform.Register("render.hide", "string->bool", "render.filter", "During render.filters only: particles, jump, death, explosion, freeze, hammer, muzzle, sparkle, trail, detail, quads, spawn.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->AddFilter(pCall, false));
	}, this);
	m_Platform.Register("render.range", "string,number,number->bool", "render.filter", "During render.filters, restrict stock draw candidates for players, items, particles or buffered tiles. Mode 0 = radius in world units (32..32768), 1 = viewport fraction (0.1..1). Projection, simulation and other mods are unchanged.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(Self.m_FilterPhase != 1 || !p[0].data || p[0].size > 16)
			return TwBool(false);
		constexpr std::string_view s_aNames[] = {"players", "items", "particles", "tiles"};
		static_assert(std::size(s_aNames) == unsigned(ERange::COUNT));
		const std::string_view Key(static_cast<const char *>(p[0].data), p[0].size);
		const auto *pName = std::find(std::begin(s_aNames), std::end(s_aNames), Key);
		if(pName == std::end(s_aNames))
			return TwBool(false);
		CRenderRange Range;
		const double Value = p[2].number;
		if(p[1].number == 0. && Value >= 32. && Value <= 32768.)
			Range.m_Radius = float(Value);
		else if(p[1].number == 1. && Value >= .1 && Value <= 1.)
			Range.m_Fraction = float(Value);
		else
			return TwBool(false);
		Self.m_ChangingRange = true;
		return TwBool(Self.m_aRangeRequests[pName - s_aNames].Set(pCall->caller, Range));
	}, this);
	m_Platform.Register("sound.mute", "string->bool", "sound.filter", "During sound.filters only: jump, death, hammer, hook, gun, grenade, laser, shotgun, ninja, move, pain, spawn, switch, noammo, pickup, flag, map, other_hook, other_hammer, other_airjump.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->AddFilter(pCall, true));
	}, this);
	m_Platform.Register("sound.gain", "string,number->bool", "sound.filter", "During sound.filters only, reduce a stock sound category from jump through flag to a gain of 0..1. Conflicting levels keep the original. Mute wins.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto Kind = Lookup(pCall, true);
		const double Gain = pCall->args[1].number;
		if(Self.m_FilterPhase != 2 || Kind >= EFilter::SOUND_MAP || !(Gain >= 0. && Gain <= 1.))
			return TwBool(false);
		Self.m_ChangingVolume = true;
		return TwBool(Self.m_aVolumes[unsigned(Kind) - unsigned(EFilter::SOUND_JUMP)].Set(pCall->caller, static_cast<float>(Gain)));
	}, this);
}

bool CBridge::AddFilter(const TwCall *pCall, bool Sound)
{
	if(m_FilterPhase != (Sound ? 2 : 1))
		return false;
	const EFilter Filter = Lookup(pCall, Sound);
	return Filter != EFilter::COUNT && m_Filters.Add(pCall->caller, FilterBit(Filter));
}

void CBridge::PrepareFilters()
{
	m_Suppressed = 0;
	if(m_ChangingRange)
	{
		m_ChangingRange = false;
		m_aRanges = {};
		for(auto &Request : m_aRangeRequests)
			Request.Clear();
	}
	if(m_ChangingVolume)
	{
		m_ChangingVolume = false;
		m_aAttenuation.fill(0.f);
		for(auto &Volume : m_aVolumes)
			Volume.Clear();
	}
	if(!InWorld())
		return;
	m_Filters.Clear();
	if(m_Platform.Listening("render.filters"))
	{
		m_FilterPhase = 1;
		m_Platform.Emit("render.filters", {}, &m_Context);
	}
	if(m_Platform.Listening("sound.filters"))
	{
		m_FilterPhase = 2;
		m_Platform.Emit("sound.filters", {}, &m_Context);
	}
	m_FilterPhase = 0;
	m_Suppressed = m_Filters.Resolve(m_Platform);
	if(m_ChangingRange)
		for(size_t i = 0; i < m_aRanges.size(); ++i)
			m_aRanges[i] = m_aRangeRequests[i].Resolve(m_Platform, CRenderRange{});
	if(m_ChangingVolume)
		for(size_t i = 0; i < SOUND_GROUPS; ++i)
			m_aAttenuation[i] = 1.f - m_aVolumes[i].Resolve(m_Platform, 1.f);
}

bool CBridge::SkipParticle(int Sprite) const
{
	if(!m_Suppressed)
		return false;
	if(Skip(EFilter::PARTICLES))
		return true;
	switch(Sprite)
	{
	case SPRITE_PART_AIRJUMP: return Skip(EFilter::JUMP);
	case SPRITE_PART_SNOWFLAKE: return Skip(EFilter::FREEZE);
	case SPRITE_PART_HIT01: return Skip(EFilter::HAMMER);
	case SPRITE_PART_SPARKLE: return Skip(EFilter::SPARKLE);
	case SPRITE_PART_SHELL: return Skip(EFilter::SPAWN);
	case SPRITE_PART_BALL: return Skip(EFilter::TRAIL);
	default: return false;
	}
}

namespace
{
EFilter SoundGroup(int Sound)
{
	switch(Sound)
	{
	case SOUND_PLAYER_AIRJUMP:
	case SOUND_PLAYER_JUMP: return EFilter::SOUND_JUMP;
	case SOUND_PLAYER_DIE: return EFilter::SOUND_DEATH;
	case SOUND_HAMMER_FIRE:
	case SOUND_HAMMER_HIT: return EFilter::SOUND_HAMMER;
	case SOUND_HOOK_LOOP:
	case SOUND_HOOK_ATTACH_GROUND:
	case SOUND_HOOK_ATTACH_PLAYER:
	case SOUND_HOOK_NOATTACH: return EFilter::SOUND_HOOK;
	case SOUND_GUN_FIRE: return EFilter::SOUND_GUN;
	case SOUND_GRENADE_FIRE:
	case SOUND_GRENADE_EXPLODE: return EFilter::SOUND_GRENADE;
	case SOUND_LASER_FIRE:
	case SOUND_LASER_BOUNCE: return EFilter::SOUND_LASER;
	case SOUND_SHOTGUN_FIRE: return EFilter::SOUND_SHOTGUN;
	case SOUND_NINJA_FIRE:
	case SOUND_NINJA_HIT: return EFilter::SOUND_NINJA;
	case SOUND_BODY_LAND:
	case SOUND_PLAYER_SKID: return EFilter::SOUND_MOVE;
	case SOUND_PLAYER_PAIN_SHORT:
	case SOUND_PLAYER_PAIN_LONG:
	case SOUND_TEE_CRY: return EFilter::SOUND_PAIN;
	case SOUND_PLAYER_SPAWN: return EFilter::SOUND_SPAWN;
	case SOUND_WEAPON_SWITCH: return EFilter::SOUND_SWITCH;
	case SOUND_WEAPON_NOAMMO: return EFilter::SOUND_NOAMMO;
	case SOUND_PICKUP_HEALTH:
	case SOUND_PICKUP_ARMOR:
	case SOUND_PICKUP_GRENADE:
	case SOUND_PICKUP_SHOTGUN:
	case SOUND_PICKUP_NINJA:
	case SOUND_WEAPON_SPAWN: return EFilter::SOUND_PICKUP;
	case SOUND_CTF_DROP:
	case SOUND_CTF_RETURN:
	case SOUND_CTF_GRAB_PL:
	case SOUND_CTF_GRAB_EN:
	case SOUND_CTF_CAPTURE: return EFilter::SOUND_FLAG;
	default: return EFilter::COUNT;
	}
}
}

float CBridge::SoundGain(int Channel, int Sound) const
{
	if((!m_Suppressed && !m_ChangingVolume) || (Channel != CSounds::CHN_WORLD && Channel != CSounds::CHN_GLOBAL))
		return 1.f;
	const auto Group = SoundGroup(Sound);
	if(Group >= EFilter::SOUND_MAP)
		return 1.f;
	return Skip(Group) ? 0.f : 1.f - m_aAttenuation[unsigned(Group) - unsigned(EFilter::SOUND_JUMP)];
}

SLocalSounds CBridge::LocalSounds() const
{
	SLocalSounds Local;
	if(!Skip(EFilter::OTHER_HAMMER) && !Skip(EFilter::OTHER_HOOK))
		return Local;
	// 处理事件时新角色表尚未收集完毕，直接比较本体和分身的两次原始快照。
	for(int Conn = 0; Conn < NUM_DUMMIES; ++Conn)
	{
		const int Id = m_Game.m_aLocalIds[Conn];
		if(Id < 0 || Id >= MAX_CLIENTS)
			continue;
		auto *pClient = m_Game.Client();
		const auto *pNow = static_cast<const CNetObj_Character *>(pClient->SnapFindItem(IClient::SNAP_CURRENT, NETOBJTYPE_CHARACTER, Id));
		const auto *pPrev = static_cast<const CNetObj_Character *>(pClient->SnapFindItem(IClient::SNAP_PREV, NETOBJTYPE_CHARACTER, Id));
		if(!pNow || !pPrev)
			continue;
		Local.m_Attached |= pNow->m_HookState == HOOK_GRABBED && pPrev->m_HookState != HOOK_GRABBED;
		if(pNow->m_Weapon == WEAPON_HAMMER && pNow->m_AttackTick != pPrev->m_AttackTick)
			Local.m_aHits[Conn] = {true, float(pNow->m_X), float(pNow->m_Y)};
	}
	return Local;
}

bool CBridge::MuteWorld(const SLocalSounds &Local, int Sound, vec2 Pos) const
{
	if((Sound == SOUND_HAMMER_FIRE || Sound == SOUND_HAMMER_HIT) && Skip(EFilter::OTHER_HAMMER))
		return !Local.NearHammer(Pos.x, Pos.y);
	if((Sound == SOUND_HOOK_ATTACH_GROUND || Sound == SOUND_HOOK_ATTACH_PLAYER) && Skip(EFilter::OTHER_HOOK))
		return !Local.m_Attached;
	return false;
}

bool CBridge::MuteJump(int Id) const
{
	return Skip(EFilter::OTHER_AIRJUMP) && Id != m_Game.m_aLocalIds[0] && Id != m_Game.m_aLocalIds[1];
}
}
