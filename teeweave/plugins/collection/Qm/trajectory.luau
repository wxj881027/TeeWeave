-- id=qm.trajectory
-- name=Qm 武器轨迹
-- version=1.0.0
-- default=0

-- 手枪、榴弹按曲率和寿命绘制弹道，激光与 DDRace 霰弹枪显示反弹路径，忍者按移动盒查询。
-- 操作 使用当前区域调参和角色位置，遇到传送口停止推演。移动目标、特殊服和动态开关可能产生偏差。
local o = weave.options
local cfg = {
    gun = o.choice("gun", "手枪", 1, "开|关"),
    ninja = o.choice("ninja", "忍者", 1, "开|关"),
    tees = o.choice("tees", "考虑玩家", 1, "开|关"),
    width = o.slider("width", "线宽", 2, 1, 7),
    alpha = o.slider("alpha", "不透明度 (%)", 76, 5, 100),
    form = o.choice("form", "轨迹", 1, "实线|点线"),
    bounce = o.slider("bounce", "反弹上限", 5, 0, 12),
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
local function segment(x,y,a,b,c)
    if cfg.form == 1 then stroke(x,y,a,b,cfg.width,c) return end
    local length = math.sqrt((x-a)^2+(y-b)^2)
    for i = 0,length,12 do
        local t = i / math.max(1,length)
        quad(x+(a-x)*t,y+(b-y)*t,cfg.width+1,cfg.width+1,0.785,c)
    end
end
weave.on("world.after_foreground", function()
    local a = weave.world.actor(weave.game.local_id())
    local w = a[8]
    if not w or w == 0 or (w == 1 and cfg.gun == 2) or (w == 5 and cfg.ninja == 2) then return end
    local tune, phys = weave.world.tuning(), weave.world.physics()
    local actors = if cfg.tees == 1 then weave.world.actors() else {}
    local dx,dy = aim(a[6])
    local x,y = a[2],a[3]
    local alpha = math.floor(2.55 * cfg.alpha)
    local c = colors[cfg.color]+alpha
    if w == 1 or w == 3 then
        local j = if w == 1 then 4 else 7
        local k, v, life = tune[j],tune[j+1],math.clamp(tune[j+2],0,6)
        local sx,sy = x+dx*phys[1]*0.75,y+dy*phys[1]*0.75
        x,y = sx,sy
        local n = math.clamp(math.ceil(life * 50),1,180)
        for i = 1,n do
            local u = i/n*life*v
            local ray = weave.map.trace(x,y,sx+dx*u,sy+dy*u+k*u*u/10000,2)
            if not ray[1] then break end
            local hit,tx,ty = closest(actors,a,x,y,ray[2],ray[3],phys[1]+6)
            local nx,ny = tx or ray[2],ty or ray[3]
            segment(x,y,nx,ny,c)
            x,y = nx,ny
            if ray[1] ~= 0 or hit then break end
        end
    elseif w == 5 then
        for _ = 1,math.clamp(phys[2]-1,0,100) do
            local q = weave.map.move_box(x,y,dx*phys[3],dy*phys[3],phys[1],math.clamp(phys[4],0,1),math.clamp(phys[5],0,1))
            if not q[1] then break end
            segment(x,y,q[1],q[2],c)
            x,y = q[1],q[2]
            local cell = weave.map.region(math.floor(x/32),math.floor(y/32),1,1,0)
            if cell[1] and bit32.extract(cell[1],16,8) == 26 then break end
        end
    else
        local remaining = math.clamp(tune[10],1,8192)
        for _ = 0,math.min(tune[11],cfg.bounce) do
            local ray = weave.map.trace(x,y,x+dx*remaining,y+dy*remaining,2)
            if not ray[1] then break end
            local hit,tx,ty = closest(actors,a,x,y,ray[2],ray[3],phys[1])
            local nx,ny = tx or ray[4],ty or ray[5]
            segment(x,y,nx,ny,c)
            local dist = math.sqrt((x-nx)^2+(y-ny)^2)
            remaining -= dist + tune[12]
            x,y = nx,ny
            if hit or ray[1] == 0 or ray[6] ~= 0 or dist < 0.1 or remaining < 1 then break end
            ring(x,y,3,cfg.width,c,10)
            dx,dy = ray[7],ray[8]
        end
    end
    ring(x,y,6,cfg.width,c,16)
    flush()
end)
