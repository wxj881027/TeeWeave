-- id=best.frozen-skin
-- name=Best 冰冻外观
-- version=1.1.0
-- default=0
-- category=外观
-- description=冻结时临时使用当前已加载的一套外观，解冻后立即恢复。
-- usage=不按名称下载新皮肤。需要目标玩家当前在本服。
-- parameters=角色范围、借用外观、玩家编号、暗化 (%)
-- tags=bc_frozen_skin
-- permissions=render.style
-- required=render.style

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    source = o.choice("source", "借用外观", 1, "保留自身皮肤|受控角色|分身|指定玩家编号"),
    id = o.slider("id", "玩家编号", 0, 0, 127),
    dark = o.slider("dark", "暗化 (%)", 15, 0, 80),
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
local function dim(c,k)
    return math.floor(bit32.extract(c,24,8)*k)*16777216 + math.floor(bit32.extract(c,16,8)*k)*65536 +
        math.floor(bit32.extract(c,8,8)*k)*256 + 255
end
local function style(id,a,i,c)
    if not frozen(a,i,c[1]) then return end
    local src = if cfg.source == 1 then id elseif cfg.source == 2 then c[4+c[6]] elseif cfg.source == 3 then c[5] else cfg.id
    local colors = weave.world.colors(src)
    if not colors[1] or not set(id,"skin",src) then return end
    if cfg.dark > 0 then
        local k = 1-cfg.dark/100
        set(id,"body",dim(colors[1],k))
        set(id,"feet",dim(colors[2],k))
    end
end
weave.on("render.players",function() each(style) end)
