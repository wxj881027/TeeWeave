-- id=rushie.gun-volume
-- name=Rushie 武器音量
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=单独调低开火和命中音量，保留界面和聊天提示。
-- usage=100% 使用原版音量，不会打开已在原版关闭的声音。多个插件申请不同音量时保留原值，静音优先。
-- parameters=手枪音量 (%)、榴弹与爆炸 (%)、霰弹枪 (%)、激光与反弹 (%)、锤子与命中 (%)、忍者 (%)
-- tags=rc_snd_gun_fire_volume
-- permissions=sound.filter
-- required=sound.filter

local o = weave.options
local cfg = {
    gun = o.slider("gun", "手枪音量 (%)", 50, 0, 100),
    grenade = o.slider("grenade", "榴弹与爆炸 (%)", 100, 0, 100),
    shotgun = o.slider("shotgun", "霰弹枪 (%)", 100, 0, 100),
    laser = o.slider("laser", "激光与反弹 (%)", 100, 0, 100),
    hammer = o.slider("hammer", "锤子与命中 (%)", 100, 0, 100),
    ninja = o.slider("ninja", "忍者 (%)", 100, 0, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("sound.filter") then print("等待授权 sound.filter") return end

weave.on("sound.filters", function()
    for key, value in pairs(cfg) do
        if value < 100 then weave.sound.gain(key, value / 100) end
    end
end)
