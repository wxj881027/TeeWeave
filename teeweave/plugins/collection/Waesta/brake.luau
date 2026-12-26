-- id=waesta.brake
-- name=Waesta 急停与反甩
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住动作键并松开方向时，根据地面和空中加速度反向制动。可切换到只处理高速横向甩出的模式。
-- usage=给「按住急停」绑定空闲键。没有物理改写，实际制动受地图调参和外力影响。
-- parameters=控制方式、高速阈值、停止阈值 (百分之一)、高速时收钩
-- tags=wc_fast_stop
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.brake|按住急停

local o = weave.options
local cfg = {
    mode = o.choice("mode", "控制方式", 1, "急停|高速制动|高速归零"),
    threshold = o.slider("threshold", "高速阈值", 15, 4, 75),
    limit = o.slider("limit", "停止阈值 (百分之一)", 55, 5, 400),
    hook = o.choice("hook", "高速时收钩", 2, "开|关"),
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
    if key == "waesta.brake" then held = down end
end)

weave.on("control.sample",function(s)
    if not held or s[2] ~= 0 or s[3] ~= 0 then return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local speed = math.abs(a[4])
    if cfg.mode ~= 1 and speed < cfg.threshold then return end
    if cfg.hook == 1 and speed >= cfg.threshold and s[6] == 1 then weave.control.hook(false) end
    local ground = weave.map.solid(a[2]-14,a[3]+16) or weave.map.solid(a[2]+14,a[3]+16)
    local tuning = weave.world.physics()
    local accel = tuning[if ground then 9 else 12]
    if not accel or speed < math.max(cfg.limit/100,accel*0.7) then return end
    weave.control.move(if cfg.mode == 3 then 0 elseif a[4] > 0 then -1 else 1)
end)
