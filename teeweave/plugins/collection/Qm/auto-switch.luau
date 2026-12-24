-- id=qm.auto-switch
-- name=Qm 锤醒切人
-- version=1.0.0
-- default=0
-- permissions=game.dummy

-- 本体与分身同时冻结时，如果队友先锤醒非受控角色，就切过去。自然解冻、自己锤醒或攻击来源不清时不切换。
local o = weave.options
local cfg = {
    delay = o.slider("delay", "切换冷却 (毫秒)", 900, 200, 5000),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.dummy") then print("等待授权 game.dummy") return end

-- 锤击事件不提供攻击者。只接受附近唯一一个近期挥锤的角色，歧义时跳过。
local function hitter(id, s, tick, events, actors)
    if s[1] ~= 1 then return nil end
    local near = false
    for i = 1,#events,4 do
        if events[i] == 1 and (events[i+1]-s[5])^2 + (events[i+2]-s[6])^2 <= 34^2 then
            near = true
            break
        end
    end
    if not near then return nil end
    local candidate
    for i = 1,#actors,18 do
        local other = actors[i]
        local age = tick - actors[i+8]
        if other ~= id and actors[i+7] == 0 and age >= 0 and age <= 4 then
            local p = weave.world.status(other)
            if p[1] == 1 and (p[5]-s[5])^2 + (p[6]-s[6])^2 <= 74^2 then
                if candidate then return nil end
                candidate = other
            end
        end
    end
    return candidate
end
local function awoke(id, s, c)
    if s[1] ~= 1 or s[8] ~= 0 or s[10] ~= 0 then return false end
    if s[7] ~= -1 and s[7] <= c[1] then return false end
    local by = hitter(id, s, c[1], weave.world.objects(4), weave.world.actors())
    return by and by ~= c[4] and by ~= c[5]
end
local last
weave.on("session.reset",function() last = nil end)
weave.on("tick",function(tick, swapped)
    local c = weave.world.clock()
    if swapped or not c[6] or c[5] < 0 or c[4] < 0 or c[7] == 1 then return end
    if last and tick >= last and tick-last < cfg.delay*c[2]/1000 then return end
    local active,other = c[4+c[6]],c[5-c[6]]
    local a = weave.world.status(active)
    if a[1] ~= 1 or a[7] == -2 or a[7] == 0 or a[8] == -2 or a[8] == 0 then return end
    if awoke(other, weave.world.status(other), c) and weave.control.swap() then last = tick end
end)
