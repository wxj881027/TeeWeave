-- id=exora.motion
-- name=Exora 起跳、落地和步尘
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=起跳时弹出光环或星火，落地按坠落速度展开冲击环，跑过地面时扬起烟尘。
-- usage=三种动作独立开关。可为不同动作分别选角色、配色和持续时间。轻微落差不触发落地光环，跑动速度和间距决定扬尘频率。
-- parameters=开启起跳特效、角色范围、配色、半径、持续 (ms)、上升高度、不透明度 (%)、二段跳、样式、粒子数、开启落地光环、最低下落速度、开启跑动扬尘、最小速度、间隔距离、每步颗粒数、尘团大小
-- tags=xc_jump_fx xc_land_fx xc_run_dust 起跳星光 落地冲击波 跑动扬尘 exora.jump exora.landing exora.run-dust
-- groups=jump_on|起跳特效,land_on|落地光环,run_on|跑动扬尘
-- conflicts=exora.jump,exora.landing,exora.run-dust
-- imports=exora.jump|scope|jump_scope,exora.jump|color|jump_color,exora.jump|radius|jump_radius,exora.jump|life|jump_life,exora.jump|rise|jump_rise,exora.jump|alpha|jump_alpha,exora.jump|air|jump_air,exora.jump|shape|jump_shape,exora.jump|count|jump_count,exora.landing|scope|land_scope,exora.landing|color|land_color,exora.landing|radius|land_radius,exora.landing|life|land_life,exora.landing|rise|land_rise,exora.landing|alpha|land_alpha,exora.landing|speed|land_speed,exora.run-dust|scope|run_scope,exora.run-dust|color|run_color,exora.run-dust|speed|run_speed,exora.run-dust|spacing|run_spacing,exora.run-dust|life|run_life,exora.run-dust|particles|run_particles,exora.run-dust|size|run_size,exora.run-dust|alpha|run_alpha

