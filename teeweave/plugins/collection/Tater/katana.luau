-- id=tater.katana
-- name=Tater 冻结武士刀
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 角色冻结时显示武士刀外观，解冻后交还原版武器绘制。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    spark = o.choice("spark", "闪光", 1, "保留|关闭"),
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end
local function style(id,a,i,c)
    if not frozen(a,i,c[1]) then return end
    set(id,"visible_weapon",1)
    set(id,"sprite",5)
    if cfg.spark == 2 then set(id,"sparkle",0) end
end
weave.on("render.players",function() each(style) end)
