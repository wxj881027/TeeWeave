-- id=best.debounce
-- name=Best 保留短按
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=当一次按下和松开发生在同一对输入采样之间时，将动作补入下一次采样。长按仍由玩家控制。
-- usage=只处理原版左右、跳跃和钩动作。游戏失去焦点或切换角色后放弃旧按下记录，不读取聊天按键。
-- parameters=短按跳跃、短按出钩、短按移动、最长等待 (毫秒)
-- tags=bc_input_debounce
-- permissions=game.input,game.control
-- required=game.input,game.control

local o = weave.options
local cfg = {
    jump = o.choice("jump", "短按跳跃", 1, "保留|忽略"),
    hook = o.choice("hook", "短按出钩", 1, "保留|忽略"),
    move = o.choice("move", "短按移动", 1, "保留|忽略"),
    limit = o.slider("limit", "最长等待 (毫秒)", 90, 15, 240),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local pending
local function clear() pending=nil end
weave.on("session.reset",clear)
weave.on("control.lost",clear)
weave.on("control.presses",function(presses) pending=presses end)
weave.on("control.sample",function(s)
    local p=pending
    pending=nil
    if not p or p[1]~=s[1] then return end
    local function recent(stamp)
        return stamp>=0 and stamp<=s[11] and s[11]-stamp<=cfg.limit
    end
    if cfg.jump==1 and s[5]==0 and recent(p[4]) then weave.control.jump(true) end
    if cfg.hook==1 and s[6]==0 and recent(p[5]) then weave.control.hook(true) end
    if cfg.move==1 and s[2]==0 and s[3]==0 and p[6]~=0 and recent(p[if p[6]<0 then 2 else 3]) then
        weave.control.move(p[6])
    end
end)
