-- id=just.freeze-path
-- name=Just 冻结前的轨迹
-- version=1.0.0
-- default=0

-- 刚被冻结时短暂保留入水前的移动路径、起跳位置和出钩线。遇到传送或切换控制对象时断开。
-- 操作 用当前角色可见的快照记录，最多保留 256 个采样点，不写入回放。
local o = weave.options
local cfg = {
    past = o.slider("past", "回看时间 (毫秒)", 1500, 300, 4000),
    live = o.slider("live", "残留时间 (毫秒)", 2600, 500, 10000),
    width = o.slider("width", "路径宽度", 3, 1, 8),
    jump = o.choice("jump", "起跳标记", 1, "开|关"),
    hook = o.choice("hook", "出钩线", 1, "最后一次|全程采样|关"),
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
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local samples,trail,lastId,previous,frost,stamp = {},{},nil,nil,false,-100
local function clear()
    samples,trail,lastId,previous,frost,stamp = {},{},nil,nil,false,-100
end
weave.on("session.reset",clear)
weave.on("game.death",function(victim)
    if victim==lastId then samples,previous={},nil end
end)
weave.on("tick",function(tick,swapped)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then samples,previous={},nil return end
    if swapped or lastId~=a[1] or previous and tick<previous.tick then clear() end
    lastId=a[1]
    if previous and previous.tick==tick then return end
    local ice=frozen(a,1,tick)
    local jumping=previous and ((bit32.band(previous.bits,2)==0 and bit32.band(a[10],2)~=0)
        or (bit32.band(previous.bits,1)==0 and a[10]%2==1 and a[5]<-2))
    local broken=not previous or (a[2]-previous.x)^2+(a[3]-previous.y)^2>256^2
    local p={x=a[2],y=a[3],tick=tick,bits=a[10],jump=jumping,cut=broken,h=a[11]>0,hx=a[12],hy=a[13]}
    local clock=weave.world.clock()
    while #samples>0 and (tick-samples[1].tick>clock[2]*cfg.past/1000 or #samples>=256) do table.remove(samples,1) end
    if not ice or not frost then table.insert(samples,p) end
    if ice and not frost and #samples>1 then
        trail,samples,stamp=samples,{},time
    end
    frost,previous=ice,p
end)
weave.on("world.after_foreground",function()
    if #trail<2 then return end
    local fade=math.min(1,3*(1-(time-stamp)*1000/cfg.live))
    if fade<=0 then table.clear(trail) return end
    local beam
    for i,p in ipairs(trail) do
        local gain=math.floor((35+i/#trail*207)*fade)
        if i>1 and not p.cut then
            local q=trail[i-1]
            stroke(q.x,q.y,p.x,p.y,cfg.width,colors[cfg.color]+gain)
        end
        if p.jump and cfg.jump==1 then ring(p.x,p.y,7,2,0xFFCF6700+gain,14) end
        if p.h then
            beam=p
            if cfg.hook==2 and i%3==0 then stroke(p.x,p.y,p.hx,p.hy,1,0xFAF8FF00+math.floor(gain*0.3)) end
        end
    end
    if beam and cfg.hook~=3 then
        stroke(beam.x,beam.y,beam.hx,beam.hy,1.8,0xFFC57B00+math.floor(190*fade))
        quad(beam.hx,beam.hy,7,7,0.785,0xFFC57B00+math.floor(220*fade))
    end
    local endPoint=trail[#trail]
    ring(endPoint.x,endPoint.y,18,2,0xFF688A00+math.floor(fade*212),22)
    flush()
end)
