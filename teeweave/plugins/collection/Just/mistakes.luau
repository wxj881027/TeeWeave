-- id=just.mistakes
-- name=Just 冻结轨迹和失误热区
-- version=2.0.0
-- default=0
-- category=几何辅助
-- description=入水时保留之前的移动路径、起跳位置和出钩线。把反复冻结或死亡的位置叠加成热区。
-- usage=两种视图独立开关。路径遇传送或切换角色时断开，热区可选择记录冻结、死亡或两者。只在当前会话保留，换图后清空。
-- parameters=开启冻结前的轨迹、回看时间 (毫秒)、残留时间 (毫秒)、路径宽度、起跳标记、出钩线、配色、开启失误热区、记录条件、扩散半径 (格)、最深色次数、最大不透明度 (%)、半衰期 (秒，0 为不衰减)、形状
-- tags=jc_freeze_trajectory jc_freeze_heatmap 冻结前的轨迹 冻结和失误热区 just.freeze-path just.heatmap
-- groups=path_on|冻结前的轨迹,heat_on|失误热区
-- conflicts=just.freeze-path,just.heatmap
-- imports=just.freeze-path|past|path_past,just.freeze-path|live|path_live,just.freeze-path|width|path_width,just.freeze-path|jump|path_jump,just.freeze-path|hook|path_hook,just.freeze-path|color|path_color,just.heatmap|events|heat_events,just.heatmap|radius|heat_radius,just.heatmap|saturation|heat_saturation,just.heatmap|alpha|heat_alpha,just.heatmap|decay|heat_decay,just.heatmap|style|heat_style

local o = weave.options
local cfg = {
    path_on = o.choice("path_on", "开启冻结前的轨迹", 1, "开|关"),
    path_past = o.slider("path_past", "回看时间 (毫秒)", 1500, 300, 4000),
    path_live = o.slider("path_live", "残留时间 (毫秒)", 2600, 500, 10000),
    path_width = o.slider("path_width", "路径宽度", 3, 1, 8),
    path_jump = o.choice("path_jump", "起跳标记", 1, "开|关"),
    path_hook = o.choice("path_hook", "出钩线", 1, "最后一次|全程采样|关"),
    path_color = o.choice("path_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    heat_on = o.choice("heat_on", "开启失误热区", 1, "开|关"),
    heat_events = o.choice("heat_events", "记录条件", 1, "冻结和死亡|只冻结|只死亡"),
    heat_radius = o.slider("heat_radius", "扩散半径 (格)", 1, 0, 3),
    heat_saturation = o.slider("heat_saturation", "最深色次数", 5, 1, 20),
    heat_alpha = o.slider("heat_alpha", "最大不透明度 (%)", 63, 10, 100),
    heat_decay = o.slider("heat_decay", "半衰期 (秒，0 为不衰减)", 0, 0, 900),
    heat_style = o.choice("heat_style", "形状", 1, "格子|圆环"),
}

local path, heat = {}, {}
local groups = {path = path, heat = heat}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)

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
local cells,ringKeys,nextIndex,ice,last,dead
local function reset() cells,ringKeys,nextIndex,ice,last,dead={},{},1,{},nil,{} end
reset()
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)
local function power(p) return if heat.decay==0 then p[3] else p[3]*2^(-(time-p[4])/heat.decay) end
local function mark(x,y)
    local bx,by=math.floor(x/32),math.floor(y/32)
    local radius=heat.radius
    for u=-radius,radius do
        for v=-radius,radius do
            local px,py=bx+u,by+v
            local key=py*1048576+px
            local p=cells[key]
            if not p then
                if ringKeys[nextIndex] then cells[ringKeys[nextIndex]]=nil end
                ringKeys[nextIndex]=key
                nextIndex=nextIndex%1024+1
                p={px*32+16,py*32+16,0,time}
                cells[key]=p
            end
            p[3],p[4]=math.min(100,power(p)+1/(1+2*(u*u+v*v))),time
        end
    end
