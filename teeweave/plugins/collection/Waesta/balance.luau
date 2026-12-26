-- id=waesta.balance
-- name=Waesta 边缘平衡
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住时在附近寻找平台左右边缘，用水平输入减速并靠近设定的站位偏移。
-- usage=给「按住平衡」绑定空闲键。按下自己的左右键时优先保留手动输入。
-- parameters=目标边缘、向外偏移、容差、搜索格数、提前制动 (%)
-- tags=wc_balance
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.balance|按住平衡

local o = weave.options
local cfg = {
    side = o.choice("side", "目标边缘", 1, "最近|左缘|右缘"),
    offset = o.slider("offset", "向外偏移", 0, -12, 12),
    tolerance = o.slider("tolerance", "容差", 2, 0, 20),
    distance = o.slider("distance", "搜索格数", 4, 1, 16),
    brake = o.slider("brake", "提前制动 (%)", 100, 20, 300),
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
    if key == "waesta.balance" then held = down end
end)

weave.on("control.sample",function(s)
    if not held or s[2] ~= 0 or s[3] ~= 0 then return end
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y = a[2],a[3]+16
    local left = math.floor(x/32)*32
    local target,best
    for i = -cfg.distance,cfg.distance do
        local edge = left+i*32
        local l,r = weave.map.solid(edge-2,y),weave.map.solid(edge+2,y)
        if l == r or (cfg.side == 2 and l) or (cfg.side == 3 and r) then continue end
        local sign = if l then 1 else -1
        local pos = edge+sign*cfg.offset
        local dist = math.abs(x-pos)
        if not best or dist < best then best,target = dist,pos end
    end
    if not target then return end
    local v = a[4]
    local accel = math.max(0.1,weave.world.physics()[9])
    local error = target-x-v*math.abs(v)*cfg.brake/(200*accel)
    weave.control.move(if math.abs(error) <= cfg.tolerance then 0 elseif error > 0 then 1 else -1)
end)
