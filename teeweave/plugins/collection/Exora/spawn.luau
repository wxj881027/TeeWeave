-- id=exora.spawn
-- name=Exora 重生聚光
-- version=1.0.0
-- default=0

-- 在角色重生的位置向内收拢多层光环。
-- 操作 重生事件没有玩家编号。限定对象时按当前角色与重生位置的距离筛选，同点重生可能重叠或漏显。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    life = o.slider("life", "持续 (ms)", 540, 100, 2400),
    radius = o.slider("radius", "半径", 47, 12, 128),
    layers = o.slider("layers", "光环层数", 2, 1, 4),
    rays = o.slider("rays", "闪光束", 10, 0, 24),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    rainbow = o.choice("rainbow", "色彩变化", 1, "固定|随时间"),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local bursts = {}
weave.on("session.reset",function() table.clear(bursts) end)
local function burst(x,y,variant)
    if #bursts>=32 then table.remove(bursts,1) end
    bursts[#bursts+1]={x=x,y=y,at=time,variant=variant}
end
weave.on("world.after_players",function()
    for i=#bursts,1,-1 do
        local p=bursts[i]
        local t=(time-p.at)*1000/cfg.life
        if t>=1 then table.remove(bursts,i) continue end
        local power=math.floor(cfg.alpha*2.55*(1-t*t))
        local c=if cfg.rainbow==2 then hue(p.at*0.41) else colors[cfg.color]
        local x,y=p.x,p.y
        local shrinking=p.variant==1
        local r=(if shrinking then (1-t)^2 else 1-(1-t)^3)*cfg.radius+3
        glow(x,y,r+12,r+12,c,power*0.58,18)
        for layer=1,cfg.layers do
            ring(x,y,r*layer/cfg.layers,1+2*(1-t),c+math.floor(power*layer/cfg.layers),28)
        end
        for j=1,cfg.rays do
            local ang=j*6.2831853/cfg.rays+(if shrinking then t else -t)
            local dx,dy=math.cos(ang),math.sin(ang)
            local len=6+math.abs(math.sin(j*2.1))*(1-t)*14
            local start=r*0.83
            stroke(x+dx*start,y+dy*start,x+dx*(start+len),y+dy*(start+len),1.6,c+power)
        end
    end
    paint()
    flush()
end)
weave.on("tick",function()
    local events=weave.world.objects(4)
    if #events==0 then return end
    local c=weave.world.clock()
    if not c[6] then return end
    local mine=weave.world.actor(c[4+c[6]])
    local other=if c[5-c[6]]>=0 then weave.world.actor(c[5-c[6]]) else {}
    for i=1,#events,4 do
        if events[i]~=3 then continue end
        local x,y=events[i+1],events[i+2]
        local self=mine[1] and (mine[2]-x)^2+(mine[3]-y)^2<=32^2
        local owned=self or other[1] and (other[2]-x)^2+(other[3]-y)^2<=32^2
        if cfg.scope==1 and self or cfg.scope==2 and owned or cfg.scope==3 or cfg.scope==4 and not owned then
            burst(x,y,1)
        end
    end
end)
