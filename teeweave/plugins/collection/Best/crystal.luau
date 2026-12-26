-- id=best.crystal
-- name=Best 水晶光束
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=沿激光和散弹枪光束切分交错的水晶棱面，支持色相滚动。
-- usage=用激光或射出光束的霰弹枪开火，选择想要覆盖的武器。可调棱面风格、配色、间距和滚动速度。
-- parameters=光束风格、辉光配色、覆盖类型、晶体间距、截面宽度、色彩速度、不透明度 (%)
-- tags=bc_laser_glow

local o = weave.options
local cfg = {
    mode = o.choice("mode", "光束风格", 1, "水晶|经典|棱镜|脉冲"),
    color = o.choice("color", "辉光配色", 1, "冰蓝|橙红|青绿|紫罗兰"),
    which = o.choice("which", "覆盖类型", 1, "两者|激光|散弹枪"),
    spacing = o.slider("spacing", "晶体间距", 22, 8, 64),
    size = o.slider("size", "截面宽度", 8, 2, 28),
    speed = o.slider("speed", "色彩速度", 4, 0, 20),
    opacity = o.slider("opacity", "不透明度 (%)", 84, 0, 100),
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
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

weave.on("world.before_players", function()
    local a = weave.world.objects(1)
    for i = 1, #a, 8 do
        local kind = a[i + 6]
        if kind > 1 or cfg.which == 2 and kind == 1 or cfg.which == 3 and kind ~= 1 then continue end
        local x, y, bx, by = a[i + 1], a[i + 2], a[i + 3], a[i + 4]
        local dx, dy = bx - x, by - y
        local len = math.sqrt(dx * dx + dy * dy)
        if len < 1 then continue end
        local n = math.clamp(math.ceil(len / cfg.spacing), 1, 80)
        if cfg.mode ~= 1 then
            local col = ({0x78C8FF00,0xFF845600,0x66FFF000,0xAE86FF00})[cfg.color]
            if cfg.mode == 3 then
                for j = 1,n do
                    local t = (j-1)/n
                    local c = hue(t+time*cfg.speed/25)
                    stroke(x+dx*t,y+dy*t,x+dx*j/n,y+dy*j/n,cfg.size*1.6,c+math.floor(cfg.opacity*0.8))
                    stroke(x+dx*t,y+dy*t,x+dx*j/n,y+dy*j/n,cfg.size*0.6,c+math.floor(cfg.opacity*2.2))
                end
            else
                local scale = if cfg.mode == 4 then 1+math.sin(time*cfg.speed*2)*0.37 else 1
                for j = 1,5 do stroke(x,y,bx,by,cfg.size*j*0.42*scale,col+math.floor(cfg.opacity*1.25/j)) end
            end
            continue
        end
        local nx, ny = -dy / len * cfg.size, dx / len * cfg.size
        for j = 1, n do
            local u = (j - 1) / n
            local r, g = x + dx * u, y + dy * u
            local tx, ty = r + dx / n, g + dy / n
            local col = hue(time * cfg.speed * 0.055 + u * 0.8)
            for s = -1, 1, 2 do
                local cx, cy = (tx + r + s * nx) / 2, (ty + g + s * ny) / 2
                stroke(r, g, cx, cy, 2, col + math.floor(cfg.opacity * 2.55))
                stroke(cx, cy, tx, ty, 1.8, col + math.floor(cfg.opacity * 1.65))
            end
        end
    end
    flush()
end)
