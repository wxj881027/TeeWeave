-- id=exora.run-dust
-- name=Exora 跑动扬尘
-- version=1.0.0
-- default=0

-- 按地面跑动距离扬起烟尘，顺着惯性向身后散开。
-- 操作 仅静态实体表面生效。传送、跳跃和短暂停步会重新累计步距。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    speed = o.slider("speed", "最小速度", 3, 1, 24),
    spacing = o.slider("spacing", "间隔距离", 14, 4, 64),
    life = o.slider("life", "持续 (ms)", 440, 100, 1800),
    particles = o.slider("particles", "每步颗粒数", 3, 1, 12),
    size = o.slider("size", "尘团大小", 10, 2, 22),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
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
-- 到期时与末尾互换，不在逐帧循环中移动整条队列。
local sparks={}
local function spawn(x,y,vx,vy,life,size,color,gravity,angle,spin,style)
    if #sparks>=384 then return end
    sparks[#sparks+1]={x=x,y=y,vx=vx,vy=vy,life=life,t=0,size=size,color=color,g=gravity,
        rot=angle or 0,spin=spin or 0,style=style or 1}
end
local function clearSparks() table.clear(sparks) end
local function advance(dt)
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
local function drawSparks()
    for _,p in ipairs(sparks) do
        local u=p.t/p.life
        local pulse=math.min(1,3*(1-u))
        local radius=p.size*(1-u*0.63)
        local alpha=math.floor(cfg.alpha*pulse*2.55)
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
weave.on("frame",advance)
weave.on("session.reset",clearSparks)
weave.on("world.after_players",function() drawSparks() flush() end)
local function react(p,x,y,vx,vy,ground)
    if not ground or math.abs(vx)<cfg.speed then p.distance=0 return end
    p.distance+=math.abs(x-p.x)
    if p.distance<cfg.spacing then return end
    p.distance%=cfg.spacing
    for j=1,cfg.particles do
        spawn(x-0.8*vx,y+13,-vx*3+math.random(-15,15),-math.random(11,34),cfg.life/1000,cfg.size,
            colors[cfg.color],-6,math.random()*3,math.random()-0.5,4)
    end
end
local last={}
weave.on("session.reset",function() table.clear(last) end)
local function sample(id,a,i,c)
    local x,y=a[i+1],a[i+2]
    local rolling=weave.map.solid(x-11,y+16) or weave.map.solid(x+11,y+16)
    local p=last[id]
    local airborne=bit32.band(a[i+9],2)~=0
    if not p or c[1]<=p.tick or c[1]-p.tick>6 or (p.x-x)^2+(p.y-y)^2>140^2 then
        p={distance=0}
        last[id]=p
    else
        react(p,x,y,a[i+3],a[i+4],rolling,airborne,c)
    end
    p.x,p.y,p.tick,p.vy,p.ground,p.jump=x,y,c[1],a[i+4],rolling,airborne
end
weave.on("tick",function(_,switched)
    if switched then table.clear(last) end
    each(sample)
end)
