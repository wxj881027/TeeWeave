-- id=fog.shimmer
-- name=Fog 冰面和死亡格微光
-- version=1.0.0
-- default=0

-- 冰面上方飘起微小的冷光，死亡格上升起暖色火星，分别调整两种地形。
local o = weave.options
local cfg = {
    type = o.choice("type", "地形", 1, "两种|仅冰面|仅死亡格"),
    count = o.slider("count", "最多地块", 76, 4, 180),
    height = o.slider("height", "上升高度", 33, 8, 90),
    rate = o.slider("rate", "漂浮速度 (%)", 100, 10, 220),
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
-- 仅在越过几个地图格后重取邻域，连续帧复用结果。
local spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil
local function clearArea() spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil end
weave.on("session.reset",clearArea)
weave.on("game.map_ready",clearArea)
local function gather(t,layer,key,accept)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y=math.floor(a[2]/32),math.floor(a[3]/32)
    if settings==key and lastX and math.abs(x-lastX)<=3 and math.abs(y-lastY)<=3 then return end
    if settings==key and nextTick and t>=nextTick-5 and t<nextTick then return end
    lastX,lastY,settings,nextTick=x,y,key,t+5
    local width,height=65,43
    local grid=weave.map.region(x-32,y-21,width,height,layer)
    table.clear(spots)
    for i,p in ipairs(grid) do
        if p==0 then continue end
        local kind=accept(p)
        if not kind then continue end
        local tx,ty=x-32+(i-1)%width,y-21+math.floor((i-1)/width)
        local d=(tx-x)^2+(ty-y)^2
        table.insert(spots,{tx*32+16,ty*32+16,kind,d})
    end
    if #spots>1 then table.sort(spots,function(a,b) return a[4]<b[4] end) end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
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

local function classify(p)
    local k,f=p%256,bit32.extract(p,8,8)
    if cfg.type~=2 and (k==2 or f==2) then return 2 end
    if cfg.type~=3 and (k==9 or k==12 or k==144 or f==9 or f==12 or f==144) then return 1 end
end
weave.on("tick",function(t) gather(t,0,cfg.type,classify) end)
weave.on("world.before_players",function()
    for i=1,math.min(#spots,cfg.count) do
        local p=spots[i]
        local c=if p[3]==2 then 0xFF7E5200 else 0x92DFFF00
        local u=(time*cfg.rate*0.006+p[1]*0.037+p[2]*0.013)%1
        local q=math.sin(math.pi*u)
        local x,y=p[1]+math.sin(u*6.283+p[2]/16)*10,p[2]-u*cfg.height
        glow(x,y,6+u*5,13,c,q*cfg.alpha*0.94,8)
        quad(x,y,2,1+3*q,u*2,c+math.floor(cfg.alpha*2.55*q))
    end
    paint()
    flush()
end)