local o = weave.options
local cfg = {
    jump_on = o.choice("jump_on", "开启起跳特效", 1, "开|关"),
    jump_scope = o.choice("jump_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    jump_color = o.choice("jump_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    jump_radius = o.slider("jump_radius", "半径", 40, 12, 108),
    jump_life = o.slider("jump_life", "持续 (ms)", 430, 95, 1600),
    jump_rise = o.slider("jump_rise", "上升高度", 6, 0, 40),
    jump_alpha = o.slider("jump_alpha", "不透明度 (%)", 80, 4, 100),
    jump_air = o.choice("jump_air", "二段跳", 1, "开|关"),
    jump_shape = o.choice("jump_shape", "样式", 3, "光环|火花|星形"),
    jump_count = o.slider("jump_count", "粒子数", 11, 3, 28),
    land_on = o.choice("land_on", "开启落地光环", 1, "开|关"),
    land_scope = o.choice("land_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    land_color = o.choice("land_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    land_radius = o.slider("land_radius", "半径", 40, 12, 108),
    land_life = o.slider("land_life", "持续 (ms)", 430, 95, 1600),
    land_rise = o.slider("land_rise", "上升高度", 6, 0, 40),
    land_alpha = o.slider("land_alpha", "不透明度 (%)", 80, 4, 100),
    land_speed = o.slider("land_speed", "最低下落速度", 4, 1, 24),
    run_on = o.choice("run_on", "开启跑动扬尘", 1, "开|关"),
    run_scope = o.choice("run_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    run_color = o.choice("run_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    run_speed = o.slider("run_speed", "最小速度", 3, 1, 24),
    run_spacing = o.slider("run_spacing", "间隔距离", 14, 4, 64),
    run_life = o.slider("run_life", "持续 (ms)", 440, 100, 1800),
    run_particles = o.slider("run_particles", "每步颗粒数", 3, 1, 12),
    run_size = o.slider("run_size", "尘团大小", 10, 2, 22),
    run_alpha = o.slider("run_alpha", "不透明度 (%)", 80, 4, 100),
}

local jump, land, run = {}, {}, {}
local groups = {jump = jump, land = land, run = run}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)

local function visible(settings, id, clock)
    if settings.on ~= 1 then return false end
    if settings.scope == 1 then return id == weave.game.local_id() end
    local own = id == clock[4] or id == clock[5]
    return settings.scope == 3 or (settings.scope == 2 and own) or (settings.scope == 4 and not own)
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local d = weave.draw
local batch = {}
local function flush()
    if #batch > 0 then d.sprites(batch) table.clear(batch) end
end
local function quad(x, y, w, h, angle, rgba)
    local n = #batch
    if n == 6144 then flush() n = 0 end
    batch[n + 1], batch[n + 2], batch[n + 3] = x, y, w
    batch[n + 4], batch[n + 5], batch[n + 6] = h, angle, rgba
end
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local vertices={}
local function paint()
    if #vertices>0 then weave.draw.mesh(vertices) table.clear(vertices) end
end
local function surface(x1,y1,c1,x2,y2,c2,x3,y3,c3,x4,y4,c4)
    local n=#vertices
    if n==6144 then paint() n=0 end
    vertices[n+1],vertices[n+2],vertices[n+3]=x1,y1,c1
    vertices[n+4],vertices[n+5],vertices[n+6]=x2,y2,c2
    vertices[n+7],vertices[n+8],vertices[n+9]=x3,y3,c3
    vertices[n+10],vertices[n+11],vertices[n+12]=x4,y4,c4
end
local function glow(x,y,rx,ry,c,alpha,n)
    local ax,ay=x+rx,y
    local middle=c+math.clamp(math.floor(alpha),0,255)
    for j=1,n do
        local t=j*6.283185307/n
        local bx,by=x+math.cos(t)*rx,y+math.sin(t)*ry
        surface(x,y,middle,ax,ay,c,bx,by,c,bx,by,c)
        ax,ay=bx,by
    end
end

local time, last = 0, {}
local function clear(settings)
    if settings.rings then table.clear(settings.rings) end
    if settings.sparks then table.clear(settings.sparks) end
end
jump.rings, land.rings = {}, {}
jump.sparks, run.sparks = {}, {}
weave.on("session.reset", function()
    table.clear(last)
    for _, settings in pairs(groups) do clear(settings) end
end)
weave.on("options.changed", function(key)
    local group = string.match(key, "^([a-z]+)_on$") or string.match(key, "^([a-z]+)_scope$")
    if groups[group] then
        clear(groups[group])
        if group == "run" then
            for _, state in pairs(last) do state.distance = 0 end
        end
    end
end)
local function start(settings, x, y, scale)
    local rings = settings.rings
    if #rings >= 48 then table.remove(rings, 1) end
    table.insert(rings, {x, y, scale, time})
end
local function drawRings(settings)
    local rings = settings.rings
    for i=#rings,1,-1 do
        local p=rings[i]
        local u=(time-p[4])*1000/settings.life
        if u>=1 then table.remove(rings,i) continue end
        local x,y=p[1],p[2]-u*settings.rise
        local r=settings.radius*(1-(1-u)^3)*p[3]
        local c=colors[settings.color]
        local opacity=math.floor(settings.alpha*2.55*(1-u))
        glow(x,y,r*1.3,r*0.38,c,opacity*0.7,14)
        local ax,ay=x+r,y
        for n=1,24 do
            local t=n*math.pi/12
            local bx,by=x+math.cos(t)*r,y+math.sin(t)*r*0.24
            stroke(ax,ay,bx,by,1.5+(1-u)*2.6,c+opacity)
            ax,ay=bx,by
        end
    end
end

-- 分别限制起跳和跑动的粒子数量，防止多人扬尘耗尽起跳的预算。
local function spawn(sparks,x,y,vx,vy,life,size,color,gravity,angle,spin,style)
    if #sparks>=384 then return end
    sparks[#sparks+1]={x=x,y=y,vx=vx,vy=vy,life=life,t=0,size=size,color=color,g=gravity,
        rot=angle or 0,spin=spin or 0,style=style or 1}
end
local function advance(sparks,dt)
    dt=math.max(0,dt)
    for i=#sparks,1,-1 do
        local p=sparks[i]
        p.t+=dt
        if p.t>=p.life then
            sparks[i]=sparks[#sparks]
            sparks[#sparks]=nil
        else
            p.x+=p.vx*dt
            p.y+=p.vy*dt+0.5*p.g*dt*dt
            p.vy+=p.g*dt
            p.rot+=p.spin*dt
        end
    end
end
local function drawSparks(settings)
    local sparks = settings.sparks
    for _,p in ipairs(sparks) do
        local u=p.t/p.life
        local pulse=math.min(1,3*(1-u))
        local radius=p.size*(1-u*0.63)
        local alpha=math.floor(settings.alpha*pulse*2.55)
        if p.style==2 then
            quad(p.x,p.y,radius*3.2,radius*0.52,p.rot,p.color+alpha)
        elseif p.style==3 then
            local angle=math.atan2(p.vy,p.vx)
            quad(p.x,p.y,radius*5,radius*1.8,angle,p.color+math.floor(alpha*0.16))
            quad(p.x,p.y,radius*3.4,radius*0.62,angle,p.color+alpha)
        elseif p.style==4 then
            local size=p.size*(0.4+1.7*u)
            quad(p.x,p.y,size,size,p.rot,p.color+math.floor(alpha*0.24*(1-u)))
        else
            quad(p.x,p.y,radius,radius,p.rot,p.color+alpha)
        end
    end
end
weave.on("frame", function(dt)
    time += math.max(0, dt)
    advance(jump.sparks, dt)
    advance(run.sparks, dt)
end)
weave.on("world.after_players", function()
    drawRings(jump)
    drawRings(land)
    drawSparks(jump)
    drawSparks(run)
    paint()
    flush()
end)
local function leap(p,x,y,vy,ground,jumped)
    local air=jumped and not p.jump
    if not (air and jump.air==1 or p.ground and not ground and vy<-4) then return end
    if jump.shape==1 then start(jump,x,y+13,if air then 0.75 else 1) return end
    local life=jump.life/1000
    for k=1,jump.count do
        local angle=k*math.pi*2/jump.count
        local speed=jump.radius/life*(0.75+math.random()*0.55)
        local dx,dy=math.cos(angle)*speed,math.sin(angle)*speed*0.44-36
        local col=colors[jump.color]
        if jump.shape==2 then spawn(jump.sparks,x,y+14,dx,dy,life,2,col,80,0,0,3)
        else
            for n=0,1 do spawn(jump.sparks,x,y+14,dx,dy,life,2.2,col,80,n*math.pi/2,3,2) end
        end
    end
end
local function dust(p,x,y,vx,ground)
    if not ground or math.abs(vx)<run.speed then p.distance=0 return end
    p.distance+=math.abs(x-p.x)
    if p.distance<run.spacing then return end
    p.distance%=run.spacing
    for j=1,run.particles do
        spawn(run.sparks,x-0.8*vx,y+13,-vx*3+math.random(-15,15),-math.random(11,34),run.life/1000,run.size,
            colors[run.color],-6,math.random()*3,math.random()-0.5,4)
    end
end

-- 每个角色每 Tick 只查一次地面，三种动作共用上一个位置、落地状态和速度。
local function sample(a, i, clock)
    local id, x, y = a[i], a[i + 1], a[i + 2]
    local canJump, canLand, canRun = visible(jump, id, clock), visible(land, id, clock), visible(run, id, clock)
    if not canJump and not canLand and not canRun then return end
    local ground = weave.map.solid(x - 11, y + 16) or weave.map.solid(x + 11, y + 16)
    local airborne = bit32.band(a[i + 9], 2) ~= 0
    local p = last[id]
    if not p or clock[1] <= p.tick or clock[1] - p.tick > 6 or (p.x - x)^2 + (p.y - y)^2 > 140^2 then
        p = {distance = 0}
        last[id] = p
    else
        if canJump then leap(p, x, y, a[i + 4], ground, airborne) end
        if canLand and not p.ground and ground and p.vy >= land.speed then
            start(land, x, y + 14, math.clamp(p.vy / 11, 0.52, 1.9))
        end
        if canRun then dust(p, x, y, a[i + 3], ground) end
    end
    p.x, p.y, p.tick, p.vy, p.ground, p.jump = x, y, clock[1], a[i + 4], ground, airborne
end
weave.on("tick", function(_, switched)
    if switched then table.clear(last) end
    if jump.on ~= 1 and land.on ~= 1 and run.on ~= 1 then return end
    local clock = weave.world.clock()
    if not clock[1] then return end
    if (jump.on ~= 1 or jump.scope == 1) and (land.on ~= 1 or land.scope == 1) and (run.on ~= 1 or run.scope == 1) then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then sample(a, 1, clock) end
    else
        local a = weave.world.actors()
        for i = 1, #a, 18 do sample(a, i, clock) end
    end
end)
