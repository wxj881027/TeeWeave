-- id=rushie.hook-fly
-- name=Rushie 钩键带锤
-- version=1.0.0
-- default=0
-- permissions=game.input,game.dummy

-- 出钩同时让分身锤向受控角色。使用实际钩动作，兼容玩家改键。
-- 操作 连接分身后按住出钩键。
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.dummy") then print("等待授权 game.dummy") return end

weave.on("control.sample", function(s)
    if s[6] ~= 0 then weave.control.hammer() end
end)
