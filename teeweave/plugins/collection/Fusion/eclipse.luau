-- id=fusion.eclipse
-- name=Fusion 日蚀羽翼
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=身后展开分层羽翼，沿光环升起火星。运动时羽片随速度收拢，光环带有跟随延迟。
-- usage=选择本体或双人范围，可分别调整羽翼大小、光环跟随速度、火星和发光。
-- parameters=生效角色、展开羽翼、翼展 (%)、扇动速度 (%)、日蚀光环、光环跟随、火星数量、亮度 (%)、羽色、不透明度 (%)
-- tags=fc_celestial_enabled
-- groups=duo|角色与羽翼,halo|光环和火星

local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    wings = o.choice("wings", "展开羽翼", 1, "开|关"),
    scale = o.slider("scale", "翼展 (%)", 100, 50, 245),
    speed = o.slider("speed", "扇动速度 (%)", 100, 0, 220),
    halo = o.choice("halo", "日蚀光环", 1, "开|关"),
    follow = o.slider("follow", "光环跟随", 55, 1, 100),
    embers = o.slider("embers", "火星数量", 22, 0, 60),
    light = o.slider("light", "亮度 (%)", 86, 0, 135),
    style = o.choice("style", "羽色", 1, "朱红|靛紫|青绿|琥珀"),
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

local palette={
    {0x490D2600,0xD32C4700,0xFF926000},{0x1F154F00,0x8257EC00,0xFFD9FD00},
    {0x07373D00,0x10C2A700,0xC9F96F00},{0x76350600,0xE8872600,0xFFF1A300},
}
local time,dt,halos=0,0,{}
weave.on("session.reset",function() table.clear(halos) end)
weave.on("frame",function(d) dt=math.clamp(d,0,0.1) time+=dt end)
local function decorate(a,conn)
    local x,y=a[2],a[3]
    local h=halos[conn]
    if not h or (x-h.x)^2+(y-h.y)^2>164^2 then h={x=x,y=y} halos[conn]=h end
    local follow=1-math.exp(-dt*(2+cfg.follow*0.35))
    h.x+=(x-h.x)*follow h.y+=(y-h.y)*follow
    local ink=palette[cfg.style]
    local alpha=math.floor(cfg.alpha*2.55)
    local pulse=time*cfg.speed*0.037+conn
    local lift=math.sin(pulse)*0.14-math.clamp(a[5]*0.012,-0.27,0.27)
    if cfg.halo==1 then
        local hx,hy=h.x,h.y-8
        local r=29+1.7*math.sin(pulse*0.62)
        glow(hx,hy,r*1.85,r*1.85,0xFFAF2D00,cfg.light*0.88,36)
        ring(hx,hy,r,4,0xFFAD3200+math.floor(alpha*0.42),48)
        ring(hx,hy,r,1.6,0xFFF49900+alpha,48)
        for j=0,15 do
            local theta=j*math.pi/8+pulse*0.1
            local u,v=math.cos(theta),math.sin(theta)
            local size=if j%4==0 then 8 else 3
            stroke(hx+u*(r+2),hy+v*(r+2),hx+u*(r+2+size),hy+v*(r+2+size),1.5,0xFFE78700+alpha)
        end
    end
    if cfg.wings==1 then
        for side=-1,1,2 do
            local scale=cfg.scale/100
            local drift=math.clamp(a[4]*side*0.02,-0.34,0.34)
            local cx,cy=x+side*8,y-5
            for j=0,9 do
                local u=j/9
                local arc=0.6-u*1.22+lift+drift*0.5
                local reach=scale*(72-32*u)*(1-math.abs(drift)*0.48)
                local tx=cx+side*math.cos(arc)*reach
                local ty=cy-math.sin(arc)*reach-12*scale*(1-u)
                local mx=cx+(tx-cx)*0.55
                local my=cy+(ty-cy)*0.55-13*scale*(1-u*0.66)
                local ax,ay=cx+side*2,cy+u*16
                local width=scale*(6.2-u*2.2)
                local edge=ink[3]+alpha
                surface(ax,ay,ink[1]+alpha,mx,my-width,ink[2]+alpha,tx,ty,edge,mx,my+width,ink[1]+alpha)
                surface(ax,ay,ink[1],mx,my-1,ink[3]+math.floor(alpha*0.55),tx,ty,edge,mx,my+2,ink[2])
            end
        end
    end
    for i=1,cfg.embers do
        local u=(i*0.618+time*(0.35+(i%4)*0.11))%1
        local ex=x+math.sin(i*3.21+u)*49*cfg.scale/100
        local ey=y+23-u*92
        local light=math.sin(math.pi*u)
        glow(ex,ey,4,5,ink[3],cfg.light*1.35*light,6)
        quad(ex,ey,1.6,2.7,math.cos(pulse+i),0xFFF4BA00+math.floor(alpha*light))
    end
end
weave.on("world.before_players",function() localTees(decorate) paint() flush() end)
