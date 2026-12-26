-- id=qm.dummy-link
-- name=Qm 分身距离线
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=在主身和分身之间画线，两个连接不在同一片可见区域时改用各自的快照。
-- usage=连接分身后生效。距离较远时两边的快照可能有时间差。按需要调整线型、宽度和透明度。
-- parameters=连接样式、线宽、变色距离（格）、不透明度 (%)
-- tags=qm_dummy_distance_link

local o = weave.options
local cfg = {
    style = o.choice("style", "连接样式", 1, "实线|虚线|流光|水滴"),
    width = o.slider("width", "线宽", 2, 1, 9),
    range = o.slider("range", "变色距离（格）", 12, 1, 80),
    opacity = o.slider("opacity", "不透明度 (%)", 75, 5, 100),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local function position(id, conn)
    local p = weave.world.actor(id)
    if #p > 0 then return p[2], p[3] end
    local snap = weave.game.snapshot(conn)
    for i = 3, #snap, 9 do
        if snap[i] == snap[2] then return snap[i + 1], snap[i + 2] end
    end
end
weave.on("world.before_players", function()
    local clock = weave.world.clock()
    if #clock == 0 or clock[4] < 0 or clock[5] < 0 then return end
    local x, y = position(clock[4], 0)
    local a, b = position(clock[5], 1)
    if not x or not a then return end
    local dx, dy = a - x, b - y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 2 then return end
    local tint = if dist > cfg.range * 32 then 0xFFA36100 else 0x6BECE500
    local color = tint + math.floor(cfg.opacity * 2.55)
    if cfg.style == 1 then
        stroke(x, y, a, b, cfg.width, color)
    elseif cfg.style == 4 then
        local nx,ny = -dy/dist,dx/dist
        local points = math.clamp(math.ceil(dist/8),12,120)
        local rad = math.min(dist*0.15,5+cfg.width)
        for j = 1,points do
            local t = (j-0.5)/points
            local w = math.max(1,math.sqrt(t)*(1-t)*rad*4)
            stroke(x+dx*t-nx*w,y+dy*t-ny*w,x+dx*t+nx*w,y+dy*t+ny*w,dist/points+0.7,color)
        end
    else
        local pattern = math.max(18, dist / 160)
        local phase = if cfg.style == 3 then (time * 30) % pattern else 0
        for n = phase - pattern, dist, pattern do
            local from, to = math.max(0, n / dist), math.clamp((n + pattern * 0.62) / dist, 0, 1)
            if to > from then stroke(x + dx * from, y + dy * from, x + dx * to, y + dy * to, cfg.width, color) end
        end
    end
    flush()
end)
