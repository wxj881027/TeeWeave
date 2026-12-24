-- id=best.freeze-pull
-- name=Best 冰层牵引
-- version=1.0.0
-- default=0

-- 附近的冻结格伸出会弯曲的冰丝，挤压面向冰层的护盾，接触点洒出冰屑。
-- 操作 仅表现距离关系，没有实际拉力。
local o = weave.options
local cfg = {
    range = o.slider("range", "作用距离", 184, 50, 460),
    n = o.slider("n", "最多冰丝", 7, 1, 16),
    shield = o.choice("shield", "护盾", 1, "开|关"),
    radius = o.slider("radius", "护盾半径", 30, 20, 55),
    width = o.slider("width", "线宽", 2, 1, 6),
    chips = o.slider("chips", "冰屑", 3, 0, 7),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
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

local function frozen(k) return k==9 or k==12 or k==144 end
local function icy(p) return frozen(p%256) or frozen(bit32.extract(p,8,8)) end
weave.on("tick",function(t) gather(t,0,1,icy) end)
weave.on("world.before_players",function()
    if not spots[1] then return end
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y=a[2],a[3]
    local radius=cfg.radius
    local tint=colors[cfg.color]
    local count=0
    for i=1,math.min(#spots,96) do
        local p=spots[i]
        local dx,dy=p[1]-x,p[2]-y
        local dist=math.sqrt(dx*dx+dy*dy)
        if dist<=radius or dist>=cfg.range then continue end
        dx,dy=dx/dist,dy/dist
        local pull=1-dist/cfg.range
        local alpha=math.floor(cfg.alpha*2.55*math.sqrt(pull))
        local sx,sy=x+dx*radius,y+dy*radius
        local ax,ay=sx,sy
        for k=1,13 do
            local u=k/13
            local bend=math.sin(u*3.14159)*(3*math.sin(time*9-u*8+i)+math.sin(time*4+i)*dist*0.085)
            local bx,by=sx+(p[1]-sx)*u+dy*bend,sy+(p[2]-sy)*u-dx*bend
            stroke(ax,ay,bx,by,cfg.width+3,tint+math.floor(alpha*0.14))
            stroke(ax,ay,bx,by,cfg.width*(1-u*0.52),tint+math.floor(alpha*(1-u*0.7)))
            ax,ay=bx,by
        end
        glow(sx,sy,9,9,tint,alpha,10)
        if cfg.shield==1 then
            local base=math.atan2(dy,dx)
            local prevX,prevY
            for k=-4,4 do
                local r=base+k*0.105
                local bx,by=x+math.cos(r)*radius,y+math.sin(r)*radius
                if prevX then stroke(prevX,prevY,bx,by,1.7,tint+math.floor(alpha*(1-math.abs(k-0.5)/4))) end
                prevX,prevY=bx,by
            end
        end
        for k=1,cfg.chips do
            local u=(time*1.7+k/7+i*0.37)%1
            local v=math.sin(i*17+k*8)*u*20
            quad(sx-dx*u*7+dy*v,sy-dy*u*7-dx*v+u*u*10,3-u,2,u*6,tint+math.floor(alpha*(1-u)))
        end
        count+=1
        if count>=cfg.n then break end
    end
    paint()
    flush()
end)
