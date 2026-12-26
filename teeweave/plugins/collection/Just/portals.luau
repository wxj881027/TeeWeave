-- id=just.portals
-- name=Just 传送门涡旋
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=角色附近的传送入口、出口、检查点和终点显现旋转光环与上升的微粒。
-- usage=靠近传送门、检查点或终点时出现。可关闭终点特效，数量和半径控制光环密度和大小。
-- parameters=最多亮起格数、半径、转速 (%)、包含终点、漂浮粒子、不透明度 (%)、配色
-- tags=jc_portal_vortex_fx

local o = weave.options
local cfg = {
    count = o.slider("count", "最多亮起格数", 16, 1, 40),
    radius = o.slider("radius", "半径", 14, 6, 28),
    speed = o.slider("speed", "转速 (%)", 100, 0, 300),
    finish = o.choice("finish", "包含终点", 1, "开|关"),
    dots = o.slider("dots", "漂浮粒子", 6, 0, 14),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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

local function classify(cell)
    local k=bit32.extract(cell,16,8)
    if k==27 or k==30 then return 2 end
    if k==10 or k==26 or k==29 or k==31 or k==63 then return 1 end
    if cfg.finish==1 and (cell%256==34 or bit32.extract(cell,8,8)==34) then return 3 end
end
weave.on("tick",function(t) gather(t,0,cfg.finish,classify) end)
weave.on("world.before_players",function()
    for i=1,math.min(cfg.count,#spots) do
        local p=spots[i]
        local c=if p[3]==3 then 0xFFCE6400 elseif p[3]==2 then 0x96CAFF00 else colors[cfg.color]
        local phase=(if p[3]==2 then -1 else 1)*time*cfg.speed*0.028+p[1]*0.05
        local r=cfg.radius
        for j=0,19 do
            local a=phase+j*math.pi/10
            local b=a+0.315
            local size=1.4+1.2*math.sin(3*a-4*phase)
            local l=r*(0.78+size*0.085)
            stroke(p[1]+math.cos(a)*l,p[2]+math.sin(a)*l,p[1]+math.cos(b)*l,p[2]+math.sin(b)*l,size+0.5,c+math.floor(cfg.alpha*2.3))
        end
        for j=1,cfg.dots do
            local t=(time*0.69+j*0.618+p[2]*0.04)%1
            local x=p[1]+math.sin(phase+t*3+j)*r*(1-t*0.45)
            quad(x,p[2]+r-t*r*3.2,3,3,t*5,c+math.floor(math.sin(t*math.pi)*cfg.alpha*2.55))
        end
    end
    flush()
end)
