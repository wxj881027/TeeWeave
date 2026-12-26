-- id=qm.split
-- name=Qm 双人分队
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=按键让本体和分身分入两个空闲队，再按一次请求恢复之前的队伍。
-- usage=给「分队或恢复」绑定空闲键。先连好分身。队伍占用、锁队和换队冷却由服务器判定。禁用时不会发送恢复指令。
-- parameters=分队后锁队、再次触发
-- tags=qm_solo_split_restore_team
-- permissions=game.bind,game.team
-- required=game.bind,game.team
-- actions=qm.split|分队或恢复

local o = weave.options
local cfg = {
    lock = o.choice("lock", "分队后锁队", 1, "开|关"),
    restore = o.choice("restore", "再次触发", 1, "恢复原队|都回公共队"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end
if not weave.allowed("game.team") then print("等待授权 game.team") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local saved, target, since, locked
local function reset() saved, target, since, locked = nil, nil, nil, nil end
weave.on("session.reset", reset)
weave.on("game.binding", function(action, down)
    if action ~= "qm.split" or not down then return end
    local c = weave.world.clock()
    if not c[4] or c[4] < 0 or c[5] < 0 then reset() return end
    local map = teams()
    local a, b = map[c[4]], map[c[5]]
    if not a or not b or (since and c[1] - since < c[2]) then return end
    if saved then
        if saved.main == c[4] and saved.dummy == c[5] then
            -- 只处理仍在我们目标队的角色。手工换队后不抢回。
            for i = 0, 1 do
                if map[c[4 + i]] == target[i] then weave.team.join(i, if cfg.restore == 1 then saved[i] else 0) end
            end
        end
        reset()
        return
    end
    local limit, busy = weave.world.team_limit(), {}
    for id, group in pairs(map) do if id ~= c[4] and id ~= c[5] then busy[group] = true end end
    local function take(team)
        if team > 0 and team < limit and not busy[team] then busy[team] = true return team end
        for i = 1, limit - 1 do
            if not busy[i] then busy[i] = true return i end
        end
    end
    local u = take(a)
    local v = take(b)
    if not u or not v then print("没有两个可用的队伍") return end
    saved = {[0] = a, b, main = c[4], dummy = c[5]}
    target, since, locked = {[0] = u, v}, c[1], {}
    if a ~= u then weave.team.join(0, u) end
    if b ~= v then weave.team.join(1, v) end
end)
weave.on("tick", function(tick)
    if not saved then return end
    local c = weave.world.clock()
    if c[4] ~= saved.main or c[5] ~= saved.dummy or tick < since then reset() return end
    if cfg.lock == 2 or tick - since < c[2] * 1.2 or tick - since > c[2] * 8 then return end
    local map = teams()
    for i = 0, 1 do
        if not locked[i] and map[c[4+i]] == target[i] then locked[i] = weave.team.lock(i) end
    end
end)
