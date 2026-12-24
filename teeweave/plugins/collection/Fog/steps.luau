-- id=fog.steps
-- name=Fog 逐渐融化的足迹
-- version=1.0.0
-- default=0

-- 角色走过实心地面时交替留下左右足印，停下、摔落和瞬移不会跨空白地面连线。
local o = weave.options
local cfg = {
    gap = o.slider("gap", "步距", 34, 15, 80),
    life = o.slider("life", "保留时间 (毫秒)", 1700, 250, 8000),
    style = o.choice("style", "足迹形状", 1, "鞋印|爪印|水迹"),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function grounded(a)
    local x,y=a[2],a[3]+16
    return weave.map.solid(x-11,y) or weave.map.solid(x+11,y)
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

local prints,last,left={},nil,false
weave.on("session.reset",function() table.clear(prints) last=nil end)
weave.on("tick",function()
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] or not grounded(a) then last=nil return end
    if math.abs(a[4])<0.9 then return end
    if last and a[1]==last.id and math.abs(a[2]-last.x)<cfg.gap and math.abs(a[3]-last.y)<32 then return end
    last={x=a[2],y=a[3],id=a[1]}
    local y=a[3]+14
    local dir=math.sign(a[4])
    if not weave.map.solid(a[2],y+2) then return end
    left=not left
    table.insert(prints,{a[2],y,dir,if left then 1 else -1,time})
    if #prints>128 then table.remove(prints,1) end
end)
weave.on("world.after_foreground",function()
    for i=#prints,1,-1 do
        local p=prints[i]
        local u=(time-p[5])*1000/cfg.life
        if u>=1 then table.remove(prints,i) continue end
        local x,y,tint=p[1],p[2]+p[4],colors[cfg.color]
        local alpha=math.floor(cfg.alpha*2.55*(1-u^2))
        local c=tint+alpha
        if cfg.style==3 then
            glow(x,y,10+u*6,4+u*2,tint,alpha,12)
        elseif cfg.style==1 then
            quad(x+2*p[3],y,8,4-u*2,p[4]*0.08,c)
            quad(x-5*p[3],y,3,3-u,p[4]*0.08,c)
        else
            quad(x,y,4,4-u,0.785,c)
            for k=-1,1 do quad(x+4*p[3],y+k*2.5,1.7,1.7,0.785,c) end
        end
    end
    paint()
    flush()
end)
