-- id=best.rockets
-- name=Best 榴弹辉光和爆炸
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=给飞行中的榴弹叠加可变色辉光，在爆炸点绘制冲击环、闪光和烟灰。可选镜头震动。
-- usage=飞行和爆炸分别开关。爆炸事件可能包含其他来源。镜头震动默认关闭，要使用时需另授权相机并手动调高强度。
-- parameters=开启飞行辉光、模式、亮度 (%)、半径、配色、开启爆炸特效、特效比例 (%)、持续时间 (毫秒)、震动 (%)、烟团数量、火球亮度 (%)、不透明度 (%)
-- tags=bc_rocket_glow bc_meme_nuke_explosion 榴弹辉光 榴弹巨型爆炸 best.rocket-glow best.blast
-- permissions=camera.control
-- groups=aura_on|飞行辉光,blast_on|爆炸特效
-- needs=blast_shake|camera.control
-- conflicts=best.rocket-glow,best.blast
-- imports=best.rocket-glow|mode|aura_mode,best.rocket-glow|power|aura_power,best.rocket-glow|size|aura_size,best.rocket-glow|color|aura_color,best.blast|scale|blast_scale,best.blast|life|blast_life,best.blast|shake|blast_shake,best.blast|ash|blast_ash,best.blast|light|blast_light,best.blast|alpha|blast_alpha

local o = weave.options
local cfg = {
    aura_on = o.choice("aura_on", "开启飞行辉光", 1, "开|关"),
    aura_mode = o.choice("aura_mode", "模式", 1, "经典|棱镜|脉冲|水晶"),
    aura_power = o.slider("aura_power", "亮度 (%)", 50, 0, 100),
    aura_size = o.slider("aura_size", "半径", 22, 7, 65),
    aura_color = o.choice("aura_color", "配色", 2, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    blast_on = o.choice("blast_on", "开启爆炸特效", 1, "开|关"),
    blast_scale = o.slider("blast_scale", "特效比例 (%)", 100, 20, 250),
    blast_life = o.slider("blast_life", "持续时间 (毫秒)", 1200, 400, 2400),
    blast_shake = o.slider("blast_shake", "震动 (%)", 0, 0, 180),
    blast_ash = o.slider("blast_ash", "烟团数量", 26, 6, 48),
    blast_light = o.slider("blast_light", "火球亮度 (%)", 80, 0, 100),
    blast_alpha = o.slider("blast_alpha", "不透明度 (%)", 80, 4, 100),
}

local aura, blast = {}, {}
local groups = {aura = aura, blast = blast}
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local blasts,last,age={},nil,0
weave.on("session.reset",function() blasts,last,age={},nil,0 end)
weave.on("options.changed", function(key)
    if key == "blast_on" then table.clear(blasts) last = nil end
end)
weave.on("tick",function(t)
    if blast.on ~= 1 then return end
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
        b[3]+=dt*1000/blast.life
        if b[3]>=1 then table.remove(blasts,i) end
    end
end)
if weave.allowed("camera.control") then
    weave.on("camera.update",function(x,y,_,spec)
        if blast.on ~= 1 or blast.shake==0 or spec then return end
        local amp=0
        for _,b in ipairs(blasts) do
            local dist=math.sqrt((b[1]-x)^2+(b[2]-y)^2)
            amp=math.max(amp,(1-dist/730)*math.max(0,1-b[3]*3)^2)
        end
        if amp>0 then weave.camera.pan(amp*blast.shake*0.09*math.sin(age*109),amp*blast.shake*0.12*math.cos(age*86)) end
    end)
end
weave.on("world.after_foreground",function()
    for _,b in ipairs(blasts) do
        local x,y,u=b[1],b[2],b[3]
        local scale=blast.scale/100
        local k=(1-(1-u)^4)*scale
        local high=y-(44+136*u)*k
        local fade=blast.alpha*math.min(1,2.8*(1-u))
        local hot=math.max(0,1-u*1.8)
        glow(x,y,165*k,120*k,0xFF952400,hot*blast.light*2.55,36)
        if u<0.62 then
            ring(x,y,(38+300*u)*scale,2+10*(1-u),0xFFDC9200+math.floor((1-u/0.62)*fade*2.4),44)
        end
        for j=1,10 do
            local v=j/10
            glow(x+math.sin(j*2+u)*k*10,y+(high-y)*v,30*k,42*k,0x553B3300,fade*1.4,12)
        end
        for j=1,blast.ash do
            local angle=j*2.4+u
            local puff=(23+(j*23%29))*k
            local px=x+math.cos(angle)*(34+(j*7%41))*k
            local py=high+math.sin(angle)*21*k
            glow(px,py,puff,puff*0.8,0x523F3C00,fade*1.3,12)
            if hot>0 then glow(px,py+puff*0.26,puff*0.91,puff*0.63,0xFFC74200,hot*blast.light*2.5,10) end
        end
    end
    paint()
    flush()
end)
weave.on("world.before_players", function()
    if aura.on ~= 1 then return end
    local time = age
    local p, t = weave.world.objects(2), weave.world.clock()
    for i = 1, #p, 12 do
        if p[i + 6] ~= 3 then continue end
        local age = (t[1] - 1 + t[3] - p[i + 5]) / t[2]
        if age < 0 or age > 10 then continue end
        local x, y = at(p, i, age)
        local r = aura.size * (if aura.mode == 3 then 1 + 0.24 * math.sin(time * 13) else 1)
        for j = 1, 6 do
            local col = if aura.mode == 2 then hue(time * 0.5 + j / 10) else colors[aura.color]
            local size = r * j / 6
            if aura.mode == 4 then quad(x, y, size * 1.4, size * 1.4, time + j * 0.37, col + math.floor(aura.power * 0.46))
            else d.rect(x - size, y - size, 2 * size, 2 * size, col + math.floor((7 - j) * aura.power * 0.14), size) end
        end
    end
    flush()
end)
