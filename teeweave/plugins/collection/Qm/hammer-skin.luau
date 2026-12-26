-- id=qm.hammer-skin
-- name=Qm 锤击换肤
-- version=1.1.0
-- default=0
-- category=外观
-- description=锤中另一名可见玩家后，在本地借用对方已加载的皮肤。离开、切图或停用时复原。
-- usage=多人同时命中或攻击者不明时跳过。不会修改服务器资料。
-- parameters=生效角色、持续秒数 (0 直到换肤)
-- tags=qm_hammer_swap_skin
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    target = o.choice("target", "生效角色", 1, "当前|本体和分身"),
    duration = o.slider("duration", "持续秒数 (0 直到换肤)", 0, 0, 600),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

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
local borrowed = {}
weave.on("session.reset",function() table.clear(borrowed) end)
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[6] then return end
    local events = weave.world.objects(4)
    if #events == 0 then return end
    local actors = weave.world.actors()
    local hits = {}
    for i = 1,#actors,18 do
        local id = actors[i]
        local s = weave.world.status(id)
        local by = hitter(id,s,tick,events,actors)
        if by and (by == c[4+c[6]] or cfg.target == 2 and (by == c[4] or by == c[5])) then
            hits[by] = if hits[by] then -1 else id
        end
    end
    for by,id in pairs(hits) do
        if id >= 0 then borrowed[by] = {id,weave.game.name(id),tick} end
    end
end)
weave.on("render.players",function()
    local c = weave.world.clock()
    if not c[6] then return end
    for id,v in pairs(borrowed) do
        if id ~= c[4] and id ~= c[5] or v[2] == "" or v[2] ~= weave.game.name(v[1]) or c[1] < v[3] or
            cfg.duration > 0 and c[1]-v[3] > c[2]*cfg.duration then
            borrowed[id] = nil
        elseif cfg.target == 2 or id == c[4+c[6]] then
            weave.render.set(id,"skin",v[1])
        end
    end
end)
