-- id=arghena.muzzle-trail
-- name=Arghena 枪口弹道拖尾
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=按快照与调参区的抛物线重建手枪、散弹枪弹丸尾迹。
-- usage=使用手枪或霰弹枪开火。选择是否覆盖其他玩家，可分别控制拖尾长短、粗细和淡出。仅显示当前可见弹丸。
-- parameters=显示对象、长度、粗细、透明渐变、宽度收尖、采样、不透明度 (%)、配色
-- tags=tc_weapon_muzzle_trail

local o = weave.options
local cfg = {
    others = o.choice("others", "显示对象", 1, "自己|所有人"),
    length = o.slider("length", "长度", 18, 4, 80),
    width = o.slider("width", "粗细", 4, 1, 18),
    fade = o.choice("fade", "透明渐变", 1, "开|关"),
    taper = o.choice("taper", "宽度收尖", 1, "开|关"),
    quality = o.choice("quality", "采样", 1, "标准|低开销"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 0, 100),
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
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

weave.on("world.before_players", function()
    local p, t = weave.world.objects(2), weave.world.clock()
    local me = weave.game.local_id()
    for i = 1, #p, 12 do
        if p[i + 6] ~= 1 and p[i + 6] ~= 2 then continue end
        if cfg.others == 1 and (p[i + 7] ~= me or me < 0) then continue end
        local age = (t[1] - 1 + t[3] - p[i + 5]) / t[2]
        if age <= 0 or age > 8 then continue end
        local x, y = at(p, i, age)
        local span = math.min(age, cfg.length * 0.003)
        local segments = if cfg.quality == 2 then 3 else 12
        for j = 1, segments do
            local a, b = at(p, i, age - span * j / segments)
            local strength = 1 - (j - 1) / segments
            stroke(x, y, a, b, cfg.width * (if cfg.taper == 1 then strength else 1),
                colors[cfg.color] + math.floor(cfg.alpha * 2.55 * (if cfg.fade == 1 then strength else 1)))
            x, y = a, b
        end
    end
    flush()
end)
