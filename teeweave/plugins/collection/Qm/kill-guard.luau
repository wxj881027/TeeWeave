-- id=qm.kill-guard
-- name=Qm 起跑防误杀
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=起跑后可拦截 kill。连续确认只计算不同时刻的按压，换图或切换角色后重置。
-- usage=默认 500 毫秒内连按两次放行一次。仅拦截客户端 kill 命令，无法阻止服务器判定的死亡。
-- parameters=保护方式、确认次数、进服后延迟开启（秒）、生效范围
-- tags=qm_self_kill_enabled
-- permissions=game.guard
-- required=game.guard

local o = weave.options
local cfg = {
    mode = o.choice("mode", "保护方式", 1, "快速连按确认|始终阻止"),
    count = o.slider("count", "确认次数", 2, 2, 6),
    delay = o.slider("delay", "进服后延迟开启（秒）", 0, 0, 900),
    scope = o.choice("scope", "生效范围", 1, "起跑后|整局"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.guard") then print("等待授权 game.guard") return end

local runners, since, count, last, target, both = {}, nil, 0, nil, nil, false
local function clear() last, count = nil, 0 end
weave.on("session.reset", function() table.clear(runners) since = nil clear() end)
weave.on("game.death", function(id) runners[id] = nil clear() end)
weave.on("tick", function(tick, swap)
    local c, race = weave.world.clock(), weave.game.race()
    if not c[6] or c[7] ~= 0 then return end
    if not since or since > tick then since = tick end
    if swap then clear() end
    for i = 4, 5 do
        local id = c[i]
        if id < 0 then continue end
        local a = weave.world.actor(id)
        if not a[1] then continue end
        local r = runners[id]
        if not r then r = {} runners[id] = r end
        local onStart = false
        local n = if r.x then math.min(24, math.ceil(math.max(math.abs(a[2] - r.x), math.abs(a[3] - r.y)) / 12)) else 0
        for j = if n > 0 and n < 24 then 1 else n, n do
            local t = if n == 0 then 1 else j / n
            local x = (r.x or a[2]) * (1 - t) + a[2] * t
            local y = (r.y or a[3]) * (1 - t) + a[3] * t
            local tiles = weave.map.tile(x, y)
            onStart = tiles[1] == 33 or tiles[3] == 33
            if onStart then r.crossed = true end
        end
        if not onStart and (r.crossed or (i == 4 + c[6] and race[1] and race[1] >= 0)) then r.started = true end
        r.x, r.y = a[2], a[3]
    end
    for id in pairs(runners) do if c[4] ~= id and c[5] ~= id then runners[id] = nil end end
end)
weave.on("control.kill", function(slot, copy, ms)
    local c = weave.world.clock()
    if not since or not c[1] or c[1] - since < cfg.delay * c[2] then clear() return end
    local a, b = runners[c[4 + slot]], runners[c[5 - slot]]
    if cfg.scope == 1 and not ((a and a.started) or (copy and b and b.started)) then clear() return end
    if cfg.mode == 1 then
        if slot ~= target or copy ~= both or not last or ms - last > 500 then clear() end
        if not last or ms - last >= 20 then count += 1 last = ms end
        target, both = slot, copy
        if count >= cfg.count then clear() return end
    end
    weave.control.cancel_kill()
end)
