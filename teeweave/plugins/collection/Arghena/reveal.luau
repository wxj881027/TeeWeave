-- id=arghena.reveal
-- name=Arghena 地图浮现
-- version=1.1.0
-- default=0
-- category=地图
-- description=进图或重新启用时，角色附近的实体格从中心向外依次浮起、亮边和淡出。
-- usage=这是进图时的几何覆盖动画，底图保持可见。切换形状后下次进图生效。
-- parameters=展开时间 (ms)、开始延时 (ms)、边缘宽度 (格)、浮升距离、扩散方式、不透明度 (%)、配色
-- tags=tc_map_build_reveal

local o = weave.options
local cfg = {
    duration = o.slider("duration", "展开时间 (ms)", 850, 120, 6000),
    delay = o.slider("delay", "开始延时 (ms)", 0, 0, 5000),
    soft = o.slider("soft", "边缘宽度 (格)", 4, 1, 28),
    lift = o.slider("lift", "浮升距离", 24, 0, 128),
    shape = o.choice("shape", "扩散方式", 1, "圆形|菱形|竖向"),
    alpha = o.slider("alpha", "不透明度 (%)", 72, 5, 100),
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

local spots,elapsed,range,made
local function reset() spots,elapsed,range,made = {},0,1,false end
reset()
weave.on("game.map_ready",reset)
weave.on("session.reset",reset)
weave.on("frame",function(dt)
    if made then elapsed += math.max(0,dt*1000) end
end)
local function sample()
    local a,r = weave.world.actor(weave.game.local_id()),weave.world.bounds()
    if not a[1] or not r[1] then return end
    local x,y = math.floor(a[2]/32),math.floor(a[3]/32)
    local l,t = math.max(x-42,math.floor(r[1]/32)),math.max(y-25,math.floor(r[2]/32))
    local w,h = math.min(x+43,math.ceil(r[3]/32))-l,math.min(y+26,math.ceil(r[4]/32))-t
    if w < 1 or h < 1 then return end
    local p = weave.map.region(l,t,w,h,0)
    if #p ~= w*h then return end
    for i,c in ipairs(p) do
        if c%65536==0 then continue end
        local px,py = l+(i-1)%w,t+math.floor((i-1)/w)
        local dx,dy = math.abs(x-px),math.abs(y-py)
        local dist = if cfg.shape==3 then py-t elseif cfg.shape==2 then dx+dy else math.sqrt(dx*dx+dy*dy)
        range = math.max(range,dist)
        table.insert(spots,{px*32+16,py*32+16,dist})
    end
    made = true
end
weave.on("world.before_players",function()
    if not made then sample() end
    if not made or elapsed<cfg.delay or #spots==0 then return end
    local p = (elapsed-cfg.delay)/cfg.duration
    if p>=1 then table.clear(spots) return end
    local edge = (1-(1-p)^2)*(range+cfg.soft)
    local tint = colors[cfg.color]
    for _,s in ipairs(spots) do
        local u = (edge-s[3])/cfg.soft
        if u<=0 or u>=1 then continue end
        local strength = 4*u*(1-u)
        local dy = (1-u)^2*cfg.lift
        local size = 22+10*u
        quad(s[1],s[2]+dy,size,size,0,tint+math.floor(cfg.alpha*1.5*strength))
        quad(s[1],s[2]+dy-size/2,size,2,0,0xF8FEFF00+math.floor(cfg.alpha*2.55*strength))
    end
    flush()
end)
