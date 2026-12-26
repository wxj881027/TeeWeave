-- id=freeze.stats
-- name=掉水计数服务
-- version=1.1.0
-- author=TeeWeave
-- category=练习与保护
-- description=分别统计本体和分身进入冻结的次数，供其他插件读取。
-- usage=单独运行时没有画面。搭配「掉水计数 HUD」查看，首次看见角色已冻结时不计数。
-- tags=冻结 掉水 统计 服务

local tracks = {}
local previousConnection = -1

weave.on("session.reset", function()
    table.clear(tracks)
    previousConnection = -1
end)

weave.on("tick", function(tick, swapped)
    local connection = weave.game.connection()
    if connection < 0 then return end
    local id = weave.game.local_id()
    local player = weave.game.player(id)
    local track = tracks[connection]
    if not track or tick < track.tick then
        -- 回放倒退时重新建立基线，不重播上段时间线的通知。
        track = {total = 0}
        tracks[connection] = track
    end
    if swapped or previousConnection ~= connection or id ~= track.id then
        track.frozen = nil
    end
    previousConnection = connection
    track.id, track.tick = id, tick
    if player[8] ~= 1 or player[13] ~= 1 then
        track.frozen = nil
        return
    end
    local frozen = player[9] == -1 or player[9] > tick
    -- 只统计连续可见快照中的非冻结到冻结。缺失样本和初始冻结都不能算一次掉水。
    if track.frozen == false and frozen then
        track.total += 1
    end
    track.frozen = frozen
end)

weave.provide("freeze.stats.current", "->numbers", function()
    local track = tracks[weave.game.connection()]
    if not track or track.frozen == nil then return {} end
    return {track.total, if track.frozen then 1 else 0}
end, "Observed freeze entries and current frozen flag for the selected connection. Empty if unavailable.")
