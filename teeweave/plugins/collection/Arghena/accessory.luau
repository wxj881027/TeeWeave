-- id=arghena.accessory
-- name=Arghena 弹性尾饰和耳朵
-- version=1.1.0
-- default=0
-- category=外观
-- description=用分段约束模拟摆动惯性、重力和转身。可切换单尾、双耳或双翼，冻结时收紧发光。
-- usage=纯几何饰品，不读取外部皮肤或纹理。多人范围每帧最多模拟 16 名角色。
-- parameters=造型、角色范围、关节数、节长、根部高度、偏转角、弹性 (%)、阻尼 (%)、重力 (%)、单节弯曲上限、粗细、遇冻结、光晕、摆速 (%)、配色
-- tags=tc_accessory_module_enable
-- groups=shape|外形和角色,spring|摆动与弹性,width|外观细节

local o = weave.options
local cfg = {
    shape = o.choice("shape", "造型", 1, "尾巴|双耳|双翼"),
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    segments = o.slider("segments", "关节数", 8, 2, 24),
    length = o.slider("length", "节长", 10, 3, 28),
    root = o.slider("root", "根部高度", -5, -22, 16),
    angle = o.slider("angle", "偏转角", 15, -85, 85),
    spring = o.slider("spring", "弹性 (%)", 90, 0, 300),
    damping = o.slider("damping", "阻尼 (%)", 42, 0, 99),
    gravity = o.slider("gravity", "重力 (%)", 60, -200, 200),
    turn = o.slider("turn", "单节弯曲上限", 48, 1, 160),
    width = o.slider("width", "粗细", 6, 1, 20),
    frost = o.choice("frost", "遇冻结", 1, "冰封|照常"),
    glow = o.choice("glow", "光晕", 2, "关|呼吸|流光|彩虹"),
    speed = o.slider("speed", "摆速 (%)", 100, 0, 300),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end

local chains, delta, time, drawn = {}, 0, 0, 0
weave.on("session.reset",function() table.clear(chains) end)
weave.on("frame",function(dt) delta = math.clamp(dt,0,0.05) time += delta end)
local function signed(t) return math.atan2(math.sin(t),math.cos(t)) end
local function chain(key,x,y,direction,ice,side)
    local mode = cfg.shape
    local len = cfg.length * (if mode == 1 then 1 elseif mode == 2 then 0.36 else 0.7)
    local target = math.rad(cfg.angle)
    if mode == 1 then
        target = if direction == 1 then math.pi-target else target
    elseif mode == 2 then
        target = -math.pi/2 + side*target
    else
        target = -math.pi/2 + side*(0.86+target)
    end
    local s = chains[key]
    if not s or s.mode ~= mode or #s ~= cfg.segments or (x-s.x)^2+(y-s.y)^2 > 160^2 then
        s = {mode=mode,x=x,y=y,angle=target}
        for i=1,cfg.segments do
            local px,py = x+i*math.cos(target)*len,y+i*math.sin(target)*len
            s[i] = {x=px,y=py,px=px,py=py}
        end
        chains[key] = s
    end
    s.last = time
    local dt = delta
    -- 渲染帧与模拟分离，积攒到 1/120 秒才更新上一位置。
    s.acc = (s.acc or 0)+dt
    local count = math.floor(s.acc*120)
    s.acc -= count/120
    local wave = time*cfg.speed*0.05
    local lim = math.rad(cfg.turn)
    for step=1,count do
        local ax,ay = s.x+(x-s.x)*step/count,s.y+(y-s.y)*step/count
        s.angle += signed(target-s.angle)*0.115
        local angle = s.angle
        for i,p in ipairs(s) do
            local rigidity = if ice then 0.62 else math.clamp(cfg.spring/1800,0,0.25)
            local damp = if ice then 0.45 else 1-cfg.damping*0.005
            local gx = p.x+(p.x-p.px)*damp
            local gy = p.y+(p.y-p.py)*damp+(if ice then 0 else cfg.gravity/750)
            local curl = math.sin(wave-i*0.55)*(if ice then 0 else 0.19)
            local rest = s.angle + curl
            if mode == 3 then rest += side*i/#s*0.92 end
            local desired = math.atan2(gy-ay,gx-ax)
            desired += signed(rest-desired)*rigidity
            angle += math.clamp(signed(desired-angle),-lim,lim)
            p.px,p.py,p.x,p.y = p.x,p.y,ax+math.cos(angle)*len,ay+math.sin(angle)*len
            ax,ay = p.x,p.y
        end
    end
    if count > 0 then s.x,s.y = x,y end
    local ax,ay = x,y
    for i,p in ipairs(s) do
        local u = i/#s
        local px,py = p.x+(x-s.x),p.y+(y-s.y)
        local color = if ice then 0x9ADDFF00 elseif cfg.glow == 4 then hue(wave/28-u*0.28) else colors[cfg.color]
        local width = cfg.width*(if mode == 2 then 0.6+math.sin(u*math.pi)*0.8 else 1.12-u*0.74)
        if cfg.glow > 1 then
            local glow = 0.5+0.5*math.sin(wave-(if cfg.glow == 3 then u*6.28 else 0))
            stroke(ax,ay,px,py,width+5,color+math.floor(24+48*glow))
        end
        if mode == 3 then
            local feather = len*2.2*(1-u)+3
            stroke(px,py,px+side*feather*0.48,py+feather,width*0.75,color+159)
        end
        stroke(ax,ay,px,py,width,color+226)
        ax,ay = px,py
    end
    quad(ax,ay,cfg.width*0.75,cfg.width*0.75,0.785,0xF3FBFFEC)
end
local function attach(id,a,i,clock)
    if drawn >= 16 then return end
    drawn += 1
    local dir = if math.cos(a[i+5]) >= 0 then 1 else -1
    local ice = cfg.frost == 1 and frozen(a,i,clock[1])
    if cfg.shape == 1 then
        chain(id*2,a[i+1]-dir*10,a[i+2]+cfg.root,dir,ice,0)
    else
        for side=-1,1,2 do
            chain(id*2+(side+1)/2,a[i+1]+side*9,a[i+2]+cfg.root-(if cfg.shape==2 then 7 else 0),dir,ice,side)
        end
    end
end
weave.on("world.before_players",function()
    drawn = 0
    each(attach)
    for k,s in pairs(chains) do if s.last+0.3 < time then chains[k] = nil end end
    flush()
end)
