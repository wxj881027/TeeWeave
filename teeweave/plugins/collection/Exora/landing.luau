-- id=exora.landing
-- name=Exora 落地冲击波
-- version=1.0.0
-- default=0

-- 落地时按坠落速度展开椭圆冲击环，轻微落差可过滤。
-- 操作 依据脚下实体碰撞和上一快照的落速，静止站立不会重复播放。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    radius = o.slider("radius", "半径", 40, 12, 108),
    life = o.slider("life", "持续 (ms)", 430, 95, 1600),
    rise = o.slider("rise", "上升高度", 6, 0, 40),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    speed = o.slider("speed", "最低下落速度", 4, 1, 24),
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
local function react(p,x,y,vx,vy,ground)
    if not p.ground and ground and p.vy>=cfg.speed then
        start(x,y+14,math.clamp(p.vy/11,0.52,1.9))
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
