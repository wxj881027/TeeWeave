-- id=arghena.hook
-- name=Arghena 钩索流光与落点
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=沿钩链移动高亮，在钩头后留下渐隐轨迹。瞄准或实际钩中时照亮落点周围的格子或角色。
-- usage=钩链、拖尾和落点分别开关。拖尾长度按 60 Hz 采样。可设置落点仅在抓住时出现，瞄准时的预览依据当前角色和地图推算。
-- parameters=开启钩链流光、速度 (%)、方向、显示对象、光带间距、光带宽度、亮度 (%)、开启钩头拖尾、范围、宽度、轨迹长度、不透明度 (%)、渐隐、收尖、颜色来源、配色、收钩后保留（秒）、开启落钩辉光、生效条件、角色目标、平移时间 (ms)、松开淡出 (ms)、辉光宽度、边缘形状、流转速度 (%)
-- tags=tc_hook_flow tc_hook_trail tc_map_hook_glow 钩链流光 钩头拖尾 落钩辉光 arghena.hook-flow arghena.hook-trail arghena.map-hook-glow
-- groups=flow_on|钩链流光,trail_on|钩头拖尾,glint_on|落钩辉光
-- conflicts=arghena.hook-flow,arghena.hook-trail,arghena.map-hook-glow
-- imports=arghena.hook-flow|rate|flow_rate,arghena.hook-flow|mode|flow_mode,arghena.hook-flow|scope|flow_scope,arghena.hook-flow|spacing|flow_spacing,arghena.hook-flow|width|flow_width,arghena.hook-flow|opacity|flow_opacity,arghena.hook-trail|others|trail_others,arghena.hook-trail|width|trail_width,arghena.hook-trail|length|trail_length,arghena.hook-trail|opacity|trail_opacity,arghena.hook-trail|fade|trail_fade,arghena.hook-trail|taper|trail_taper,arghena.hook-trail|mode|trail_mode,arghena.hook-trail|color|trail_color,arghena.hook-trail|linger|trail_linger,arghena.map-hook-glow|when|glint_when,arghena.map-hook-glow|target|glint_target,arghena.map-hook-glow|smooth|glint_smooth,arghena.map-hook-glow|fade|glint_fade,arghena.map-hook-glow|glow|glint_glow,arghena.map-hook-glow|outline|glint_outline,arghena.map-hook-glow|speed|glint_speed,arghena.map-hook-glow|alpha|glint_alpha,arghena.map-hook-glow|color|glint_color

