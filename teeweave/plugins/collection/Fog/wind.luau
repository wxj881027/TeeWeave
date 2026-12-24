-- id=fog.wind
-- name=Fog 高速风切线
-- version=1.0.0
-- default=0

-- 超过阈值时，沿运动反方向产生细长的半透明风线，速度越快拖线越长。
local o = weave.options
local cfg = {
    threshold = o.slider("threshold", "触发速度", 11, 1, 64),
    count = o.slider("count", "风线数", 14, 3, 42),
    reach = o.slider("reach", "长度上限", 160, 24, 380),
    spread = o.slider("spread", "扩散半径", 52, 15, 140),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

weave.on("world.before_players",function()
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local speed=math.sqrt(a[4]^2+a[5]^2)
    if speed<=cfg.threshold then return end
    local gain=math.min(1,(speed-cfg.threshold)/18)
    local dx,dy=a[4]/speed,a[5]/speed
    for i=1,cfg.count do
        local phase=(i*0.672+time*(1.4+gain*1.2))%1
        local radius=(12+cfg.spread*((i*0.321)%1))*(if i%2==0 then -1 else 1)
        local length=cfg.reach*(0.12+0.88*gain)*(0.4+0.6*((i*0.729)%1))
        local offset=cfg.reach*(0.38-phase)
        local x,y=a[2]+offset*dx+radius*dy,a[3]+offset*dy-radius*dx
        local tint=colors[cfg.color]
        local c=tint+math.floor(math.sin(phase*math.pi)*cfg.alpha*2.55*gain)
        surface(x-dy,y+dx,c,x+dy,y-dx,c,x-dx*length,y-dy*length,tint,x-dx*length,y-dy*length,tint)
    end
    paint()
end)
