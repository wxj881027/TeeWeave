-- id=qm.practice
-- name=Qm 本地练习
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=在隔离的练习世界控制角色、双人换手、试武器、存点、回点或向瞄准方向移动。真实服务器时间继续。
-- usage=先给「进入或退出练习」绑定空闲键，存点、回点和换手等按需绑定。用同一键退出，必要时在 F1 输入 tw_practice_exit。镜头和原世界角色淡化各需授权。公开状态和手动存点通知默认关闭，只向其他插件提供练习状态和手动保存的槽号。
-- parameters=练习角色、存点槽、冻结自动回点、允许已授权的练习自救插件协作、允许已授权插件读取练习轨迹、公开练习状态和手动存点通知、冻结等待 (Tick)、死亡格回点、位移距离、移动后速度、练习武器、镜头跟随、服务器角色不透明度 (%)、练习角色大小、手持武器、练习角色不透明度 (%)、配色
-- tags=qm_fast_practice_show_main_world
-- permissions=game.bind,game.practice,camera.control,render.style
-- required=game.bind,game.practice
-- actions=qm.practice|进入或退出练习,qm.save|存点,qm.load|回点,qm.origin|回到起点,qm.swap|双人换手,qm.move|向瞄准方向移动,qm.equip|切换练习武器
-- groups=duo|练习世界,share|插件协作,delay|回点和操作,follow|镜头和外观
-- needs=server|render.style,follow|camera.control

