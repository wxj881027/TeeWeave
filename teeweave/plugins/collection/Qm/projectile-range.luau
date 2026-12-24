-- id=qm.projectile-range
-- name=Qm 弹体与爆炸范围
-- version=1.0.0
-- default=0

-- 按当前快照计算子弹、榴弹、冰冻弹轨迹段，显示榴弹内外圈和激光接触带。
local o = weave.options
local cfg = {
    bomb = o.choice("bomb", "榴弹范围", 1, "内外圈|外圈|关"),
    freeze = o.choice("freeze", "冻结弹", 1, "开|关"),
    beam = o.choice("beam", "激光范围", 1, "开|关"),
    alpha = o.slider("alpha", "不透明度 (%)", 75, 5, 100),
    width = o.slider("width", "线宽", 1, 1, 4),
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
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end
weave.on("world.after_foreground", function()
    local clock, p = weave.world.clock(), weave.world.objects(2)
    if not clock[1] then return end
    local alpha, w = math.floor(cfg.alpha * 2.55), cfg.width
    local area = weave.world.bounds()
    for i = 1, #p, 12 do
        local t = (clock[1] - 1 + clock[3] - p[i+5])/clock[2]
        if t < 0 or t > 20 then continue end
        local x,y = at(p,i,t)
        if x < area[1]-150 or x > area[3]+150 or y < area[2]-150 or y > area[4]+150 then continue end
        local a,b = at(p,i,math.max(0,t-1/clock[2]))
        stroke(a,b,x,y,w+1,0xFFC15D00+alpha)
        if p[i+9] == 1 and cfg.freeze == 1 then ring(x,y,29,w,0x8BD8FF00+alpha,18) end
        if p[i+8] == 1 and cfg.bomb ~= 3 then
            ring(x,y,135,w,0xFF995900+alpha,38)
            if cfg.bomb == 1 then ring(x,y,48,w,0xFF576F00+alpha,22) end
        end
    end
    if cfg.beam == 1 then
        local beams = weave.world.objects(1)
        for i = 1,#beams,8 do
            local ax,ay,bx,by = beams[i+1], beams[i+2], beams[i+3], beams[i+4]
            local angle = math.atan2(by-ay,bx-ax)
            local dx,dy = math.cos(angle)*28, math.sin(angle)*28
            for s = -1,1,2 do
                stroke(ax+s*dy,ay-s*dx,bx+s*dy,by-s*dx,w,0x72C7FF00+alpha)
            end
        end
    end
    flush()
end)
