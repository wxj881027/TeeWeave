-- id=qm.focus
-- name=Qm 专注模式
-- version=1.0.0
-- default=0
-- permissions=render.filter,sound.filter

-- 按类别关闭原版跳跃、死亡、爆炸、冻结、锤击和枪口效果。可独立保留或静音三类游戏音效。
-- 操作 画面和声音可分别授权。默认不静音，不影响其他脚本的绘制。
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
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

if weave.allowed("render.filter") then
    local keys = {"jump","death","explosion","freeze","hammer","muzzle"}
    weave.on("render.filters",function()
        for _,k in ipairs(keys) do if cfg[k]==1 then weave.render.hide(k) end end
    end)
end
if weave.allowed("sound.filter") then
    weave.on("sound.filters",function()
        if cfg.jump_sound==1 then weave.sound.mute("jump") end
        if cfg.death_sound==1 then weave.sound.mute("death") end
        if cfg.hammer_sound==1 then weave.sound.mute("hammer") end
    end)
end