end
local function track(tick, swapped, a, ice)
    if not a[1] then samples,previous={},nil return end
    if swapped or lastId~=a[1] or previous and tick<previous.tick then clear() end
    lastId=a[1]
    if previous and previous.tick==tick then return end
    local jumping=previous and ((bit32.band(previous.bits,2)==0 and bit32.band(a[10],2)~=0)
        or (bit32.band(previous.bits,1)==0 and a[10]%2==1 and a[5]<-2))
    local broken=not previous or (a[2]-previous.x)^2+(a[3]-previous.y)^2>256^2
    local p={x=a[2],y=a[3],tick=tick,bits=a[10],jump=jumping,cut=broken,h=a[11]>0,hx=a[12],hy=a[13]}
    local clock=weave.world.clock()
    while #samples>0 and (tick-samples[1].tick>clock[2]*path.past/1000 or #samples>=256) do table.remove(samples,1) end
    if not ice or not frost then table.insert(samples,p) end
    if ice and not frost and #samples>1 then
        trail,samples,stamp=samples,{},time
    end
    frost,previous=ice,p
end
local function tally(tick, id, a, now)
    if last and tick<last then reset() end
    last=tick
    if a[1] then
        if heat.events~=3 and now and not ice[id] then mark(a[2],a[3]) end
        ice[id]=now
    else ice[id]=nil end
    if heat.events==2 or id<0 then return end
    local events=weave.world.objects(4)
    for i=1,#events,4 do
        if events[i]==4 and events[i+3]==id and dead[id]~=tick then
            dead[id]=tick
            ice[id]=false
            mark(events[i+1],events[i+2])
        end
    end
end
weave.on("options.changed", function(key)
    if key == "path_on" then clear() end
    if key == "heat_on" then reset() end
end)
weave.on("game.map_ready", clear)
weave.on("tick", function(tick, swapped)
    if path.on ~= 1 and heat.on ~= 1 then return end
    local id = weave.game.local_id()
    local a = weave.world.actor(id)
    local now = a[1] and frozen(a, 1, tick)
    if path.on == 1 then track(tick, swapped, a, now) end
    if heat.on == 1 then tally(tick, id, a, now) end
end)
local function drawPath()
    if #trail<2 then return end
    local fade=math.min(1,3*(1-(time-stamp)*1000/path.live))
    if fade<=0 then table.clear(trail) return end
    local beam
    for i,p in ipairs(trail) do
        local gain=math.floor((35+i/#trail*207)*fade)
        if i>1 and not p.cut then
            local q=trail[i-1]
            stroke(q.x,q.y,p.x,p.y,path.width,colors[path.color]+gain)
        end
        if p.jump and path.jump==1 then ring(p.x,p.y,7,2,0xFFCF6700+gain,14) end
        if p.h then
            beam=p
            if path.hook==2 and i%3==0 then stroke(p.x,p.y,p.hx,p.hy,1,0xFAF8FF00+math.floor(gain*0.3)) end
        end
    end
    if beam and path.hook~=3 then
        stroke(beam.x,beam.y,beam.hx,beam.hy,1.8,0xFFC57B00+math.floor(190*fade))
        quad(beam.hx,beam.hy,7,7,0.785,0xFFC57B00+math.floor(220*fade))
    end
    local endPoint=trail[#trail]
    ring(endPoint.x,endPoint.y,18,2,0xFF688A00+math.floor(fade*212),22)
end
local function drawHeat()
    local bounds=weave.world.bounds()
    if not bounds[1] then return end
    local drawn=0
    for _,p in pairs(cells) do
        if p[1]<bounds[1]-32 or p[2]<bounds[2]-32 or p[1]>bounds[3]+32 or p[2]>bounds[4]+32 then continue end
        local u=math.min(1,power(p)/heat.saturation)
        if u<0.005 then continue end
        local color=0xFF003300+math.floor(200-165*u)*65536+math.floor(2.55*heat.alpha*math.sqrt(u))
        if heat.style==1 then
            quad(p[1],p[2],31.5,31.5,0,color)
        else
            ring(p[1],p[2],6+u*10,2+3*u,color,14)
            drawn+=1
            if drawn>=128 then break end
        end
    end
end

weave.on("world.after_foreground", function()
    if heat.on == 1 then drawHeat() end
    if path.on == 1 then drawPath() end
    flush()
end)
