-- id=best.blast
-- name=Best 榴弹巨型爆炸
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 爆炸事件触发冲击环、发光火球和上升的蘑菇云。可选近距离镜头震动。
-- 操作 事件数据无法区分所有爆炸来源。震动默认关闭，需授权镜头并手动调高强度。
local o = weave.options
local cfg = {
    scale = o.slider("scale", "特效比例 (%)", 100, 20, 250),
    life = o.slider("life", "持续时间 (毫秒)", 1200, 400, 2400),
    shake = o.slider("shake", "震动 (%)", 0, 0, 180),
    ash = o.slider("ash", "烟团数量", 26, 6, 48),
    light = o.slider("light", "火球亮度 (%)", 80, 0, 100),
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

local blasts,last,age={},nil,0
weave.on("session.reset",function() blasts,last,age={},nil,0 end)
weave.on("tick",function(t)
    if last==t then return end
    last=t
    local events=weave.world.objects(4)
    for i=1,#events,4 do
        if events[i]==2 then
            if #blasts>=6 then table.remove(blasts,1) end
            table.insert(blasts,{events[i+1],events[i+2],0})
        end
    end
end)
weave.on("frame",function(dt)
    age+=dt
    for i=#blasts,1,-1 do
        local b=blasts[i]
        b[3]+=dt*1000/cfg.life
        if b[3]>=1 then table.remove(blasts,i) end
    end
end)
if weave.allowed("camera.control") then
    weave.on("camera.update",function(x,y,_,spec)
        if cfg.shake==0 or spec then return end
        local amp=0
        for _,b in ipairs(blasts) do
            local dist=math.sqrt((b[1]-x)^2+(b[2]-y)^2)
            amp=math.max(amp,(1-dist/730)*math.max(0,1-b[3]*3)^2)
        end
        if amp>0 then weave.camera.pan(amp*cfg.shake*0.09*math.sin(age*109),amp*cfg.shake*0.12*math.cos(age*86)) end
    end)
end
weave.on("world.after_foreground",function()
    for _,b in ipairs(blasts) do
        local x,y,u=b[1],b[2],b[3]
        local scale=cfg.scale/100
        local k=(1-(1-u)^4)*scale
        local high=y-(44+136*u)*k
        local fade=cfg.alpha*math.min(1,2.8*(1-u))
        local hot=math.max(0,1-u*1.8)
        glow(x,y,165*k,120*k,0xFF952400,hot*cfg.light*2.55,36)
        if u<0.62 then
            ring(x,y,(38+300*u)*scale,2+10*(1-u),0xFFDC9200+math.floor((1-u/0.62)*fade*2.4),44)
        end
        for j=1,10 do
            local v=j/10
            glow(x+math.sin(j*2+u)*k*10,y+(high-y)*v,30*k,42*k,0x553B3300,fade*1.4,12)
        end
        for j=1,cfg.ash do
            local angle=j*2.4+u
            local puff=(23+(j*23%29))*k
            local px=x+math.cos(angle)*(34+(j*7%41))*k
            local py=high+math.sin(angle)*21*k
            glow(px,py,puff,puff*0.8,0x523F3C00,fade*1.3,12)
            if hot>0 then glow(px,py+puff*0.26,puff*0.91,puff*0.63,0xFFC74200,hot*cfg.light*2.5,10) end
        end
    end
    paint()
    flush()
end)
