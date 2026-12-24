-- id=exora.jump
-- name=Exora 起跳星光
-- version=1.0.0
-- default=0

-- 从地面跃起时在脚下画光环、火星或星形亮片，空中再次起跳可以单独关闭。
-- 操作 从脚下静态墙面和跳跃位推断。弹射、移动平台或快照跳号可能误判。只想更换原版二段跳光圈可用 Best 二段跳。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    radius = o.slider("radius", "半径", 40, 12, 108),
    life = o.slider("life", "持续 (ms)", 430, 95, 1600),
    rise = o.slider("rise", "上升高度", 6, 0, 40),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    air = o.choice("air", "二段跳", 1, "开|关"),
    shape = o.choice("shape", "样式", 3, "光环|火花|星形"),
    count = o.slider("count", "粒子数", 11, 3, 28),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local rings={}
local function start(x,y,scale)
    if #rings>=48 then table.remove(rings,1) end
    table.insert(rings,{x,y,scale,time})
end
weave.on("session.reset",function() table.clear(rings) end)
weave.on("world.after_players",function()
    for i=#rings,1,-1 do
        local p=rings[i]
        local u=(time-p[4])*1000/cfg.life
        if u>=1 then table.remove(rings,i) continue end
        local x,y=p[1],p[2]-u*cfg.rise
        local r=cfg.radius*(1-(1-u)^3)*p[3]
        local c=colors[cfg.color]
        local opacity=math.floor(cfg.alpha*2.55*(1-u))
        glow(x,y,r*1.3,r*0.38,c,opacity*0.7,14)
        local ax,ay=x+r,y
        for n=1,24 do
            local t=n*math.pi/12
            local bx,by=x+math.cos(t)*r,y+math.sin(t)*r*0.24
            stroke(ax,ay,bx,by,1.5+(1-u)*2.6,c+opacity)
            ax,ay=bx,by
        end
    end
    paint()
    flush()
end)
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
local function react(p,x,y,vx,vy,ground,jumped,c)
    local air=jumped and not p.jump
    if not (air and cfg.air==1 or p.ground and not ground and vy<-4) then return end
    if cfg.shape==1 then start(x,y+13,if air then 0.75 else 1) return end
    local life=cfg.life/1000
    for k=1,cfg.count do
        local angle=k*math.pi*2/cfg.count
        local speed=cfg.radius/life*(0.75+math.random()*0.55)
        local dx,dy=math.cos(angle)*speed,math.sin(angle)*speed*0.44-36
        local col=colors[cfg.color]
        if cfg.shape==2 then spawn(x,y+14,dx,dy,life,2,col,80,0,0,3)
        else
            for n=0,1 do spawn(x,y+14,dx,dy,life,2.2,col,80,n*math.pi/2,3,2) end
        end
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
