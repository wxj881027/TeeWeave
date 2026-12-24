-- id=qm.mute
-- name=Qm 分组静音
-- version=1.0.0
-- default=0
-- permissions=sound.filter

-- 按游戏音效类型静音。聊天、界面、地图环境音及回放记录保持原样。
-- 操作 默认只静音手枪开火。对所有玩家的此类声音生效，不读取音频。
local o = weave.options
local cfg = {
    gun = o.choice("gun", "手枪", 1, "静音|保留"),
    shotgun = o.choice("shotgun", "霰弹枪", 2, "静音|保留"),
    hammer = o.choice("hammer", "锤子", 2, "静音|保留"),
    grenade = o.choice("grenade", "榴弹", 2, "静音|保留"),
    laser = o.choice("laser", "激光", 2, "静音|保留"),
    ninja = o.choice("ninja", "忍者", 2, "静音|保留"),
    switch = o.choice("switch", "切换武器", 2, "静音|保留"),
    noammo = o.choice("noammo", "空弹", 2, "静音|保留"),
    hook = o.choice("hook", "钩索", 2, "静音|保留"),
    move = o.choice("move", "落地与打滑", 2, "静音|保留"),
    jump = o.choice("jump", "跳跃", 2, "静音|保留"),
    pain = o.choice("pain", "受伤", 2, "静音|保留"),
    death = o.choice("death", "死亡", 2, "静音|保留"),
    spawn = o.choice("spawn", "复活", 2, "静音|保留"),
    pickup = o.choice("pickup", "拾取与刷新", 2, "静音|保留"),
    flag = o.choice("flag", "夺旗", 2, "静音|保留"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("sound.filter") then print("等待授权 sound.filter") return end

weave.on("sound.filters",function()
    for key,value in pairs(cfg) do
        if value==1 then weave.sound.mute(key) end
    end
end)
