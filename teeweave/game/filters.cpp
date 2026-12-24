#include "bridge.h"

#include <generated/client_data.h>
#include <generated/protocol.h>
#include <game/client/components/sounds.h>

#include <algorithm>
#include <string_view>

namespace tw
{
void CBridge::RegisterFilters()
{
	m_Platform.Event("render.filters", "", "render.filter", "Choose categories of stock world visuals to skip for this frame.");
	m_Platform.Event("sound.filters", "", "sound.filter", "Choose stock game sound categories to mute until the next frame. No audio data is exposed.");
	m_Platform.Register("render.hide", "string->bool", "render.filter", "During render.filters only: particles, jump, death, explosion, freeze, hammer, muzzle, sparkle, trail, detail, quads, spawn.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->AddFilter(pCall, false));
	}, this);
	m_Platform.Register("sound.mute", "string->bool", "sound.filter", "During sound.filters only: jump, death, hammer, hook, gun, grenade, laser, shotgun, ninja, move, pain, spawn, switch, noammo, pickup, flag.", [](void *pUser, const TwCall *pCall) {
		return TwBool(static_cast<CBridge *>(pUser)->AddFilter(pCall, true));
	}, this);
}

bool CBridge::AddFilter(const TwCall *pCall, bool Sound)
{
	if(m_FilterPhase != (Sound ? 2 : 1) || !pCall->args[0].data || pCall->args[0].size > 16)
		return false;
	constexpr std::string_view s_aKeys[]{
		"particles", "jump", "death", "explosion", "freeze", "hammer", "muzzle", "sparkle", "trail", "detail", "quads", "spawn",
		"jump", "death", "hammer", "hook", "gun", "grenade", "laser", "shotgun", "ninja", "move", "pain", "spawn", "switch", "noammo", "pickup", "flag"};
	static_assert(std::size(s_aKeys) == unsigned(EFilter::COUNT));
	const std::string_view Key(static_cast<const char *>(pCall->args[0].data), pCall->args[0].size);
	const auto *pSplit = s_aKeys + unsigned(EFilter::SOUND_JUMP);
	const auto *pEnd = Sound ? std::end(s_aKeys) : pSplit;
	const auto *pFound = std::find(Sound ? pSplit : s_aKeys, pEnd, Key);
	return pFound != pEnd && m_Filters.Add(pCall->caller, FilterBit(EFilter(pFound - s_aKeys)));
}

void CBridge::PrepareFilters()
{
	m_Suppressed = 0;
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

bool CBridge::Mute(int Channel, int Sound) const
{
	if(!m_Suppressed || (Channel != CSounds::CHN_WORLD && Channel != CSounds::CHN_GLOBAL))
		return false;
	switch(Sound)
	{
	case SOUND_PLAYER_AIRJUMP:
	case SOUND_PLAYER_JUMP: return Skip(EFilter::SOUND_JUMP);
	case SOUND_PLAYER_DIE: return Skip(EFilter::SOUND_DEATH);
	case SOUND_HAMMER_FIRE:
	case SOUND_HAMMER_HIT: return Skip(EFilter::SOUND_HAMMER);
	case SOUND_HOOK_LOOP:
	case SOUND_HOOK_ATTACH_GROUND:
	case SOUND_HOOK_ATTACH_PLAYER:
	case SOUND_HOOK_NOATTACH: return Skip(EFilter::SOUND_HOOK);
	case SOUND_GUN_FIRE: return Skip(EFilter::SOUND_GUN);
	case SOUND_GRENADE_FIRE:
	case SOUND_GRENADE_EXPLODE: return Skip(EFilter::SOUND_GRENADE);
	case SOUND_LASER_FIRE:
	case SOUND_LASER_BOUNCE: return Skip(EFilter::SOUND_LASER);
	case SOUND_SHOTGUN_FIRE: return Skip(EFilter::SOUND_SHOTGUN);
	case SOUND_NINJA_FIRE:
	case SOUND_NINJA_HIT: return Skip(EFilter::SOUND_NINJA);
	case SOUND_BODY_LAND:
	case SOUND_PLAYER_SKID: return Skip(EFilter::SOUND_MOVE);
	case SOUND_PLAYER_PAIN_SHORT:
	case SOUND_PLAYER_PAIN_LONG:
	case SOUND_TEE_CRY: return Skip(EFilter::SOUND_PAIN);
	case SOUND_PLAYER_SPAWN: return Skip(EFilter::SOUND_SPAWN);
	case SOUND_WEAPON_SWITCH: return Skip(EFilter::SOUND_SWITCH);
	case SOUND_WEAPON_NOAMMO: return Skip(EFilter::SOUND_NOAMMO);
	case SOUND_PICKUP_HEALTH:
	case SOUND_PICKUP_ARMOR:
	case SOUND_PICKUP_GRENADE:
	case SOUND_PICKUP_SHOTGUN:
	case SOUND_PICKUP_NINJA:
	case SOUND_WEAPON_SPAWN: return Skip(EFilter::SOUND_PICKUP);
	case SOUND_CTF_DROP:
	case SOUND_CTF_RETURN:
	case SOUND_CTF_GRAB_PL:
	case SOUND_CTF_GRAB_EN:
	case SOUND_CTF_CAPTURE: return Skip(EFilter::SOUND_FLAG);
	default: return false;
	}
}
}
