-- id=qm.reload-flip
-- name=Qm 装填翻转
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 霰弹枪、激光与榴弹发射时按概率播放一次翻转。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    chance = o.slider("chance", "触发概率 (%)", 100, 0, 100),
    time = o.slider("time", "时长 (ms)", 440, 80, 1200),
    turn = o.choice("turn", "旋转方向", 1, "顺握持方向|反向"),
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
weave.on("session.reset",function() table.clear(states) end)
weave.on("game.death",function(id) states[id] = nil end)
local function style(id,a,i)
    local hit,w = a[i+8],a[i+7]
    local s = states[id]
    if not s or s.w ~= w then states[id] = {hit=hit,w=w} return end
    if w < 2 or w > 4 then return end
    if s.hit ~= hit then
        s.hit = hit
        s.start = if math.random(1,100) <= cfg.chance then time else nil
    end
    if not s.start then return end
    local t = (time-s.start)*1000/cfg.time
    if t >= 1 then s.start = nil return end
    local dir = if (math.cos(a[i+5]) < 0) == (cfg.turn == 1) then 1 else -1
    set(id,"rotation",dir*t*t*(3-2*t)*math.pi*2)
    set(id,"weapon_y",-9*math.sin(math.pi*t))
end
weave.on("render.players",function() each(style) end)
