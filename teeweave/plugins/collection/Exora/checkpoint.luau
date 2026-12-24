-- id=exora.checkpoint
-- name=Exora 计时点闪光
-- version=1.0.0
-- default=0

-- 通过地图计时格时闪光。可选同时标记服务器上报的新传送检查点。
-- 操作 只在进入格子或检查点发生变化时触发。快照之间跨过整个格子时可能漏显。没有文字或计时 HUD。
local o = weave.options
local cfg = {
    duo = o.choice("duo", "生效角色", 1, "当前控制|本体和分身"),
    kind = o.choice("kind", "触发条件", 1, "计时格|传送检查点|两者"),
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
local last={}
weave.on("session.reset",function() table.clear(last) end)
weave.on("tick",function(tick,switched)
    if switched then table.clear(last) end
    localTees(function(a,conn)
        local p=last[conn]
        local id,x,y=a[1],a[2],a[3]
        local cp=if cfg.kind~=1 then weave.world.checkpoint(id) else -1
        local tile=0
        if cfg.kind~=2 then
            local row=weave.map.tile(x,y)
            for n=1,3,2 do
                if row[n] and row[n]>=35 and row[n]<=59 then tile=row[n] break end
            end
        end
        last[conn]={id,cp,tile,tick}
        if not p or p[1]~=id or p[4]>=tick or tick-p[4]>6 then return end
        if cp>0 and p[2]>=0 and cp~=p[2] or tile>0 and tile~=p[3] then burst(x,y,2) end
    end)
end)