local o = weave.options
local cfg = {
    flow_on = o.choice("flow_on", "开启钩链流光", 1, "开|关"),
    flow_rate = o.slider("flow_rate", "速度 (%)", 100, 10, 400),
    flow_mode = o.choice("flow_mode", "方向", 1, "向外|向内"),
    flow_scope = o.choice("flow_scope", "显示对象", 2, "当前|主身和分身|所有人"),
    flow_spacing = o.slider("flow_spacing", "光带间距", 38, 14, 96),
    flow_width = o.slider("flow_width", "光带宽度", 4, 1, 14),
    flow_opacity = o.slider("flow_opacity", "亮度 (%)", 90, 0, 100),
    trail_on = o.choice("trail_on", "开启钩头拖尾", 1, "开|关"),
    trail_others = o.choice("trail_others", "范围", 1, "自己|所有人"),
    trail_width = o.slider("trail_width", "宽度", 8, 1, 32),
    trail_length = o.slider("trail_length", "轨迹长度", 18, 5, 150),
    trail_opacity = o.slider("trail_opacity", "不透明度 (%)", 80, 0, 100),
    trail_fade = o.choice("trail_fade", "渐隐", 1, "开|关"),
    trail_taper = o.choice("trail_taper", "收尖", 1, "开|关"),
    trail_mode = o.choice("trail_mode", "颜色来源", 1, "固定色|按玩家|彩虹"),
    trail_color = o.choice("trail_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    trail_linger = o.slider("trail_linger", "收钩后保留（秒）", 0, 0, 30),
    glint_on = o.choice("glint_on", "开启落钩辉光", 1, "开|关"),
    glint_when = o.choice("glint_when", "生效条件", 1, "瞄准和钩中|只看钩中|只看瞄准"),
    glint_target = o.choice("glint_target", "角色目标", 1, "开|关"),
    glint_smooth = o.slider("glint_smooth", "平移时间 (ms)", 85, 0, 500),
    glint_fade = o.slider("glint_fade", "松开淡出 (ms)", 230, 0, 1000),
    glint_glow = o.slider("glint_glow", "辉光宽度", 9, 1, 24),
    glint_outline = o.choice("glint_outline", "边缘形状", 1, "整格|涟漪|短弧"),
    glint_speed = o.slider("glint_speed", "流转速度 (%)", 100, 0, 300),
    glint_alpha = o.slider("glint_alpha", "不透明度 (%)", 82, 5, 100),
    glint_color = o.choice("glint_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}

local flow, trail, glint = {}, {}, {}
local groups = {flow = flow, trail = trail, glint = glint}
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
local function box(x,y,r,w,c)
    quad(x, y - r, 2*r + w, w, 0, c)
    quad(x, y + r, 2*r + w, w, 0, c)
    quad(x - r, y, w, 2*r - w, 0, c)
    quad(x + r, y, w, 2*r - w, 0, c)
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

-- 按时间而非渲染帧采样。远距离瞬移和换图时断开历史，避免画出跨地图直线。
local paths, time, sample, actors = {}, 0, 0, nil
local function snapshot()
    if not actors then actors = weave.world.actors() end
    return actors
end
-- 三个绘制阶段共用本帧的角色与钩头快照。
weave.on("frame", function(dt)
    actors = nil
    time += math.max(0, dt)
end)
weave.on("session.reset", function()
    table.clear(paths)
    sample, actors = 0, nil
end)
weave.on("options.changed", function(key)
    if key == "trail_on" then table.clear(paths) end
end)
weave.on("world.before_players", function()
    if trail.on ~= 1 then return end
    local t, a = time, snapshot()
    local me = weave.game.local_id()
    local step = 1 / 60
    local add = t >= sample
    if add then sample = t + step - math.min(step * 0.5, t - sample) end
    for i = 1, #a, 18 do
        local id = a[i]
        if trail.others == 1 and me ~= id then continue end
        if a[i + 10] <= 0 then continue end
        local x, y = a[i + 11], a[i + 12]
        local path = paths[id]
        if not path then path = {} paths[id] = path end
        local last = path[#path]
        if last and (math.abs(x - last[1]) + math.abs(y - last[2]) > 280 or t - last[3] > 0.16) then
            table.clear(path)
            last = nil
        end
        if add or not last then
            if last and last[1] == x and last[2] == y then last[3] = t
            else table.insert(path, {x, y, t}) end
        end
    end
    for id, path in pairs(paths) do
        local life = trail.length / 60
        local newest = path[#path]
        local linger = math.max(0, t - newest[3] - 0.04)
        local age = math.max(0, linger - trail.linger)
        if age > life or (trail.others == 1 and id ~= me) then paths[id] = nil continue end
        local clock = t - math.min(trail.linger, linger)
        while #path > 1 and (#path > trail.length or clock - path[2][3] > life) do table.remove(path, 1) end
        for j = #path, 2, -1 do
            local p, prev = path[j], path[j - 1]
            local fade = math.clamp(1 - (clock - p[3]) / life, 0, 1)
            local rgb = if trail.mode == 1 then colors[trail.color] elseif trail.mode == 2 then hue(id * 0.382) else hue(t * 0.28 + fade * 0.6)
            local alpha = math.floor(trail.opacity * 2.55 * (if trail.fade == 1 then fade else 1))
            local width = trail.width * (if trail.taper == 1 then math.max(0.04, fade) else 1)
            stroke(prev[1], prev[2], p[1], p[2], width, rgb + alpha)
        end
    end
    flush()
end)
local accents = {0x2FEBFF00, 0xFF61D900, 0xFFED4D00}
weave.on("world.after_players", function()
    if flow.on ~= 1 then return end
    local t, a = weave.world.clock(), snapshot()
    for i = 1, #a, 18 do
        if a[i + 10] <= 0 then continue end
        if flow.scope == 1 and a[i] ~= weave.game.local_id() or flow.scope == 2 and a[i] ~= t[4] and a[i] ~= t[5] then continue end
        local x, y = a[i + 1], a[i + 2]
        local dx, dy = a[i + 11] - x, a[i + 12] - y
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance < 18 then continue end
        local phase = time * flow.rate * 1.7 * (if flow.mode == 1 then 1 else -1)
        local start = 16 + phase % flow.spacing
        for u = start, math.min(distance, 3200), flow.spacing do
            local q = math.min(u + flow.spacing * 0.45, distance)
            local rgb = accents[1 + math.floor((u - phase) / flow.spacing) % 3]
            local ax, ay = x + dx * u / distance, y + dy * u / distance
            local bx, by = x + dx * q / distance, y + dy * q / distance
            stroke(ax, ay, bx, by, flow.width * 2, rgb + math.floor(flow.opacity * 0.49))
            stroke(ax, ay, bx, by, flow.width, rgb + math.floor(flow.opacity * 2.55))
        end
    end
    flush()
end)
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
        local a = snapshot()
        local i, hx, hy = closest(a,me,x,y,ray[2],ray[3],phys[1]+2)
        if i then return hx, hy, 4, a[i+1], a[i+2] end
    end
    return ray[2], ray[3], ray[1]
end
local x,y,last,tee,was,previous
local function reset() x,y,last,previous = nil,nil,nil,nil end
weave.on("session.reset", reset)
weave.on("world.after_foreground", function()
    if glint.on ~= 1 then reset() return end
    local me = weave.world.actor(weave.game.local_id())
    if not me[1] then reset() return end
    local dt = math.min(0.1, time - (previous or time))
    previous = time
    local px,py,player
    if glint.when ~= 3 and me[11] == 5 then
        px,py,player = me[12],me[13],me[14] >= 0
    elseif glint.when ~= 2 then
        local hx,hy,kind,tx,ty = hook(me)
        if kind == 1 or kind == 4 then px,py,player = tx or hx,ty or hy,kind == 4 end
    end
    if px and (not player or glint.target == 1) then
        if not player and glint.outline == 1 then px,py = math.floor((px+0.5)/32)*32+16,math.floor((py+0.5)/32)*32+16 end
        local k = if glint.smooth == 0 or not x or (px-x)^2+(py-y)^2 > 300^2 then 1 else 1 - math.exp(-dt*4000/glint.smooth)
        x, y = (x or px)*(1-k)+px*k, (y or py)*(1-k)+py*k
        last,tee,was = time,player,me[11] == 5
    end
    if not x then return end
    local fade = if last == time then 1 else math.max(0,1 - (time-last)*1000/math.max(1,glint.fade))
    if fade == 0 then reset() return end
    local rgb = if was then 0xFFE7A400 else colors[glint.color]
    local a = math.floor(glint.alpha*2.55*fade)
    local t = time*glint.speed/100
    local r = if tee then 24 else 16
    if glint.outline == 2 then r += 8*(t*1.6%1) end
    for j = 3,1,-1 do
        local w = if j == 1 then 2 else glint.glow * j/3 + 2
        local c = rgb + (if j == 1 then a else math.floor(a/(3*j)))
        if glint.outline == 1 and not tee then box(x,y,r,math.min(30,w),c)
        elseif glint.outline ~= 3 then ring(x,y,r,w,c,26) end
        for i = 0,11 do
            local angle = t*3 + i*0.095
            quad(x+math.cos(angle)*r,y+math.sin(angle)*r,r*0.11,w+0.5,angle+1.5708,0xFFFFFF00+math.floor((c%256)*(i+1)/12))
        end
    end
    flush()
end)
