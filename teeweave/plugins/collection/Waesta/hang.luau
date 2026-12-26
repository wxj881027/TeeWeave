-- id=waesta.hang
-- name=Waesta 挂钩悬停
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=按住动作键记录高度。下落时向上方可钩墙面出钩，上升到目标高度时松钩。可选固定挂住。
-- usage=给「按住悬停」绑定空闲键。玩家手动按钩时让出控制。只在上方可钩时生效。
-- parameters=模式、最大角度、高度容差、下落阈值
-- tags=wc_hook_hang
-- permissions=game.input,game.control,game.bind
-- required=game.input,game.control,game.bind
-- actions=waesta.hang|按住悬停

local o = weave.options
local cfg = {
    mode = o.choice("mode", "模式", 1, "垂直悬停|寻找近墙悬停|一直挂住"),
    range = o.slider("range", "最大角度", 48, 0, 85),
    zone = o.slider("zone", "高度容差", 12, 2, 48),
    speed = o.slider("speed", "下落阈值", 2, 0, 12),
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
    if key == "waesta.hang" then held = down end
end)

local target,owner,anchor
weave.on("control.sample",function(s)
    local id = weave.game.local_id()
    if not held or s[6] ~= 0 then owner,anchor = nil,nil return end
    local a = weave.world.actor(id)
    if not a[1] then owner = nil return end
    if owner ~= id then owner,target,anchor = id,a[3],nil end
    if cfg.mode ~= 3 and (a[3] < target-cfg.zone or a[3] < target+cfg.zone and a[5] < cfg.speed and not anchor) then
        anchor = nil
        return
    end
    if a[11] == -1 then anchor = nil return end
    if not anchor or a[11] == 0 then
        local length = math.clamp(weave.world.tuning()[2],0,8192)
        local best = math.huge
        anchor = nil
        for j = -6,6 do
            if cfg.mode == 1 and j ~= 0 then continue end
            local t = math.rad(cfg.range)*j/6
            local dx,dy = math.sin(t),-math.cos(t)
            local hit = weave.map.trace(a[2],a[3],a[2]+dx*length,a[3]+dy*length,1)
            if hit[1] ~= 1 or hit[6] ~= 0 then continue end
            local score = (hit[2]-a[2])^2+(hit[3]-a[3])^2+math.abs(j)*500
            if score < best then best,anchor = score,{dx*400,dy*400} end
        end
    end
    if anchor then
        if a[11] == 0 or a[11] == 4 then weave.control.aim(anchor[1],anchor[2]) end
        weave.control.hook(true)
    end
end)
