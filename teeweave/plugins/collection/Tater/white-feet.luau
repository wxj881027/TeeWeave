-- id=tater.white-feet
-- name=Tater 纯色脚部
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 单独为可见角色的脚部上色，不改变衣服或其他人的设置。
-- 操作 默认纯白。沿用角色当前的脚部纹理，深色阴影可能仍然可见。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 3, "自己|本体和分身|所有人|其他玩家"),
    shade = o.slider("shade", "亮度 (%)", 100, 15, 100),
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
local function style(id)
    local level = math.floor(cfg.shade*255/100)
    set(id,"feet",level*0x1010100+255)
end
weave.on("render.players",function() each(style) end)
