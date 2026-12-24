-- id=arghena.map-hook-glow
-- name=Arghena 落钩辉光
-- version=1.0.0
-- default=0

-- 瞄准或实际钩中时，沿命中图块边缘或角色轮廓亮起逐渐移动的光带，松钩后淡出。
local o = weave.options
local cfg = {
    when = o.choice("when", "生效条件", 1, "瞄准和钩中|只看钩中|只看瞄准"),
    target = o.choice("target", "角色目标", 1, "开|关"),
    smooth = o.slider("smooth", "平移时间 (ms)", 85, 0, 500),
    fade = o.slider("fade", "松开淡出 (ms)", 230, 0, 1000),
    glow = o.slider("glow", "辉光宽度", 9, 1, 24),
    outline = o.choice("outline", "边缘形状", 1, "整格|涟漪|短弧"),
    speed = o.slider("speed", "流转速度 (%)", 100, 0, 300),
    alpha = o.slider("alpha", "不透明度 (%)", 82, 5, 100),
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
local function box(x,y,r,w,c)
    quad(x, y - r, 2*r + w, w, 0, c)
    quad(x, y + r, 2*r + w, w, 0, c)
    quad(x - r, y, w, 2*r - w, 0, c)
    quad(x + r, y, w, 2*r - w, 0, c)
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
-- 只有同队、可交互的角色才能成为碰撞目标。按起点到投影的距离选最近的。
local function closest(actors, me, x, y, ex, ey, radius)
    local vx, vy = ex - x, ey - y
    local length = vx*vx + vy*vy
    if length < 0.0001 or bit32.band(me[17], 4) ~= 0 then return end
    local best, which = 2, nil
    for i = 1, #actors, 18 do
        if actors[i] == me[1] or actors[i+14] ~= me[15] or bit32.band(actors[i+16],4) ~= 0 then continue end
        local ax, ay = actors[i+1] - x, actors[i+2] - y
        local u = math.clamp((ax*vx + ay*vy)/length, 0, 1)
        if u < best and (ax-u*vx)^2 + (ay-u*vy)^2 < radius*radius then best, which = u, i end
    end
    if which then return which, x+best*vx, y+best*vy end
end
local function hook(me)
    local dx, dy = aim(me[6])
    local tune, phys = weave.world.tuning(), weave.world.physics()
    local len = math.clamp(tune[2], 0, 8192)
    local origin = math.min(len, 1.5 * phys[1])
    local x, y = me[2]+dx*origin, me[3]+dy*origin
    local ray = weave.map.trace(x, y, me[2]+dx*len, me[3]+dy*len, 1)
    if not ray[1] then return end
    if phys[7] > 0 and bit32.band(me[17], 64) == 0 then
        local a = weave.world.actors()
        local i, hx, hy = closest(a,me,x,y,ray[2],ray[3],phys[1]+2)
        if i then return hx, hy, 4, a[i+1], a[i+2] end
    end
    return ray[2], ray[3], ray[1]
end
local x,y,last,tee,was,previous
local function reset() x,y,last,previous = nil,nil,nil,nil end
weave.on("session.reset", reset)
weave.on("world.after_foreground", function()
    local me = weave.world.actor(weave.game.local_id())
    if not me[1] then reset() return end
    local dt = math.min(0.1, time - (previous or time))
    previous = time
    local px,py,player
    if cfg.when ~= 3 and me[11] == 5 then
        px,py,player = me[12],me[13],me[14] >= 0
    elseif cfg.when ~= 2 then
        local hx,hy,kind,tx,ty = hook(me)
        if kind == 1 or kind == 4 then px,py,player = tx or hx,ty or hy,kind == 4 end
    end
    if px and (not player or cfg.target == 1) then
        if not player and cfg.outline == 1 then px,py = math.floor((px+0.5)/32)*32+16,math.floor((py+0.5)/32)*32+16 end
        local k = if cfg.smooth == 0 or not x or (px-x)^2+(py-y)^2 > 300^2 then 1 else 1 - math.exp(-dt*4000/cfg.smooth)
        x, y = (x or px)*(1-k)+px*k, (y or py)*(1-k)+py*k
        last,tee,was = time,player,me[11] == 5
    end
    if not x then return end
    local fade = if last == time then 1 else math.max(0,1 - (time-last)*1000/math.max(1,cfg.fade))
    if fade == 0 then reset() return end
    local rgb = if was then 0xFFE7A400 else colors[cfg.color]
    local a = math.floor(cfg.alpha*2.55*fade)
    local t = time*cfg.speed/100
    local r = if tee then 24 else 16
    if cfg.outline == 2 then r += 8*(t*1.6%1) end
    for j = 3,1,-1 do
        local w = if j == 1 then 2 else cfg.glow * j/3 + 2
        local c = rgb + (if j == 1 then a else math.floor(a/(3*j)))
        if cfg.outline == 1 and not tee then box(x,y,r,math.min(30,w),c)
        elseif cfg.outline ~= 3 then ring(x,y,r,w,c,26) end
        for i = 0,11 do
            local angle = t*3 + i*0.095
            quad(x+math.cos(angle)*r,y+math.sin(angle)*r,r*0.11,w+0.5,angle+1.5708,0xFFFFFF00+math.floor((c%256)*(i+1)/12))
        end
    end
    flush()
end)
