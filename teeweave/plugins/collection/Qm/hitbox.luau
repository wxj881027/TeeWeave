-- id=qm.hitbox
-- name=Qm 碰撞范围
-- version=1.0.0
-- default=0

-- 按角色位置显示碰撞圈、冻结中心、死亡采样点、锤子作用区和拾取范围。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|同队|所有人"),
    shape = o.choice("shape", "角色几何", 1, "圆与方框|只画圆|只画方框|关"),
    samples = o.choice("samples", "中心和采样点", 1, "开|关"),
    hammer = o.choice("hammer", "锤击与钩头", 1, "开|关"),
    pickup = o.choice("pickup", "拾取物", 1, "开|关"),
    alpha = o.slider("alpha", "不透明度 (%)", 78, 10, 100),
    width = o.slider("width", "线宽", 1, 1, 4),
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
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
weave.on("world.after_foreground", function()
    local clock, phys = weave.world.clock(), weave.world.physics()
    local me = weave.world.actor(weave.game.local_id())
    local actors, side = weave.world.actors(), phys[1]
    local alpha, w = math.floor(cfg.alpha * 2.55), cfg.width
    local bounds = weave.world.bounds()
    if #bounds < 4 then return end
    for i = 1, #actors, 18 do
        local id, x, y = actors[i], actors[i+1], actors[i+2]
        if cfg.scope == 1 and id ~= me[1] then continue end
        if cfg.scope == 2 and id ~= clock[4] and id ~= clock[5] then continue end
        if cfg.scope == 3 and actors[i+14] ~= me[15] then continue end
        if x < bounds[1]-96 or x > bounds[3]+96 or y < bounds[2]-96 or y > bounds[4]+96 then continue end
        local c = colors[cfg.color] + alpha
        if cfg.shape <= 2 then ring(x,y,side,w,c,24) end
        if cfg.shape == 1 or cfg.shape == 3 then box(x,y,side/2,w,c) end
        if cfg.samples == 1 then
            local tile = weave.map.tile(x,y)
            local sw = weave.map.region(math.floor(x/32), math.floor(y/32),1,1,1)
            local function ice(t) return t == 9 or t == 12 or t == 144 end
            local hit = ice(tile[1]) or ice(tile[3]) or (sw[1] and ice(sw[1] % 256))
            local col = if hit then 0x41DEFFFF else 0x87CEEB00 + alpha
            quad(x,y,8,2,0,col)
            quad(x,y,2,8,0,col)
            for dx = -1, 1, 2 do
                for dy = -1, 1, 2 do
                    local ax, ay = x + dx*side/3, y + dy*side/3
                    local p = weave.map.tile(ax,ay)
                    local death = p[1] == 2 or p[3] == 2
                    quad(ax,ay,if death then 6 else 3,if death then 6 else 3,0.785,0xFF516B00+alpha)
                end
            end
        end
        if cfg.hammer == 1 then
            if actors[i+7] == 0 then
                local dx, dy = math.cos(actors[i+5]), math.sin(actors[i+5])
                if id == me[1] then dx, dy = aim(me[6]) end
                local hx, hy = x+side*0.75*dx, y+side*0.75*dy
                stroke(x,y,hx,hy,w,0xFFD58000+alpha)
                ring(hx,hy,side*1.5,w,0xFFD58000+alpha,28)
            end
            if actors[i+10] > 0 then ring(actors[i+11],actors[i+12],side+2,w,0xFFA33500+alpha,20) end
        end
    end
    if cfg.pickup == 1 then
        local p = weave.world.objects(3)
        for i = 1,#p,5 do box(p[i+1],p[i+2],20,w,0xCCAEFF00+alpha) end
    end
    flush()
end)
