-- id=just.heatmap
-- name=Just 冻结和失误热区
-- version=1.0.0
-- default=0

-- 把自己反复入水或死亡的位置叠加在地图格上。越集中的位置越偏红，范围和衰减可调。
-- 操作 最多保留 1024 格。换图、退出或重载时清空，默认不读写本地文件。
local o = weave.options
local cfg = {
    events = o.choice("events", "记录条件", 1, "冻结和死亡|只冻结|只死亡"),
    radius = o.slider("radius", "扩散半径 (格)", 1, 0, 3),
    saturation = o.slider("saturation", "最深色次数", 5, 1, 20),
    alpha = o.slider("alpha", "最大不透明度 (%)", 63, 10, 100),
    decay = o.slider("decay", "半衰期 (秒，0 为不衰减)", 0, 0, 900),
    style = o.choice("style", "形状", 1, "格子|圆环"),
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local cells,ringKeys,nextIndex,ice,last,dead
local function reset() cells,ringKeys,nextIndex,ice,last,dead={},{},1,{},nil,{} end
reset()
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)
local function power(p) return if cfg.decay==0 then p[3] else p[3]*2^(-(time-p[4])/cfg.decay) end
local function mark(x,y)
    local bx,by=math.floor(x/32),math.floor(y/32)
    local radius=cfg.radius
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
weave.on("tick",function(tick)
    local id=weave.game.local_id()
    if last and tick<last then reset() end
    last=tick
    local a=weave.world.actor(id)
    if a[1] then
        local now=frozen(a,1,tick)
        if cfg.events~=3 and now and not ice[id] then mark(a[2],a[3]) end
        ice[id]=now
    else ice[id]=nil end
    if cfg.events==2 or id<0 then return end
    local events=weave.world.objects(4)
    for i=1,#events,4 do
        if events[i]==4 and events[i+3]==id and dead[id]~=tick then
            dead[id]=tick
            ice[id]=false
            mark(events[i+1],events[i+2])
        end
    end
end)
weave.on("world.after_foreground",function()
    local bounds=weave.world.bounds()
    if not bounds[1] then return end
    local drawn=0
    for _,p in pairs(cells) do
        if p[1]<bounds[1]-32 or p[2]<bounds[2]-32 or p[1]>bounds[3]+32 or p[2]>bounds[4]+32 then continue end
        local u=math.min(1,power(p)/cfg.saturation)
        if u<0.005 then continue end
        local color=0xFF003300+math.floor(200-165*u)*65536+math.floor(2.55*cfg.alpha*math.sqrt(u))
        if cfg.style==1 then
            quad(p[1],p[2],31.5,31.5,0,color)
        else
            ring(p[1],p[2],6+u*10,2+3*u,color,14)
            drawn+=1
            if drawn>=128 then break end
        end
    end
    flush()
end)
