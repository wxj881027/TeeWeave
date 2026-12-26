-- id=qm.geometry
-- name=Qm 碰撞、弹道与爆炸范围
-- version=2.0.0
-- default=0
-- category=几何辅助
-- description=标出角色碰撞、冻结与死亡采样点、锤击和拾取范围，预览武器弹道、激光反弹、忍者路径和爆炸内外圈。
-- usage=按需要分别开启碰撞圈、瞄准预览和已发射弹体范围。预览按当前区域调参推算，遇到传送口停止。移动目标、动态开关和特殊服务器可能产生偏差。
-- parameters=开启碰撞范围、角色范围、角色几何、中心和采样点、锤击与钩头、拾取物、不透明度 (%)、线宽、配色、开启武器轨迹、手枪、忍者、考虑玩家、轨迹、反弹上限、开启弹体和爆炸范围、榴弹范围、冻结弹、激光范围
-- tags=qm_show_collision_hitbox qm_weapon_trajectory qm_hitbox_show_projectiles 碰撞范围 武器轨迹 弹体与爆炸范围 qm.hitbox qm.trajectory qm.projectile-range
-- groups=body_on|碰撞范围,line_on|武器轨迹,area_on|弹体和爆炸范围
-- conflicts=qm.hitbox,qm.trajectory,qm.projectile-range
-- imports=qm.hitbox|scope|body_scope,qm.hitbox|shape|body_shape,qm.hitbox|samples|body_samples,qm.hitbox|hammer|body_hammer,qm.hitbox|pickup|body_pickup,qm.hitbox|alpha|body_alpha,qm.hitbox|width|body_width,qm.hitbox|color|body_color,qm.trajectory|gun|line_gun,qm.trajectory|ninja|line_ninja,qm.trajectory|tees|line_tees,qm.trajectory|width|line_width,qm.trajectory|alpha|line_alpha,qm.trajectory|form|line_form,qm.trajectory|bounce|line_bounce,qm.trajectory|color|line_color,qm.projectile-range|bomb|area_bomb,qm.projectile-range|freeze|area_freeze,qm.projectile-range|beam|area_beam,qm.projectile-range|alpha|area_alpha,qm.projectile-range|width|area_width

