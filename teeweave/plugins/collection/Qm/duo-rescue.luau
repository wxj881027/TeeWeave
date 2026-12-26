-- id=qm.duo-rescue
-- name=Qm 双人练习救援
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=仅在服务器明确标记的两人练习队中，两人持续冻结后各请求一次 /r。队中有其他玩家时暂停。
-- usage=本地练习可在 Qm 本地练习的「冻结自动回点」里选择两人都冻结。
-- parameters=冻结阈值 (Tick)
-- tags=qm_duo_practice_auto_rescue
-- permissions=game.rescue
-- required=game.rescue

local o = weave.options
local cfg = {
    wait = o.slider("wait", "冻结阈值 (Tick)", 100, 10, 500),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.rescue") then print("等待授权 game.rescue") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local since, done
local function reset() since,done = nil,false end
weave.on("session.reset",reset)
weave.on("tick",function(tick)
    local c = weave.world.clock()
    if not c[5] or c[5] < 0 or c[4] < 0 or c[4] == c[5] or c[7] == 1 then reset() return end
    if weave.game.race()[3] ~= 0 then since = nil return end
    for i = 4,5 do
        local s = weave.world.status(c[i])
        if s[1] ~= 1 or s[2] ~= 0 or s[3] ~= 0 or s[4] ~= 1 or s[10] ~= 0 then since = nil return end
        local a = weave.world.actor(c[i])
        if not a[1] or not frozen(a,1,tick) then reset() return end
    end
    if done then return end
    local players = teams()
    local team = players[c[4]]
    if not team or team < 1 or team >= weave.world.team_limit() or team ~= players[c[5]] then since = nil return end
    for id,t in pairs(players) do
        if id ~= c[4] and id ~= c[5] and team == t then since = nil return end
    end
    if not since or tick < since then since = tick end
    if tick - since > cfg.wait then
        done = true
        weave.game.rescue(0)
        weave.game.rescue(1)
    end
end)
