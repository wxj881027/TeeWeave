-- id=rushie.no-flakes
-- name=Rushie 隐藏冻结雪花
-- version=1.1.0
-- default=0
-- category=画面与声音
-- description=只取消选定角色周围的冻结雪花，保留冰冻状态和其他特效。
-- usage=选择作用角色，当目标进入冻结状态时隐藏其雪花。解冻逻辑不变。
-- parameters=角色范围
-- tags=rc_hide_frozen_flakes_effect
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local set = weave.render.set
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local row = weave.world.actor(weave.game.local_id())
        if row[1] then fn(row[1],row,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end
local function style(id) set(id,"flakes",0) end
weave.on("render.players",function() each(style) end)
