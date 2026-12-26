-- id=fusion.pixie
-- name=Fusion 果冻飞宠
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=一只会扇翅的小精灵绕身飞行，遇墙反弹。与其他角色接触会被弹开，收缩后恢复。
-- usage=只模拟宠物自己的碰撞。不会推动角色或改变游戏物理。
-- parameters=体型 (%)、飞行速度 (%)、环绕距离、弹性 (%)、与其他角色碰撞、翅膀、配色、不透明度 (%)
-- tags=fc_interactive_pet

local o = weave.options
local cfg = {
    size = o.slider("size", "体型 (%)", 100, 20, 400),
    speed = o.slider("speed", "飞行速度 (%)", 100, 10, 400),
    reach = o.slider("reach", "环绕距离", 57, 30, 190),
    jelly = o.slider("jelly", "弹性 (%)", 100, 0, 300),
    collide = o.choice("collide", "与其他角色碰撞", 1, "开|关"),
    wings = o.choice("wings", "翅膀", 1, "开|关"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local pet
weave.on("session.reset",function() pet=nil end)
weave.on("game.death",function(v) if pet and pet.id==v then pet=nil end end)
weave.on("frame",function(dt)
    local id=weave.game.local_id()
    local a=weave.world.actor(id)
    if not a[1] then pet=nil return end
    if not pet or pet.id~=id or (pet.x-a[2])^2+(pet.y-a[3])^2>680^2 then
        pet={id=id,x=a[2],y=a[3],vx=0,vy=0,ripple=0,phase=0,touched=0}
    end
    local p=pet
    local rate=cfg.speed/100
    dt=math.clamp(dt,0,0.05)
    local radius=10*cfg.size/100
    local others=cfg.collide==1 and weave.world.actors() or {}
    local n=math.max(1,math.ceil(dt*120))
    local step=dt/n
    for _=1,n do
        if step<=0 then break end
        p.phase+=step*rate
        local tx=a[2]+cfg.reach*math.cos(p.phase*1.75)
        local ty=a[3]-(24+cfg.reach*0.26)+math.sin(p.phase*3.5)*15
        local k=math.sqrt(rate)*9
        p.vx+=((tx-p.x)*k*k-k*1.46*p.vx)*step
        p.vy+=((ty-p.y)*k*k-k*1.46*p.vy)*step
        p.ripple*=math.exp(-step*6)
        for i=1,#others,18 do
            if others[i]==id then continue end
            local dx,dy=p.x-others[i+1],p.y-others[i+2]
            local ds=dx*dx+dy*dy
            if ds>(radius+17)^2 then continue end
            local dist=math.sqrt(ds)
            if dist<0.01 then dx,dy,dist=0,-1,1 end
            local push=math.max(0,(radius+17-dist)*18-(p.vx*dx+p.vy*dy)/dist)
            p.vx+=dx*push/dist
            p.vy+=dy*push/dist
            if push>16 then p.ripple=1 p.touched=time end
        end
        local bx=math.clamp(p.vx*step,-22,22)
        local by=math.clamp(p.vy*step,-22,22)
        local b=weave.map.move_box(p.x,p.y,bx,by,2*radius,0.42,0.42)
        if not b[1] then break end
        p.x,p.y=b[1],b[2]
        if math.abs(bx-b[3])+math.abs(by-b[4])>0.42 then p.ripple=1 p.touched=time end
        p.vx,p.vy=b[3]/step,b[4]/step
    end
end)
weave.on("world.after_players",function()
    if not pet then return end
    local p=pet
    local bounce=p.ripple*math.cos((time-p.touched)*32)*0.19+math.sin(p.phase*8)*0.04
    local stretch=math.clamp(1+bounce*cfg.jelly/100,0.62,1.54)
    local rx,ry=10*cfg.size/100*stretch,10*cfg.size/100/stretch
    local x,y=p.x,p.y
    local alpha=math.floor(cfg.alpha*2.55)
    local tint=colors[cfg.color]
    local body=tint+alpha
    local white=0xFFFFFF00+alpha
    local ink=0x20214000+alpha
    glow(x,y,rx*2.35,ry*2.2,tint,alpha*0.36,12)
    for _,side in ipairs({-1,1}) do
        if cfg.wings==1 then
            local lift=0.48+math.sin(time*23)*0.4
            surface(x+side*rx*0.65,y,body,x+side*rx*1.18,y-ry*lift,white,
                x+side*rx*1.96,y-ry*(0.2+lift),white,x+side*rx*1.35,y+ry*0.22,tint)
        end
        surface(x+side*rx*0.24,y-ry*0.7,body,x+side*rx*0.83,y-ry*1.4,white,
            x+side*rx*0.94,y-ry*0.28,body,x,y,body)
    end
    local ax,ay=x+rx,y
    for j=1,20 do
        local t=j*math.pi/10
        local bx,by=x+rx*math.cos(t),y+ry*math.sin(t)
        surface(x,y,white,ax,ay,body,bx,by,body,bx,by,body)
        ax,ay=bx,by
    end
    paint()
    local look=math.clamp(p.vx*0.0015,-0.23,0.23)
    for _,side in ipairs({-1,1}) do
        local eye=x+rx*(look+side*0.32)
        local blink=(time%3.7<0.12 or p.ripple>0.67)
        quad(eye,y,rx*0.18,ry*(blink and 0.08 or 0.38),0,ink)
        quad(eye+side*rx*0.23,y+ry*0.27,rx*0.21,ry*0.13,0,0xFF729100+alpha)
    end
    flush()
end)
