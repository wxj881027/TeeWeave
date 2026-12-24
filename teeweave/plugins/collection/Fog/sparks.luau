-- id=fog.sparks
-- name=Fog 钩尖火花
-- version=1.0.0
-- default=0

-- 钩子抓住墙或玩家时，火花沿来向向外反射。可单独保留命中闪光。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    count = o.slider("count", "火花数量", 16, 0, 42),
    flash = o.choice("flash", "命中闪光", 1, "开|关"),
    power = o.slider("power", "初速度", 155, 30, 400),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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

local prior,lenses,last={}, {},nil
local function hook(id,a,i)
    local held=a[i+10]==5
    local edge=held and not prior[id]
    prior[id]=held
    if not edge then return end
    local x,y=a[i+11],a[i+12]
    local dir=math.atan2(a[i+2]-y,a[i+1]-x)
    if cfg.flash==1 and #lenses<12 then table.insert(lenses,{x,y,0}) end
    for _=1,cfg.count do
        local angle=dir+(math.random()-0.5)*3.3
        local v=cfg.power*(0.4+math.random()*0.85)
        spawn(x,y,math.cos(angle)*v,math.sin(angle)*v,0.18+math.random()*0.34,
            1.5+math.random()*2,colors[cfg.color],245,0,0,3)
    end
end
weave.on("tick",function(t)
    if last==t then return end
    last=t
    each(hook)
end)
weave.on("session.reset",function() clearSparks() table.clear(prior) table.clear(lenses) last=nil end)
weave.on("frame",function(dt)
    advance(dt)
    for i=#lenses,1,-1 do
        lenses[i][3]+=dt*7
        if lenses[i][3]>=1 then table.remove(lenses,i) end
    end
end)
weave.on("world.after_players",function()
    for _,p in ipairs(lenses) do
        local r=12+32*p[3]
        glow(p[1],p[2],r,r,colors[cfg.color],cfg.alpha*2.55*(1-p[3]),20)
    end
    paint()
    drawSparks()
    flush()
end)