local o = weave.options
local cfg = {
    body_on = o.choice("body_on", "开启碰撞范围", 1, "开|关"),
    body_scope = o.choice("body_scope", "角色范围", 1, "自己|本体和分身|同队|所有人"),
    body_shape = o.choice("body_shape", "角色几何", 1, "圆与方框|只画圆|只画方框|关"),
    body_samples = o.choice("body_samples", "中心和采样点", 1, "开|关"),
    body_hammer = o.choice("body_hammer", "锤击与钩头", 1, "开|关"),
    body_pickup = o.choice("body_pickup", "拾取物", 1, "开|关"),
    body_alpha = o.slider("body_alpha", "不透明度 (%)", 78, 10, 100),
    body_width = o.slider("body_width", "线宽", 1, 1, 4),
    body_color = o.choice("body_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    line_on = o.choice("line_on", "开启武器轨迹", 1, "开|关"),
    line_gun = o.choice("line_gun", "手枪", 1, "开|关"),
    line_ninja = o.choice("line_ninja", "忍者", 1, "开|关"),
    line_tees = o.choice("line_tees", "考虑玩家", 1, "开|关"),
    line_width = o.slider("line_width", "线宽", 2, 1, 7),
    line_alpha = o.slider("line_alpha", "不透明度 (%)", 76, 5, 100),
    line_form = o.choice("line_form", "轨迹", 1, "实线|点线"),
    line_bounce = o.slider("line_bounce", "反弹上限", 5, 0, 12),
    line_color = o.choice("line_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    area_on = o.choice("area_on", "开启弹体和爆炸范围", 1, "开|关"),
    area_bomb = o.choice("area_bomb", "榴弹范围", 1, "内外圈|外圈|关"),
    area_freeze = o.choice("area_freeze", "冻结弹", 1, "开|关"),
    area_beam = o.choice("area_beam", "激光范围", 1, "开|关"),
    area_alpha = o.slider("area_alpha", "不透明度 (%)", 75, 5, 100),
    area_width = o.slider("area_width", "线宽", 1, 1, 4),
}

local body, line, areaFx = {}, {}, {}
local groups = {body = body, line = line, area = areaFx}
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
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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
    if line.form == 1 then stroke(x,y,a,b,line.width,c) return end
    local length = math.sqrt((x-a)^2+(y-b)^2)
    for i = 0,length,12 do
        local t = i / math.max(1,length)
        quad(x+(a-x)*t,y+(b-y)*t,line.width+1,line.width+1,0.785,c)
    end
end
local function at(p, i, t)
    local u = p[i + 11] * t
    return p[i + 1] + p[i + 3] * u, p[i + 2] + p[i + 4] * u + p[i + 10] * u * u / 10000
end

local function collision(clock, me, actors, phys, bounds)
    local side = phys[1]
    local alpha, w = math.floor(body.alpha * 2.55), body.width
    if #bounds < 4 then return end
    for i = 1, #actors, 18 do
        local id, x, y = actors[i], actors[i+1], actors[i+2]
        if body.scope == 1 and id ~= me[1] then continue end
        if body.scope == 2 and id ~= clock[4] and id ~= clock[5] then continue end
        if body.scope == 3 and actors[i+14] ~= me[15] then continue end
        if x < bounds[1]-96 or x > bounds[3]+96 or y < bounds[2]-96 or y > bounds[4]+96 then continue end
        local c = colors[body.color] + alpha
        if body.shape <= 2 then ring(x,y,side,w,c,24) end
        if body.shape == 1 or body.shape == 3 then box(x,y,side/2,w,c) end
        if body.samples == 1 then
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
        if body.hammer == 1 then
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
    if body.pickup == 1 then
        local p = weave.world.objects(3)
        for i = 1,#p,5 do box(p[i+1],p[i+2],20,w,0xCCAEFF00+alpha) end
    end
end
local function aimPath(a, actors, phys)
    local w = a[8]
    if not w or w == 0 or (w == 1 and line.gun == 2) or (w == 5 and line.ninja == 2) then return end
    local tune = weave.world.tuning()
    if line.tees ~= 1 then actors = {} end
    local dx,dy = aim(a[6])
    local x,y = a[2],a[3]
    local alpha = math.floor(2.55 * line.alpha)
    local c = colors[line.color]+alpha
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
        for _ = 0,math.min(tune[11],line.bounce) do
            local ray = weave.map.trace(x,y,x+dx*remaining,y+dy*remaining,2)
            if not ray[1] then break end
            local hit,tx,ty = closest(actors,a,x,y,ray[2],ray[3],phys[1])
            local nx,ny = tx or ray[4],ty or ray[5]
            segment(x,y,nx,ny,c)
            local dist = math.sqrt((x-nx)^2+(y-ny)^2)
            remaining -= dist + tune[12]
            x,y = nx,ny
            if hit or ray[1] == 0 or ray[6] ~= 0 or dist < 0.1 or remaining < 1 then break end
            ring(x,y,3,line.width,c,10)
            dx,dy = ray[7],ray[8]
        end
    end
    ring(x,y,6,line.width,c,16)
end
local function projectiles(clock, bounds)
    local p = weave.world.objects(2)
    if not clock[1] then return end
    local alpha, w = math.floor(areaFx.alpha * 2.55), areaFx.width
    local area = bounds
    for i = 1, #p, 12 do
        local t = (clock[1] - 1 + clock[3] - p[i+5])/clock[2]
        if t < 0 or t > 20 then continue end
        local x,y = at(p,i,t)
        if x < area[1]-150 or x > area[3]+150 or y < area[2]-150 or y > area[4]+150 then continue end
        local a,b = at(p,i,math.max(0,t-1/clock[2]))
        stroke(a,b,x,y,w+1,0xFFC15D00+alpha)
        if p[i+9] == 1 and areaFx.freeze == 1 then ring(x,y,29,w,0x8BD8FF00+alpha,18) end
        if p[i+8] == 1 and areaFx.bomb ~= 3 then
            ring(x,y,135,w,0xFF995900+alpha,38)
            if areaFx.bomb == 1 then ring(x,y,48,w,0xFF576F00+alpha,22) end
        end
    end
    if areaFx.beam == 1 then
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
end
weave.on("world.after_foreground", function()
    if body.on ~= 1 and line.on ~= 1 and areaFx.on ~= 1 then return end
    local clock = weave.world.clock()
    if not clock[1] then return end
    local bounds = weave.world.bounds()
    if #bounds < 4 then return end
    if body.on == 1 or line.on == 1 then
        local me = weave.world.actor(weave.game.local_id())
        local actors = if body.on == 1 or line.tees == 1 then weave.world.actors() else nil
        local phys = weave.world.physics()
        if body.on == 1 then collision(clock, me, actors, phys, bounds) end
        if line.on == 1 then aimPath(me, actors, phys) end
    end
    if areaFx.on == 1 then projectiles(clock, bounds) end
    flush()
end)