local o = weave.options
local cfg = {
    duo = o.choice("duo", "练习角色", 1, "有分身时带上|仅受控角色|必须双人"),
    slot = o.slider("slot", "存点槽", 1, 1, 4),
    rescue = o.choice("rescue", "冻结自动回点", 1, "关|自己冻结|两人都冻结"),
    share = o.choice("share", "允许已授权的练习自救插件协作", 1, "关|开"),
    track = o.choice("track", "允许已授权插件读取练习轨迹", 1, "关|开"),
    notify = o.choice("notify", "公开练习状态和手动存点通知", 1, "关|开"),
    delay = o.slider("delay", "冻结等待 (Tick)", 100, 10, 500),
    death = o.choice("death", "死亡格回点", 1, "开|关"),
    aim = o.slider("aim", "位移距离", 160, 32, 1000),
    velocity = o.choice("velocity", "移动后速度", 1, "清零|保留"),
    weapon = o.choice("weapon", "练习武器", 4, "锤|手枪|霰弹枪|榴弹|激光"),
    follow = o.choice("follow", "镜头跟随", 1, "开|关"),
    server = o.slider("server", "服务器角色不透明度 (%)", 28, 0, 100),
    size = o.slider("size", "练习角色大小", 64, 32, 104),
    showweapon = o.choice("showweapon", "手持武器", 1, "开|关"),
    alpha = o.slider("alpha", "练习角色不透明度 (%)", 83, 20, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.practice") then print("等待授权 game.practice") return end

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
local p = weave.practice
-- 单独征得玩家同意后才共享状态。存点只广播槽号，不共享坐标或角色轨迹。
-- 由所有者在自己的回调内刷新状态。调用服务的其他脚本无需拥有练习控制权限。
local sharedActive = false
weave.provide("qm.practice.status", "->number", function()
    if cfg.notify ~= 2 then return -1 end
    return if sharedActive then 1 else 0
end, "未公开时返回 -1，未练习时返回 0，正在练习时返回 1。按帧刷新。")
weave.event("qm.practice.saved", "number", "仅通知已公开的手动存点。参数为槽号 1 至 4。")

local function saved(slot)
    if cfg.notify ~= 2 then return end
    -- 订阅者报错不能中断存点或终止当前练习。
    if not pcall(weave.emit, "qm.practice.saved", slot) then
        print("已存点，但未能通知其他插件")
    end
end

if weave.allowed("render.style") then
    weave.on("render.players",function()
        if not p.active() or cfg.server>=100 then return end
        local actors=weave.world.actors()
        for i=1,#actors,18 do weave.render.set(actors[i],"opacity",cfg.server/100) end
    end)
end
weave.on("options.changed",function(key, value)
    if key == "notify" then sharedActive = value == 2 and p.active() end
    if key == "share" and p.active() then p.share_rescue(value == 2) end
    if key == "track" and p.active() then p.share_track(value == 2) end
end)
local since, lastRescue
local function reset() since,lastRescue,sharedActive = nil,nil,false end
weave.on("session.reset",reset)
local function current()
    local main = p.player(0)
    if main[12] == 1 then return main end
    return p.player(1)
end
local function report(what)
    local a = current()
    if a[1] then print(what, a[1], math.floor(a[2]), math.floor(a[3])) end
end
local function recover(slot)
    if p.restore(slot) or (slot ~= 0 and p.restore(0)) then
        since = nil
        report("已回点")
        return true
    end
    return false
end
weave.on("practice.kill",function() recover(cfg.slot) end)
local keys = {
    ["qm.practice"]=true, ["qm.save"]=true, ["qm.load"]=true, ["qm.origin"]=true,
    ["qm.swap"]=true, ["qm.equip"]=true, ["qm.move"]=true,
}
weave.on("game.binding",function(key, down)
    -- 其他插件也能触发按键。整条调用链必须获准，且只响应本插件的动作。
    if not down or not keys[key] or not weave.allowed("game.practice") then return end
    if key == "qm.practice" then
        if p.active() then p.stop() reset() print("已退出本地练习") return end
        local c = weave.world.clock()
        if not c[4] then return end
        local duo = cfg.duo == 3 or cfg.duo == 1 and c[5] >= 0
        if not p.begin(duo) then
            print("练习未启动，请检查角色、分身控制和地图大小，关闭原版复制动作、分身控制与持续上锤")
            return
        end
        reset()
        sharedActive = true
        p.share_rescue(cfg.share == 2)
        p.share_track(cfg.track == 2)
        report("已进入本地练习")
        return
    end
    if not p.active() then return end
    if key == "qm.save" then
        if p.save(cfg.slot) then
            report("已存点")
            saved(cfg.slot)
        end
    elseif key == "qm.load" then recover(cfg.slot)
    elseif key == "qm.origin" then recover(0)
    elseif key == "qm.swap" then
        if p.swap() then since = nil report("已切换练习角色") end
    elseif key == "qm.equip" then
        if p.equip(cfg.weapon-1) then print("已选择练习武器",cfg.weapon) end
    elseif key == "qm.move" then
        local a = current()
        if not a[1] then return end
        local dx,dy = aim(0)
        if p.move(a[2]+dx*cfg.aim,a[3]+dy*cfg.aim,cfg.velocity == 2) then report("练习移动")
        else print("目标位置无法放置角色") end
    end
end)

local function danger(a)
    if not a[1] then return false end
    for sx = -1,1,2 do
        for sy = -1,1,2 do
            local cell = weave.map.tile(a[2]+sx*28/3,a[3]+sy*28/3)
            if cell[1] == 2 or cell[3] == 2 then return true end
        end
    end
    return false
end
weave.on("frame",function()
    sharedActive = p.active()
    if not sharedActive then return end
    local a,b = p.player(0),p.player(1)
    local here = if a[12] == 1 then a else b
    if not here[1] then p.stop() reset() return end
    local tick = here[13]
    if lastRescue and tick >= lastRescue and tick - lastRescue < 20 then return end
    local both = a[1] and b[1] and a[10] ~= 0 and b[10] ~= 0
    local rescue = cfg.rescue == 2 and here[10] ~= 0 or cfg.rescue == 3 and both
    if not rescue then since = nil elseif not since or since > tick then since = tick end
    if (cfg.death == 1 and (danger(a) or danger(b))) or (since and tick - since >= cfg.delay) then
        if recover(cfg.slot) then lastRescue = current()[13] end
    end
end)
if weave.allowed("camera.control") then
    weave.on("camera.update",function()
        if p.active() and cfg.follow == 1 then
            local a = current()
            if a[1] then weave.camera.center(a[2],a[3]) end
        end
    end)
end
weave.on("world.after_foreground",function()
    if not p.active() then return end
    local q = p.items()
    for i = 1,#q,5 do
        local rgb = if q[i] == 1 then 0x85D7FFFF else 0xFFA562FF
        stroke(q[i+1],q[i+2],q[i+3],q[i+4],3,rgb)
        if q[i] == 0 then quad(q[i+3],q[i+4],7,7,0.785,rgb) end
    end
    local dx,dy = aim(0)
    for conn = 0,1 do
        local a = p.player(conn)
        if not a[1] then continue end
        local rgb = if a[10] ~= 0 then 0x55AFFF00 elseif a[12] == 1 then colors[cfg.color] else 0xD2B2FF00
        if a[7] > 0 then
            stroke(a[2],a[3],a[8],a[9],2.5,rgb+200)
            ring(a[8],a[9],4,2,rgb+230,12)
        end
        ring(a[2],a[3],cfg.size*0.42,if a[12] == 1 then 2.8 else 1,rgb+220,32)
        if a[12] == 1 then
            local x,y = a[2]+dx*cfg.size*0.43,a[3]+dy*cfg.size*0.43
            stroke(x,y,x+dx*10,y+dy*10,3,rgb+250)
        end
        flush()
        if cfg.showweapon == 1 and a[12] == 1 and a[6] >= 0 and a[6] < 6 then
            local angle = math.atan2(dy,dx)
            local width = cfg.size*(if a[6] <= 1 then 0.8 else 1.32)
            local height = width*(if a[6] == 0 then 1 else 0.5)*(if dx >= 0 then 1 else -1)
            local x,y = a[2]+dx*cfg.size*0.46,a[3]+dy*cfg.size*0.46
            if a[6] == 0 then
                angle = if dx >= 0 then -1.05 else 1.05
                x,y = a[2]+(if dx >= 0 then 1 else -1)*cfg.size*0.33,a[3]-cfg.size*0.3
            end
            weave.draw.icon(0,a[6],x,y,width,height,angle,0xFFFFFF00+math.floor(cfg.alpha*2.55))
        end
        weave.draw.tee(a[1],a[2],a[3],cfg.size,if a[12] == 1 then dx else a[4],if a[12] == 1 then dy else 0,
            if a[10] ~= 0 then 1 else 0,cfg.alpha/100)
    end
    flush()
end)
