-- id=rushie.angles
-- name=Rushie 45 度瞄准
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按下指定动作后将出手方向对齐到最近的角度，保留原鼠标距离。
-- usage=给「对齐瞄准角度」绑定空闲键。只对输入采样生效，光标仍跟随原鼠标。
-- parameters=按键模式、角度间隔
-- tags=rc_toggle_45_degrees
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=rushie.angle|对齐瞄准角度

local o = weave.options
local cfg = {
    mode = o.choice("mode", "按键模式", 1, "按住|开关"),
    step = o.choice("step", "角度间隔", 1, "45°|90°|30°|15°"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local active = false
local steps = {45, 90, 30, 15}
local function reset() active = false end
weave.on("session.reset", reset)
weave.on("control.lost", reset)
weave.on("game.binding_lost", reset)
weave.on("game.binding", function(name, down)
    if name ~= "rushie.angle" then return end
    if cfg.mode == 1 then active = down elseif down then active = not active end
end)
weave.on("control.sample", function(s)
    if not active then return end
    local x, y = s[8], s[9]
    local step = math.rad(steps[cfg.step])
    local a = math.round(math.atan2(y, x) / step) * step
    local dist = math.sqrt(x * x + y * y)
    weave.control.aim(math.cos(a) * dist, math.sin(a) * dist)
end)
