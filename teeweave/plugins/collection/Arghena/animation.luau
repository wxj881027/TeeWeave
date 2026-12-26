-- id=arghena.animation
-- name=Arghena 转向、眼神和弹簧动画
-- version=2.0.0
-- default=0
-- category=外观
-- description=让身体贴图按瞄准或移动方向转身，表情切换时先闭眼再睁开。可开启移动时的弹簧形变。
-- usage=转向可选本体、分身和其他玩家，眼神跟随快照里的表情。弹簧效果只作用于受控角色，与 Qm 的果冻形变二选一。
-- parameters=开启贴图转向、本体、分身、其他角色、方向来源、开启眼神切换、生效角色、过渡时长 (ms)、闭合阶段 (%)、停留阶段 (%)、闭眼幅度 (%)、眨眼状态幅度 (%)、开启弹簧角色、形变幅度 (%)、弹簧强度 (%)、回正阻尼 (%)
-- tags=dummy_skin_rotate_with_direction tc_local_eye_anim tc_jelly_tee_elasticity 角色贴图转向 眼神切换 弹簧角色 arghena.mirror arghena.eye-blend arghena.spring
-- permissions=render.style
-- required=render.style
-- groups=mirror_on|贴图转向,eyes_on|眼神切换,spring_on|弹簧角色
-- conflicts=arghena.mirror,arghena.eye-blend,arghena.spring
-- imports=arghena.mirror|main|mirror_main,arghena.mirror|dummy|mirror_dummy,arghena.mirror|others|mirror_others,arghena.mirror|source|mirror_source,arghena.eye-blend|duo|eyes_duo,arghena.eye-blend|duration|eyes_duration,arghena.eye-blend|close|eyes_close,arghena.eye-blend|stay|eyes_stay,arghena.eye-blend|strength|eyes_strength,arghena.eye-blend|blink|eyes_blink,arghena.spring|strength|spring_strength,arghena.spring|spring|spring_spring,arghena.spring|recover|spring_recover

local o = weave.options
local cfg = {
    mirror_on = o.choice("mirror_on", "开启贴图转向", 1, "开|关"),
    mirror_main = o.choice("mirror_main", "本体", 1, "开|关"),
    mirror_dummy = o.choice("mirror_dummy", "分身", 1, "开|关"),
    mirror_others = o.choice("mirror_others", "其他角色", 2, "开|关"),
    mirror_source = o.choice("mirror_source", "方向来源", 1, "瞄准|移动"),
    eyes_on = o.choice("eyes_on", "开启眼神切换", 1, "开|关"),
    eyes_duo = o.choice("eyes_duo", "生效角色", 2, "当前控制|本体和分身"),
    eyes_duration = o.slider("eyes_duration", "过渡时长 (ms)", 180, 40, 1200),
    eyes_close = o.slider("eyes_close", "闭合阶段 (%)", 38, 5, 85),
    eyes_stay = o.slider("eyes_stay", "停留阶段 (%)", 16, 0, 80),
    eyes_strength = o.slider("eyes_strength", "闭眼幅度 (%)", 100, 0, 100),
    eyes_blink = o.slider("eyes_blink", "眨眼状态幅度 (%)", 60, 0, 100),
    spring_on = o.choice("spring_on", "开启弹簧角色", 2, "开|关"),
    spring_strength = o.slider("spring_strength", "形变幅度 (%)", 100, 0, 250),
    spring_spring = o.slider("spring_spring", "弹簧强度 (%)", 100, 10, 300),
    spring_recover = o.slider("spring_recover", "回正阻尼 (%)", 100, 10, 300),
}
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local mirror, eyes, spring = {}, {}, {}
local groups = {mirror = mirror, eyes = eyes, spring = spring}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)


local last, states = {}, {}
local prev, speed, offset, dt, subject
local time = 0
local function reset()
    prev, speed, offset, dt, subject = nil, 0, 0, 0, nil
end
reset()
weave.on("frame", function(delta)
    dt = math.clamp(delta, 0, 0.08)
    time += math.max(0, delta)
end)
weave.on("options.changed", function(key)
    if key == "mirror_on" then table.clear(last) end
    if key == "eyes_on" then table.clear(states) end
    if key == "spring_on" then reset() end
end)
weave.on("game.death", function(id) last[id], states[id] = nil, nil end)
weave.on("session.reset", function() table.clear(last) table.clear(states) reset() end)
local function bounce(a, i)
    if subject ~= a[i] then reset() subject = a[i] end
    local target = math.clamp((math.abs(a[i+3])-math.abs(a[i+4]))*0.004,-0.18,0.12)
    if prev and math.abs(prev - a[i+4]) > 4 then speed += math.clamp((prev-a[i+4])*0.36,-6,6) end
    prev = a[i+4]
    local n = math.max(1,math.ceil(dt*180))
    local h = dt/n
    for _ = 1,n do
        local acceleration = (target-offset)*spring.spring*3.4-speed*spring.recover*0.18
        speed += acceleration*h
        offset = math.clamp(offset+speed*h,-0.42,0.6)
    end
    local dist = math.clamp(offset*spring.strength/100,-0.42,0.6)
    if math.abs(dist) > 0.001 then
        weave.render.set(subject,"scale_x",1+dist)
        weave.render.set(subject,"scale_y",1/(1+dist))
    end
end
local function expression(id)
    local now=weave.world.expression(id)
    if now<0 then states[id]=nil return end
    local s=states[id]
    if not s then states[id]={from=now,to=now,active=now,start=-2} return end
    if now~=s.to then
        s.from,s.to,s.start=s.active,now,time
    end
    local u=(time-s.start)*1000/eyes.duration
    if u>=1 then s.active=s.to return end
    local close=eyes.close/100
    local open=math.min(0.95,close+eyes.stay/100)
    local p=math.clamp(math.min(u/close,(1-u)/(1-open)),0,1)
    s.active=u<(close+open)*0.5 and s.from or s.to
    local peak=(s.from==5 or s.to==5) and eyes.blink or eyes.strength
    weave.render.set(id,"emote",s.active)
    weave.render.set(id,"eyes",1-0.0092*peak*p*p*(3-2*p))
end
local function draw(a, i, clock, me)
    local id = a[i]
    if eyes.on == 1 and (id == me or (eyes.duo == 2 and (id == clock[4] or id == clock[5]))) then expression(id) end
    if spring.on == 1 and id == me then bounce(a, i) end
    if mirror.on ~= 1 then return end
    local enabled=if id==clock[4] then mirror.main elseif id==clock[5] then mirror.dummy else mirror.others
    if enabled==2 then last[id]=nil return end
    local x=math.cos(a[i+5])
    if mirror.source==2 then
        x=a[i+6]
    elseif id==me then
        local s=weave.game.controls()
        if s[5] then x=s[5] end
    end
    if math.abs(x)>0.001 then last[id]=x<0 end
    if last[id] then weave.render.set(id,"flip_body",1) end
end
weave.on("render.players", function()
    if mirror.on ~= 1 and spring.on ~= 1 and eyes.on ~= 1 then return end
    local c = weave.world.clock()
    local me = weave.game.local_id()
    local all = mirror.on == 1 and mirror.others == 1
    local actors = if all then weave.world.actors() else weave.world.actor(me)
    local seen = false
    for i = 1, #actors, 18 do
        if actors[i] == me then seen = true end
        draw(actors, i, c, me)
    end
    if not seen then reset() end
    if not all and c[6] and c[5 - c[6]] >= 0 then
        local other = weave.world.actor(c[5 - c[6]])
        if other[1] then draw(other, 1, c, me) end
    end
end)
