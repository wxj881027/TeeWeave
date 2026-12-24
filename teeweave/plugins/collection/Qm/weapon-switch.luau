-- id=qm.weapon-switch
-- name=Qm 换枪动画
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 武器切换时滑入并旋转，可调整旋转角度、距离、缓动和时长。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    duration = o.slider("duration", "动画时长 (ms)", 300, 50, 2000),
    slide = o.slider("slide", "滑入距离", 40, 0, 100),
    angle = o.slider("angle", "旋转角度", 360, 0, 1440),
    ease = o.choice("ease", "缓动", 2, "线性|减速|平滑|回弹"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end
local states = {}
local function reset() table.clear(states) end
weave.on("session.reset",reset)
weave.on("game.death",function(id) states[id] = nil end)
local function style(id,a,i)
    local weapon = a[i+7]
    local p = states[id]
    if not p or time - p.seen > 0.25 then states[id]={w=weapon,seen=time} return end
    p.seen = time
    if p.w ~= weapon then p.w,p.at = weapon,time end
    if not p.at then return end
    local t = (time-p.at)*1000/cfg.duration
    if t >= 1 then p.at = nil return end
    local k = 1-t
    if cfg.ease == 2 then k = k^3
    elseif cfg.ease == 3 then k = 1-t*t*(3-2*t)
    elseif cfg.ease == 4 then k = k*k*(2.7*k-1.7) end
    local dir = if math.cos(a[i+5]) < 0 then -1 else 1
    set(id,"weapon_x",-dir*cfg.slide*k)
    set(id,"weapon_y",cfg.slide*k*0.45)
    set(id,"rotation",-dir*math.rad(cfg.angle)*k)
end
weave.on("render.players",function() each(style) end)
