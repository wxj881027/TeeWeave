-- id=just.rope
-- name=Just 弹性钩绳
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=用固定步长的 Verlet 约束模拟绳索松弛、甩动、抓紧与松钩回弹，角色和钩尖仍走原版物理。
-- usage=替换本机可见的钩链。与其他钩链改色同时使用时建议只保留一个。最多模拟 10 根绳子，碰墙只计算自己。
-- parameters=角色范围、绳节数量、松弛度 (%)、下垂力、阻尼 (%)、自己绳段碰墙、回弹时间 (毫秒)、绳宽、不透明度 (%)、配色
-- tags=jc_rope_hook
-- permissions=render.style
-- required=render.style
-- groups=scope|钩绳模拟,width|形状和颜色

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    links = o.slider("links", "绳节数量", 12, 4, 24),
    sag = o.slider("sag", "松弛度 (%)", 10, 0, 42),
    gravity = o.slider("gravity", "下垂力", 950, 0, 2400),
    damp = o.slider("damp", "阻尼 (%)", 7, 1, 40),
    wall = o.choice("wall", "自己绳段碰墙", 1, "滑移|忽略"),
    snap = o.slider("snap", "回弹时间 (毫秒)", 130, 0, 400),
    width = o.slider("width", "绳宽", 3, 1, 10),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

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
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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

local ropes,dt,stamp,visible={},0,0,0
weave.on("session.reset",function() table.clear(ropes) end)
weave.on("frame",function(d) dt=math.clamp(d,0,0.05) stamp+=1 end)
local function fresh(x,y,ex,ey)
    local rope={acc=0,tipX=ex,tipY=ey,startX=x,startY=y}
    for i=0,cfg.links do
        local px,py=x+(ex-x)*i/cfg.links,y+(ey-y)*i/cfg.links
        rope[i+1]={x=px,y=py,ox=px,oy=py}
    end
    return rope
end
local function simulate(s,x,y,ex,ey,length,wall)
    local n=#s
    s[1].x,s[1].y,s[n].x,s[n].y=x,y,ex,ey
    local drag=1-cfg.damp/100
    for k=2,n-1 do
        local p=s[k]
        local px,py=p.x+(p.x-p.ox)*drag,p.y+(p.y-p.oy)*drag+cfg.gravity/10000
        p.ox,p.oy,p.x,p.y=p.x,p.y,px,py
    end
    for pass=1,4 do
        for j=1,n-1 do
            local k=if pass%2==0 then n-j else j
            local a,b=s[k],s[k+1]
            local vx,vy=b.x-a.x,b.y-a.y
            local dist=math.sqrt(vx*vx+vy*vy)
            local adjust=math.clamp(1-length/math.max(0.001,dist),-0.45,1)
            if k~=1 and k+1~=n then adjust*=0.5 end
            local dx,dy=adjust*vx,adjust*vy
            if k~=1 then a.x+=dx a.y+=dy end
            if k+1~=n then b.x-=dx b.y-=dy end
        end
    end
    if wall then
        for k=2,n-1 do
            local p=s[k]
            if weave.map.solid(p.x,p.y) then
                if not weave.map.solid(p.ox,p.y) then p.x=p.ox
                elseif not weave.map.solid(p.x,p.oy) then p.y=p.oy
                else p.x,p.y=p.ox,p.oy end
            end
        end
    end
end
local function animate(id,a,i,c)
    if visible>=10 then return end
    local x,y,state=a[i+1],a[i+2],a[i+10]
    local ex,ey=a[i+11],a[i+12]
    local s=ropes[id]
    if state<=0 then
        if not s or cfg.snap<=0 then return end
        s.release=(s.release or 0)+dt*1000/cfg.snap
        if s.release>=1 then return end
        ex,ey=x+(s.tipX-x)*(1-s.release)^2,y+(s.tipY-y)*(1-s.release)^2
    else
        if not s or s.release or #s~=cfg.links+1 or (x-s.startX)^2+(y-s.startY)^2>170^2 or
            (ex-s.tipX)^2+(ey-s.tipY)^2>290^2 then
            s=fresh(x,y,ex,ey)
            ropes[id]=s
        end
        s.tipX,s.tipY=ex,ey
        set(id,"hook",0)
    end
    visible+=1
    s.startX,s.startY,s.last=x,y,stamp
    local length=math.sqrt((ex-x)^2+(ey-y)^2)
    local slack=cfg.sag/100*(if state==5 then math.clamp(1-length/380,0.04,1) else 1)
    s.acc+=dt
    while s.acc>=0.01 do
        s.acc-=0.01
        simulate(s,x,y,ex,ey,math.max(0.3,length*(1+slack)/(#s-1)),cfg.wall==1 and id==c[4+c[6]])
    end
    s[1].x,s[1].y,s[#s].x,s[#s].y=x,y,ex,ey
end
weave.on("render.players",function()
    visible=0
    each(animate)
    for id,s in pairs(ropes) do if s.last~=stamp then ropes[id]=nil end end
end)
weave.on("world.before_players",function()
    for _,s in pairs(ropes) do
        local alpha=math.floor(cfg.alpha*2.55*(1-(s.release or 0)))
        local color=colors[cfg.color]+alpha
        for i=2,#s do
            local a,b=s[i-1],s[i]
            stroke(a.x,a.y,b.x,b.y,cfg.width+2,0x0B233000+alpha)
            stroke(a.x,a.y,b.x,b.y,cfg.width,color)
        end
        local tip=s[#s]
        ring(tip.x,tip.y,5,2,color,10)
    end
    flush()
end)
