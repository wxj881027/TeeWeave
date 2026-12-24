-- id=arghena.eye-blend
-- name=Arghena 眼神切换
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 表情变化时按闭眼、停留、睁眼三个阶段过渡，不改服务器表情。
-- 操作 读取游戏快照中的眼部表情。在聊天表情图标变化时不触发。
local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 2, "当前控制|本体和分身"),
    duration = o.slider("duration", "过渡时长 (ms)", 180, 40, 1200),
    close = o.slider("close", "闭合阶段 (%)", 38, 5, 85),
    stay = o.slider("stay", "停留阶段 (%)", 16, 0, 80),
    strength = o.slider("strength", "闭眼幅度 (%)", 100, 0, 100),
    blink = o.slider("blink", "眨眼状态幅度 (%)", 60, 0, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local function localTees(fn)
    local c=weave.world.clock()
    if not c[6] then return end
    for conn=0,1 do
        local id=c[4+conn]
        if id>=0 and (cfg.duo==2 or conn==c[6]) then
            local a=weave.world.actor(id)
            if a[1] then fn(a,conn,c) end
        end
    end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local states={}
weave.on("session.reset",function() table.clear(states) end)
weave.on("game.death",function(id) states[id]=nil end)
local function draw(row)
    local id=row[1]
    local now=weave.world.expression(id)
    if now<0 then states[id]=nil return end
    local s=states[id]
    if not s then states[id]={from=now,to=now,active=now,start=-2} return end
    if now~=s.to then
        s.from,s.to,s.start=s.active,now,time
    end
    local u=(time-s.start)*1000/cfg.duration
    if u>=1 then s.active=s.to return end
    local close=cfg.close/100
    local open=math.min(0.95,close+cfg.stay/100)
    local p=math.clamp(math.min(u/close,(1-u)/(1-open)),0,1)
    s.active=u<(close+open)*0.5 and s.from or s.to
    local peak=(s.from==5 or s.to==5) and cfg.blink or cfg.strength
    weave.render.set(id,"emote",s.active)
    weave.render.set(id,"eyes",1-0.0092*peak*p*p*(3-2*p))
end
weave.on("render.players",function() localTees(draw) end)
