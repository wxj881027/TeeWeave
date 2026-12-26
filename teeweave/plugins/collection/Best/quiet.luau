-- id=best.quiet
-- name=Best 只听自己
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=过滤其他玩家的钩索附着、锤击和二段跳，保留本体和分身的声音。
-- usage=服务器锤击、附着事件不含来源 ID。按本体与分身的出锤范围和钩索变化估算，同一时刻多人操作可能误判。分类静音优先。
-- parameters=其他玩家的钩索附着、其他玩家的锤击、其他玩家的二段跳
-- tags=bc_mute_others_hook
-- permissions=sound.filter
-- required=sound.filter

local o = weave.options
local cfg = {
    other_hook = o.choice("other_hook", "其他玩家的钩索附着", 1, "静音|保留"),
    other_hammer = o.choice("other_hammer", "其他玩家的锤击", 1, "静音|保留"),
    other_airjump = o.choice("other_airjump", "其他玩家的二段跳", 1, "静音|保留"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("sound.filter") then print("等待授权 sound.filter") return end

weave.on("sound.filters", function()
    for key, value in pairs(cfg) do
        if value == 1 then weave.sound.mute(key) end
    end
end)
