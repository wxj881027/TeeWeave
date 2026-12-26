-- id=qm.water-hammer
-- name=Qm 水中卡锤高亮
-- version=1.1.0
-- default=0
-- category=外观
-- description=冻结时按住锤或钩会给角色染色。其他玩家只使用已经收到的近几帧队友输入。
-- usage=同时按住时优先用锤的颜色。服务器没有发送输入时不猜测。
-- parameters=角色范围、卡锤色、卡钩色、作用部位
-- tags=qm_water_hammer_highlight
-- permissions=render.style,game.input
-- required=render.style,game.input

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    hammer = o.choice("hammer", "卡锤色", 2, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    hook = o.choice("hook", "卡钩色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    where = o.choice("where", "作用部位", 1, "全身|仅身体|仅脚"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end
if not weave.allowed("game.input") then print("等待授权 game.input") return end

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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function style(id,a,i,c)
    if not frozen(a,i,c[1]) then return end
    local pressed = weave.world.held(id)
    if not pressed[1] then return end
    local key = if a[i+7] == 0 and pressed[1] == 1 then cfg.hammer elseif pressed[2] == 1 then cfg.hook else nil
    if not key then return end
    if cfg.where ~= 3 then set(id,"body",colors[key]+255) end
    if cfg.where ~= 2 then set(id,"feet",colors[key]+255) end
end
weave.on("render.players",function() each(style) end)
