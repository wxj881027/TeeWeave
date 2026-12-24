-- id=qm.skin-outline
-- name=Qm 皮肤描边
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 沿身体与两只脚的皮肤贴图加一圈纯色边线，跟随动作和转向。
-- 操作 描边单位为 0.1 世界像素。按皮肤原有轮廓的透明度上色。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "生效范围", 2, "自己|本体和分身|所有人|其他玩家"),
    width = o.slider("width", "线宽 (十分之一像素)", 25, 2, 120),
    color = o.choice("color", "边线颜色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白|墨黑"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}

local function outline(id)
    local c=(colors[cfg.color] or 0x10122300)+math.floor(cfg.alpha*2.55)
    weave.render.outline(id,c,c,0,cfg.width/10)
end
weave.on("render.players",function() each(outline) end)
