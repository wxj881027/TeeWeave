-- id=waesta.jump
-- name=Waesta 落地连跳
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住动作键时落地发出一次跳跃，提供静止和水平速度条件。
-- usage=给「按住连跳」绑定空闲键。松开时停止，不替换玩家的跳跃按键。
-- parameters=触发条件、最低横速
-- tags=wc_auto_jump
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.jump|按住连跳

local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发条件", 1, "落地|静止|达到最低速度"),
    minimum = o.slider("minimum", "最低横速", 4, 1, 30),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local held = false
local function release() held = false end
weave.on("control.lost",release)
weave.on("game.binding_lost",release)
weave.on("session.reset",release)
weave.on("game.binding",function(key,down)
    if key == "waesta.jump" then held = down end
end)

local previous
weave.on("control.sample",function(s)
    if not held or s[5] ~= 0 then previous = nil return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] or cfg.mode == 2 and math.abs(a[4]) >= 0.5 or cfg.mode == 3 and math.abs(a[4]) < cfg.minimum then return end
    local x,y = a[2],a[3]+16
    if not weave.map.solid(x-14,y) and not weave.map.solid(x+14,y) then previous = nil return end
    if not previous or s[12] < previous or s[12]-previous >= 5 then previous = s[12] end
    if s[12] == previous then weave.control.jump(true) end
end)
