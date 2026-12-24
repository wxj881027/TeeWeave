-- id=tater.gun
-- name=Tater 统一手枪外观
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 将霰弹枪、榴弹和激光的武器图像临时换成手枪，可按武器类型着色。保留锤子和忍者。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    tint = o.choice("tint", "类型着色", 1, "开|关"),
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
local palettes = {[2]=0xFFB750FF,[3]=0xFF645FFF,[4]=0x68CBFFFF}
local function style(id,a,i)
    local tint = palettes[a[i+7]]
    if not tint then return end
    set(id,"sprite",1)
    if cfg.tint == 1 then set(id,"weapon",tint) end
end
weave.on("render.players",function() each(style) end)
