-- id=qm.jelly
-- name=Qm 果冻角色
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 起跳、落地和撞墙时依照速度变化短暂拉伸或压扁角色，保留接触点附近的弹性回摆。
-- 操作 和 Arghena 弹簧角色二选一，两者同时改同一个缩放值时客户端保留原比例。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    strength = o.slider("strength", "变形强度 (%)", 50, 0, 100),
    duration = o.slider("duration", "弹性持续 (ms)", 300, 60, 1200),
    wiggle = o.slider("wiggle", "回弹次数", 2, 1, 4),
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
weave.on("session.reset", function() table.clear(states) end)
weave.on("game.death", function(id) states[id] = nil end)
local function style(id,a,i)
    local p = states[id]
    local vx,vy = a[i+3],a[i+4]
    if not p or time-p.seen > 0.25 then p = {vx=vx,vy=vy} states[id] = p end
    local impact = if math.abs(p.vy-vy) > 4 then (if p.vy > 2 then 1 else -1)*math.abs(p.vy-vy) else -math.abs(vx-p.vx)
    if math.abs(impact) > 4 then p.start,p.power = time,math.clamp(impact/36,-0.5,0.5) end
    p.vx,p.vy,p.seen = vx,vy,time
    if not p.start then return end
    local t = (time-p.start)*1000/cfg.duration
    if t >= 1 then p.start = nil return end
    local f = p.power*math.cos(t*math.pi*cfg.wiggle)*(1-t)^2*cfg.strength/100
    if math.abs(f) > 0.001 then set(id,"scale_x",1+f) set(id,"scale_y",1/(1+f)) end
end
weave.on("render.players",function() each(style) end)
