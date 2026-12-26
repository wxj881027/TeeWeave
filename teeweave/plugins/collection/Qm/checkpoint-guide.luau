-- id=qm.checkpoint-guide
-- name=Qm 检查点指引
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=搜索附近未取得的传送检查点，在地图上画出可通行的折线路径。靠近回传格时改变线色。
-- usage=只分析静态地图，动态开关未计入。路线按格子相邻关系计算，无法保证角色能完成跳跃。
-- parameters=搜索半径（格）、冻结区域、线宽、警示距离（格）、不透明度 (%)、配色
-- tags=qm_checkpoint_guide

local o = weave.options
local cfg = {
    radius = o.slider("radius", "搜索半径（格）", 26, 4, 32),
    water = o.choice("water", "冻结区域", 1, "提高代价|绕开|按普通格处理"),
    width = o.slider("width", "线宽", 3, 1, 8),
    warn = o.slider("warn", "警示距离（格）", 6, 1, 12),
    alpha = o.slider("alpha", "不透明度 (%)", 78, 5, 100),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local runners, route, danger = {}, {}, false
local function reset() table.clear(runners) table.clear(route) danger = false end
weave.on("session.reset", reset)
weave.on("game.death", function(id) runners[id] = nil table.clear(route) end)

-- 使用整数代价分桶；只在移动到新格或取得检查点时搜索。
local function search(cx,cy,runner)
    table.clear(route)
    danger = false
    local r = cfg.radius
    local w, start = r*2+1, r*(r*2+1)+r+1
    local cells = weave.map.region(cx-r,cy-r,w,w,0)
    local found = false
    for i=1,#cells do
        if bit32.extract(cells[i],16,8) == 29 then found = true break end
    end
    if not found then return end
    local restrictions, info = weave.map.region(cx-r,cy-r,w,w,2),weave.map.info()
    local offsets, masks = {-1,1,-w,w},{1,2,4,8}
    local queue, costs, prev = {[0]={start}}, {[start]=0}, {}
    local goal
    for cost = 0,r do
        local bucket = queue[cost]
        if not bucket then continue end
        for _,i in ipairs(bucket) do
            if costs[i] ~= cost then continue end
            local cell = cells[i]
            local kind, num = bit32.extract(cell,16,8),bit32.extract(cell,24,8)
            if kind == 31 or kind == 63 then
                if cost <= cfg.warn then danger = true end
                continue
            end
            if kind == 29 and num > 0 and not runner.seen[num] then
                if not goal then goal = i end
                continue
            end
            if kind == 26 or kind == 10 or (kind == 29 and num ~= runner.current) then continue end
            if cost == r or (goal and cost >= cfg.warn) then continue end
            for j,delta in ipairs(offsets) do
                if bit32.band(restrictions[i],masks[j]) ~= 0 then continue end
                local next = i+delta
                local x,y = cx-r+(next-1)%w,cy-r+math.floor((next-1)/w)
                if x < 0 or y < 0 or x >= info[1] or y >= info[2] then continue end
                local v = cells[next]
                local game, front = v%256, bit32.extract(v,8,8)
                if game == 1 or game == 2 or game == 3 or front == 2 then continue end
                local ice = game == 9 or game == 12 or game == 144 or front == 9 or front == 12 or front == 144
                if ice and cfg.water == 2 then continue end
                local sum = cost + (if ice and cfg.water == 1 then 3 else 1)
                if sum > r or (costs[next] and costs[next] <= sum) then continue end
                costs[next],prev[next] = sum,i
                if not queue[sum] then queue[sum] = {} end
                table.insert(queue[sum],next)
            end
        end
    end
    while goal and goal ~= start do
        table.insert(route,{(cx-r+(goal-1)%w)*32+16,(cy-r+math.floor((goal-1)/w))*32+16})
        goal = prev[goal]
    end
end
weave.on("tick", function(t,swap)
    local id = weave.game.local_id()
    local a, cp = weave.world.actor(id), weave.world.checkpoint(id)
    if not a[1] or cp < 0 then table.clear(route) runners[id] = nil return end
    local runner = runners[id]
    if not runner or swap then
        runner = runner or {current=-1,seen={},order={}}
        runner.due = nil
        runners[id] = runner
    end
    local cx,cy = math.floor(a[2]/32),math.floor(a[3]/32)
    if runner.current ~= cp then
        if cp == 0 then table.clear(runner.seen) table.clear(runner.order)
        elseif runner.seen[cp] then
            while runner.order[#runner.order] ~= cp do runner.seen[table.remove(runner.order)] = nil end
        else
            runner.seen[cp] = true
            table.insert(runner.order,cp)
        end
        runner.current,runner.due = cp,nil
    end
    if runner.due and t < runner.due and t >= runner.due-5 then return end
    local key = cfg.water*128 + cfg.radius + cfg.warn*1024
    if runner.due and runner.x == cx and runner.y == cy and runner.key == key then return end
    runner.x,runner.y,runner.due,runner.key = cx,cy,t+5,key
    search(cx,cy,runner)
end)
weave.on("world.after_foreground", function()
    local a = weave.world.actor(weave.game.local_id())
    if #route == 0 or not a[1] then return end
    local x,y = a[2],a[3]
    local c = (if danger then 0xFF4E7000 else colors[cfg.color]) + math.floor(cfg.alpha*2.55)
    for i = #route,1,-1 do
        local p = route[i]
        if (x-p[1])^2 + (y-p[2])^2 > 160^2 then table.clear(batch) return end
        stroke(x,y,p[1],p[2],cfg.width,c)
        local k = time*2%1
        quad(x+(p[1]-x)*k,y+(p[2]-y)*k,cfg.width+2,cfg.width+2,0.785,0xFFFFFFDE)
        x,y = p[1],p[2]
    end
    ring(x,y,12+2*math.sin(time*4),cfg.width,c,20)
    flush()
end)
