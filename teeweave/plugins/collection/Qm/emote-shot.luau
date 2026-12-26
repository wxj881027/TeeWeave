-- id=qm.emote-shot
-- name=Qm 表情弹道
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=把游戏中出现的表情沿瞄准方向发射出去，带重力、旋转、淡出、阴影和可选碰撞。
-- usage=使用已有的原版表情事件。效果只在本机播放，不使用中心服，不改变其他玩家看到的表情。
-- parameters=角色范围、持续秒数、初速、重力、图标大小、旋转速度、碰撞反弹、阴影、展示方式
-- tags=qm_emoticon_projectile_duration

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    duration = o.slider("duration", "持续秒数", 5, 1, 10),
    speed = o.slider("speed", "初速", 410, 20, 1200),
    gravity = o.slider("gravity", "重力", 185, 0, 800),
    size = o.slider("size", "图标大小", 45, 8, 192),
    spin = o.slider("spin", "旋转速度", 40, -360, 360),
    bounce = o.choice("bounce", "碰撞反弹", 1, "开|关"),
    shadow = o.choice("shadow", "阴影", 1, "开|关"),
    mode = o.choice("mode", "展示方式", 1, "发射|头顶放大|两者"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end

local seen,shots = {},{}
weave.on("session.reset",function() table.clear(seen) table.clear(shots) end)
local function look(id,a,i,c)
    local p = weave.world.status(id)
    if not p[12] or p[12] < 0 or p[11] < 0 or p[12] == seen[id] or c[1]-p[12] > 5 then return end
    seen[id] = p[12]
    local angle = a[i+5]
    if #shots >= 48 then table.remove(shots,1) end
    table.insert(shots,{id=id,x=p[5],y=p[6]-32,vx=cfg.speed*math.cos(angle),vy=cfg.speed*math.sin(angle)-45,
        icon=p[11],age=0})
end
weave.on("tick",function() each(look) end)
weave.on("frame",function(dt)
    local delta = math.clamp(dt,0,0.08)
    for i = #shots,1,-1 do
        local p = shots[i]
        p.age += delta
        if p.age > cfg.duration then table.remove(shots,i) continue end
        local steps = 1+math.floor(math.max(math.abs(p.vx),math.abs(p.vy))*delta/15)
        local step = delta/math.min(steps,12)
        for _ = 1,math.min(steps,12) do
            p.vy += cfg.gravity*step
            local x,y = p.x+p.vx*step,p.y+p.vy*step
            if cfg.bounce == 1 and weave.map.solid(x,p.y) then p.vx *= -0.72 else p.x = x end
            if cfg.bounce == 1 and weave.map.solid(p.x,y) then p.vy *= -0.68 else p.y = y end
        end
    end
end)
weave.on("world.after_players",function()
    for _,p in ipairs(shots) do
        local a = math.clamp((cfg.duration-p.age)*2.4,0,1)
        local s,angle = cfg.size,math.rad(cfg.spin)*p.age
        local function draw(x,y,size,r)
            if cfg.shadow == 1 then weave.draw.icon(1,p.icon,x+2,y+3,size,size,r,math.floor(a*145)) end
            weave.draw.icon(1,p.icon,x,y,size,size,r,0xFFFFFF00+math.floor(a*255))
        end
        if cfg.mode ~= 2 then draw(p.x,p.y,s,angle) end
        if cfg.mode ~= 1 then
            local q = weave.world.actor(p.id)
            if q[1] then draw(q[2],q[3]-58-s*0.6,s*1.7,math.sin(p.age*8)*0.14) end
        end
    end
end)
