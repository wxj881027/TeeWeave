-- id=best.shatter
-- name=Best 死亡碎裂
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=把当前皮肤的身体和双脚拆成 13 片，碎片弹开、碰撞、旋转并消散。
-- usage=使用当前已加载的皮肤，不保存死亡前完整动作或眼部表情。原版死亡粒子由画面过滤插件另行控制。
-- parameters=触发角色、持续时间 (毫秒)、扩散速度 (%)、碰撞弹性 (%)、保留皮肤描边、并发上限
-- tags=bc_death_shatter

local o = weave.options
local cfg = {
    scope = o.choice("scope", "触发角色", 1, "所有人|本体和分身|仅自己"),
    life = o.slider("life", "持续时间 (毫秒)", 700, 100, 2000),
    speed = o.slider("speed", "扩散速度 (%)", 100, 10, 220),
    bounce = o.slider("bounce", "碰撞弹性 (%)", 46, 0, 95),
    edge = o.choice("edge", "保留皮肤描边", 1, "开|关"),
    limit = o.slider("limit", "并发上限", 6, 1, 12),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local effects, last = {}, -1
local border = {{0,0},{0.28,0},{0.65,0},{1,0},{1,0.36},{1,0.7},{1,1},{0.6,1},{0.31,1},{0,1},{0,0.5}}
local foot = {{0,0},{1,0},{1,1},{0,1}}
local function shatter(id,x,y)
    if id < 0 or id >= 64 then return end
    local clock = weave.world.clock()
    if cfg.scope == 2 and id ~= clock[4] and id ~= clock[5] then return end
    if cfg.scope == 3 and id ~= weave.game.local_id() then return end
    local e = {id=id,age=0,parts={}, name=weave.game.name(id)}
    local center = {0.42+math.random()*0.16,0.42+math.random()*0.16}
    for i = 1,13 do
        local feet = i > 11
        local a, b = border[i], border[i%11+1]
        local u = if feet then 0.5 else (center[1]+a[1]+b[1])/3
        local v = if feet then 0.5 else (center[2]+a[2]+b[2])/3
        local dx = if feet then (i-12.5)*21 else (u-0.5)*64
        local dy = if feet then 10 else (v-0.5)*64-4
        local power = cfg.speed*(0.06+math.random()*0.05)
        e.parts[i] = {
            x=x+dx,y=y+dy,vx=dx*power,vy=dy*power-120,spin=(math.random()-0.5)*14,angle=0,
            u=u,v=v,uv=if feet then foot else {center,a,b,b},feet=feet,
        }
    end
    while #effects >= cfg.limit do table.remove(effects,1) end
    table.insert(effects,e)
end
weave.on("session.reset",function() table.clear(effects) last = -1 end)
weave.on("tick",function(t)
    if last == t then return end
    last = t
    local ev = weave.world.objects(4)
    for i = 1,#ev,4 do
        if ev[i] == 4 then shatter(ev[i+3],ev[i+1],ev[i+2]) end
    end
end)
weave.on("frame",function(elapsed)
    local dt = math.clamp(elapsed,0,0.05)
    for i = #effects,1,-1 do
        local e = effects[i]
        e.age += elapsed*1000/cfg.life
        if e.age >= 1 or weave.game.name(e.id) ~= e.name then table.remove(effects,i) continue end
        if dt <= 0 then continue end
        for _,p in ipairs(e.parts) do
            p.vy += 870*dt
            local m = weave.map.move_box(p.x,p.y,p.vx*dt,p.vy*dt,6,0.6,cfg.bounce/100)
            if m[4] then
                p.x,p.y,p.vx,p.vy = m[1],m[2],m[3]/dt,m[4]/dt
                if m[5] == 1 then p.spin *= 0.8 end
            end
            p.vx *= math.exp(-1.5*dt)
            p.angle += p.spin*dt
        end
    end
end)
local body,feet = {},{}
weave.on("world.after_players",function()
    for _,e in ipairs(effects) do
        table.clear(body)
        table.clear(feet)
        local size = 64*math.min(1,(1-e.age)*2.5)
        for _,p in ipairs(e.parts) do
            local row = if p.feet then feet else body
            local c,s = math.cos(p.angle),math.sin(p.angle)
            for _,uv in ipairs(p.uv) do
                local dx = (uv[1]-p.u)*size*(if p.feet then 0.62 else 1)
                local dy = (uv[2]-p.v)*size*(if p.feet then 0.31 else 1)
                local n = #row
                row[n+1],row[n+2] = p.x+c*dx-s*dy,p.y+c*dy+s*dx
                row[n+3],row[n+4] = uv[1],uv[2]
            end
        end
        local opacity = math.min(1,3*(1-e.age))
        if cfg.edge == 1 then
            weave.draw.skin_mesh(e.id,2,opacity,body)
            weave.draw.skin_mesh(e.id,3,opacity,feet)
        end
        weave.draw.skin_mesh(e.id,0,opacity,body)
        weave.draw.skin_mesh(e.id,1,opacity,feet)
    end
end)
