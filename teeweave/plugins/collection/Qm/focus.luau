-- id=qm.focus
-- name=Qm 画面和音效过滤
-- version=2.0.0
-- default=0
-- category=画面与声音
-- description=分别隐藏跳跃、冻结、锤击等原版特效，按类别静音武器、角色和地图音效。
-- usage=画面和声音分别授权。默认隐藏列出的特效，声音默认保留。只想关枪声时，授权声音并将手枪切到静音。停用后恢复原版。
-- parameters=空中跳跃、死亡粒子、爆炸粒子、冻结雪花、锤击粒子、枪口闪光、跳跃音效、死亡音效、锤击音效、手枪、霰弹枪、榴弹、激光、忍者、切换武器、空弹、钩索、落地与打滑、受伤、复活、拾取与刷新、夺旗、地图环境音
-- tags=qm_focus_mode cl_snd_mute_weapon 专注模式 分组静音 qm.mute
-- permissions=render.filter,sound.filter
-- groups=jump|画面特效,jump_sound|角色音效,gun|武器和道具,hook|钩索和环境
-- needs=jump|render.filter,death|render.filter,explosion|render.filter,freeze|render.filter,hammer|render.filter,muzzle|render.filter,jump_sound|sound.filter,death_sound|sound.filter,hammer_sound|sound.filter,gun|sound.filter,shotgun|sound.filter,grenade|sound.filter,laser|sound.filter,ninja|sound.filter,switch|sound.filter,noammo|sound.filter,hook|sound.filter,move|sound.filter,pain|sound.filter,spawn|sound.filter,pickup|sound.filter,flag|sound.filter,map|sound.filter
-- conflicts=qm.mute
-- imports=qm.mute|gun|gun,qm.mute|shotgun|shotgun,qm.mute|hammer|hammer_sound,qm.mute|grenade|grenade,qm.mute|laser|laser,qm.mute|ninja|ninja,qm.mute|switch|switch,qm.mute|noammo|noammo,qm.mute|hook|hook,qm.mute|move|move,qm.mute|jump|jump_sound,qm.mute|pain|pain,qm.mute|death|death_sound,qm.mute|spawn|spawn,qm.mute|pickup|pickup,qm.mute|flag|flag,qm.mute|map|map

local o = weave.options
local cfg = {
    jump = o.choice("jump", "空中跳跃", 1, "隐藏|保留"),
    death = o.choice("death", "死亡粒子", 1, "隐藏|保留"),
    explosion = o.choice("explosion", "爆炸粒子", 1, "隐藏|保留"),
    freeze = o.choice("freeze", "冻结雪花", 1, "隐藏|保留"),
    hammer = o.choice("hammer", "锤击粒子", 1, "隐藏|保留"),
    muzzle = o.choice("muzzle", "枪口闪光", 1, "隐藏|保留"),
    jump_sound = o.choice("jump_sound", "跳跃音效", 2, "静音|保留"),
    death_sound = o.choice("death_sound", "死亡音效", 2, "静音|保留"),
    hammer_sound = o.choice("hammer_sound", "锤击音效", 2, "静音|保留"),
    gun = o.choice("gun", "手枪", 2, "静音|保留"),
    shotgun = o.choice("shotgun", "霰弹枪", 2, "静音|保留"),
    grenade = o.choice("grenade", "榴弹", 2, "静音|保留"),
    laser = o.choice("laser", "激光", 2, "静音|保留"),
    ninja = o.choice("ninja", "忍者", 2, "静音|保留"),
    switch = o.choice("switch", "切换武器", 2, "静音|保留"),
    noammo = o.choice("noammo", "空弹", 2, "静音|保留"),
    hook = o.choice("hook", "钩索", 2, "静音|保留"),
    move = o.choice("move", "落地与打滑", 2, "静音|保留"),
    pain = o.choice("pain", "受伤", 2, "静音|保留"),
    spawn = o.choice("spawn", "复活", 2, "静音|保留"),
    pickup = o.choice("pickup", "拾取与刷新", 2, "静音|保留"),
    flag = o.choice("flag", "夺旗", 2, "静音|保留"),
    map = o.choice("map", "地图环境音", 2, "静音|保留"),
}
weave.on("options.changed", function(key, value)
    cfg[key] = value
end)

if weave.allowed("render.filter") then
    local keys = {"jump","death","explosion","freeze","hammer","muzzle"}
    weave.on("render.filters",function()
        for _,k in ipairs(keys) do if cfg[k]==1 then weave.render.hide(k) end end
    end)
end
if weave.allowed("sound.filter") then
    local sounds = {
        jump_sound = "jump", death_sound = "death", hammer_sound = "hammer",
        gun = "gun", shotgun = "shotgun", grenade = "grenade", laser = "laser",
        ninja = "ninja", switch = "switch", noammo = "noammo", hook = "hook",
        move = "move", pain = "pain", spawn = "spawn", pickup = "pickup",
        flag = "flag", map = "map",
    }
    weave.on("sound.filters", function()
        for key, sound in pairs(sounds) do
            if cfg[key] == 1 then weave.sound.mute(sound) end
        end
    end)
end
