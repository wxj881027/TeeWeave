-- id=rushie.precision
-- name=Rushie 低灵敏度切换
-- version=1.0.0
-- default=0
-- permissions=game.input,game.pointer

-- 按下动作键后降低鼠标移动倍率，可以按住或切换使用。
-- 操作 绑定 +tw_action rushie.precision。失焦、进入菜单或断线后复位。多个插件同时要求不同倍率时，使用原游戏倍率。
local o = weave.options
local cfg = {
    mode = o.choice("mode", "触发方式", 1, "按住|开关"),
    factor = o.slider("factor", "移动倍率 (%)", 25, 5, 100),
    scope = o.choice("scope", "生效对象", 1, "本体和分身|本体|分身"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.pointer") then print("等待授权 game.pointer") return end

local active=false
local function reset() active=false end
weave.on("control.lost",reset)
weave.on("session.reset",reset)
weave.on("options.changed",function(key) if key=="mode" then reset() end end)
weave.on("game.action",function(key,down)
    if key~="rushie.precision" then return end
    if cfg.mode==1 then active=down elseif down then active=not active end
end)
weave.on("control.pointer",function(conn)
    if active and (cfg.scope==1 or cfg.scope==conn+2) and cfg.factor~=100 then
        weave.control.sensitivity(cfg.factor/100,cfg.factor/100)
    end
end)
