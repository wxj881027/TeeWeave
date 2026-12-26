-- id=entity.freeze-kill
-- name=Entity 冻结自杀
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=持续冻结后代你请求自杀。默认要求已起跑、角色静止且视野内没有队友。可能丢失整场进度。
-- usage=每次连续冻结最多请求一次。不会绕过自杀保护。服务器练习队、本地练习和复制动作期间停用。
-- parameters=冻结等待 (毫秒)、生效范围、要求静止、同队在视野内、冻结条件
-- tags=ec_freeze_kill
-- permissions=game.kill
-- required=game.kill

local o = weave.options
local cfg = {
    wait = o.slider("wait", "冻结等待 (毫秒)", 1500, 250, 10000),
    start = o.choice("start", "生效范围", 1, "仅起跑后|包括起跑前"),
    still = o.choice("still", "要求静止", 1, "是|否"),
    near = o.choice("near", "同队在视野内", 1, "暂缓|继续"),
    full = o.choice("full", "冻结条件", 1, "仍在冻结区|任意冻结"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.kill") then print("等待授权 game.kill") return end

local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local since,owner,sent,bounds
local function reset() since,owner,sent,bounds = nil,nil,nil,nil end
weave.on("session.reset",reset)
weave.on("world.before_players",function()
    if cfg.near == 1 then bounds = weave.world.bounds() end
end)
weave.on("tick",function(tick,swapped)
    local c,r = weave.world.clock(),weave.game.race()
    if swapped or not c[6] or c[7] == 1 or r[3] ~= 0 or r[4] ~= 0 then since = nil return end
    local id = c[4+c[6]]
    local a = weave.world.actor(id)
    if not a[1] or not frozen(a,1,tick) then reset() return end
    if owner ~= id then owner,sent,since = id,false,nil end
    if sent then return end
    local s = weave.world.status(id)
    if s[1] ~= 1 or s[10] ~= 0 or s[4] == 1 or cfg.start == 1 and r[1] < 0 then since = nil return end
    if cfg.still == 1 and (math.abs(a[4]) > 0.1 or math.abs(a[5]) > 0.6) then since = nil return end
    if cfg.full == 1 and a[16] ~= -1 then
        local q = weave.map.tile(s[5],s[6])
        if q[1] ~= 9 and q[3] ~= 9 and bit32.band(a[17],3) == 0 then since = nil return end
    end
    if cfg.near == 1 then
        if not bounds or not bounds[4] then since = nil return end
        local players = weave.world.actors()
        for i = 1,#players,18 do
            local x,y = players[i+1],players[i+2]
            if players[i] ~= id and players[i+14] == a[15] and x >= bounds[1] and x <= bounds[3] and y >= bounds[2] and y <= bounds[4] then
                since = nil
                return
            end
        end
    end
    if not since or tick < since then since = tick end
    if (tick-since)*1000 >= cfg.wait*c[2] then
        sent = weave.game.kill()
        since = tick
    end
end)
