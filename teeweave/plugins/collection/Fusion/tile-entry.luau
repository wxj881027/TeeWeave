-- id=fusion.tile-entry
-- name=Fusion 视野入场动画
-- version=1.1.0
-- default=0
-- category=地图
-- description=镜头移动或缩放时，对刚进入视野的实体格做淡入、错码或拼合动画。
-- usage=绘制附加动画，底层地图保持可见。视野超过 8192 格时暂停以控制负载。
-- parameters=入场方式、动画速度 (%)、拼合距离 (格)、错码间隔 (ms)、同时绘制上限、配色、不透明度 (%)
-- tags=fc_tile_animations

local o = weave.options
local cfg = {
    style = o.choice("style", "入场方式", 1, "淡入|错码|拼合"),
    speed = o.slider("speed", "动画速度 (%)", 100, 10, 400),
    distance = o.slider("distance", "拼合距离 (格)", 6, 1, 16),
    interval = o.slider("interval", "错码间隔 (ms)", 45, 10, 250),
    limit = o.slider("limit", "同时绘制上限", 320, 32, 1100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local previous,entries
local function reset()
    previous=nil
    entries={}
end
reset()
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)
local function update()
    local b=weave.world.bounds()
    if not b[1] then return end
    local l,t,r,d=math.floor(b[1]/32),math.floor(b[2]/32),math.floor(b[3]/32),math.floor(b[4]/32)
    local w,h=r-l+1,d-t+1
    if w*h>8192 or w<1 or h<1 then
        if previous then reset() end
        return
    end
    local was=previous
    if was and was[1]==l and was[2]==t and was[3]==r and was[4]==d then return end
    previous={l,t,r,d}
    local grid=weave.map.region(l,t,w,h,0)
    if #grid~=w*h then return end
    local made=0
    for j,k in ipairs(grid) do
        if k==0 then continue end
        local x,y=l+(j-1)%w,t+math.floor((j-1)/w)
        if was and x>=was[1] and x<=was[3] and y>=was[2] and y<=was[4] then continue end
        local seed=(x*1283+y*4651)%2017
        entries[#entries+1]={x=x*32+16,y=y*32+16,seed=seed,start=time+seed%13*0.006}
        made+=1
        if made>=cfg.limit then break end
    end
    if #entries>cfg.limit then
        local fresh=table.create(cfg.limit)
        table.move(entries,#entries-cfg.limit+1,#entries,1,fresh)
        entries=fresh
    end
end
weave.on("world.after_background",function()
    update()
    local tint=colors[cfg.color]
    for i=#entries,1,-1 do
        local e=entries[i]
        local u=(time-e.start)*cfg.speed/48
        if u>=1 or i>cfg.limit then entries[i]=entries[#entries] entries[#entries]=nil continue end
        if u<0 then continue end
        local alpha=math.floor((1-u)*cfg.alpha*2.51)
        local size=32
        local x,y=e.x,e.y
        if cfg.style==3 then
            y-=32*cfg.distance*(1-u)^3
            size=16+16*u
        elseif cfg.style==2 then
            local glitch=e.seed+math.floor((time-e.start)*1000/cfg.interval)
            x+=((glitch*71)%19-9)*(1-u)
            quad(x+(glitch*17)%15-7,y+glitch%21-10,32,5,0,0xFD4F9100+alpha)
        end
        quad(x,y,size,size,0,tint+math.floor(alpha*0.55))
        quad(x,y-size*0.5,size,2,0,tint+alpha)
    end
    flush()
end)
