-- id=best.gathered-energy
-- name=Best 钩中聚能
-- version=1.0.0
-- default=0

-- 钩中另一名角色时让光点沿螺旋线聚向自身，松钩后光点扩散消散。
local o = weave.options
local cfg = {
    count = o.slider("count", "能量微粒", 28, 6, 100),
    aura = o.choice("aura", "光环", 1, "开|关"),
    burst = o.choice("burst", "释放爆发", 1, "开|关"),
    rate = o.slider("rate", "速度 (%)", 100, 15, 300),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local held,last,x,y
weave.on("session.reset",function() held,last = nil,nil end)
weave.on("world.after_players",function()
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then last,held = nil,nil return end
    local active = a[11] == 5 and a[14] >= 0
    local rgb = colors[cfg.color]
    if active then
        held = held or time
        last,x,y = time,a[2],a[3]
    else
        held = nil
        if cfg.burst == 2 or not last or time-last > 0.55 then return end
    end
    local t = time*cfg.rate*0.01
    local fade = if active then math.min(1,(time-held)*4) else 1-(time-last)/0.55
    for j = 1,cfg.count do
        local f = (j*0.618-t*0.91)%1
        local angle = j*2.4+t*1.9+f*1.2
        local r = 19+f*79*(if active then 1 else 1-fade)+110*(if active then 0 else 1-fade)
        local px,py = x+r*math.cos(angle),y+r*math.sin(angle)
        quad(px,py,6+4*f,5,angle,rgb+math.floor(45*fade))
        quad(px,py,4.5,1.8,angle,rgb+math.floor(233*fade))
    end
    if cfg.aura == 1 then
        ring(x,y,24+math.sin(t*7)*3,2,rgb+math.floor(175*fade),24)
        for j = 1,28 do
            local a,b = j*math.pi/14,(j+1)*math.pi/14
            stroke(x+34*math.cos(a),y+17+6*math.sin(a),x+34*math.cos(b),y+17+6*math.sin(b),1.6,rgb+math.floor(160*fade))
        end
    end
    flush()
end)
