-- id=qm.auto-lock
-- name=Qm 自动锁队
-- version=1.1.0
-- default=0
-- category=组队与社交
-- description=加入有效队伍后计时，对同一个队伍只锁一次。离队、换队和断开会取消待处理请求。
-- usage=开启时已在队伍中也会计时。0 秒代表立即请求，服务器可拒绝锁队。
-- parameters=锁队延迟（秒）、范围、成员条件
-- tags=qm_auto_team_lock
-- permissions=game.team
-- required=game.team

local o = weave.options
local cfg = {
    delay = o.slider("delay", "锁队延迟（秒）", 5, 0, 30),
    scope = o.choice("scope", "范围", 1, "本体和分身|仅本体|仅分身"),
    alone = o.choice("alone", "成员条件", 1, "不限|只有自己和分身"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.team") then print("等待授权 game.team") return end

local function teams()
    local out, a = {}, weave.world.teams()
    for i = 1, #a, 2 do out[a[i]] = a[i+1] end
    return out
end
local pending = {}
weave.on("session.reset", function() table.clear(pending) end)
weave.on("tick", function(t)
    local c = weave.world.clock()
    if not c[1] or c[7] ~= 0 then return end
    local map, live = teams(), {}
    local limit = weave.world.team_limit()
    for conn = 0, 1 do
        if cfg.scope ~= 1 and cfg.scope ~= conn + 2 then continue end
        local team = map[c[4 + conn]]
        if not team or team <= 0 or team >= limit or live[team] then continue end
        live[team] = true
        local record = pending[team]
        if not record or t < record.joined then record = {joined = t} pending[team] = record end
        if record.sent or t - record.joined < cfg.delay * c[2] then continue end
        if cfg.alone == 2 then
            local other = false
            for id, group in pairs(map) do
                if id ~= c[4] and id ~= c[5] and group == team then other = true break end
            end
            if other then record.sent = true continue end
        end
        if weave.team.lock(conn) then record.sent = true end
    end
    for team in pairs(pending) do if not live[team] then pending[team] = nil end end
end)
