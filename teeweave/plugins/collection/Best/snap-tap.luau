-- id=best.snap-tap
-- name=Best Snap Tap
-- version=1.1.0
-- default=0
-- category=输入控制
-- description=左右同时按下时优先最后按下的方向，释放后恢复仍然按住的方向。
-- usage=沿用原版左右键。按住左键再按右键时转向右边，松开右键后继续向左。切换延迟为 0 时立即切换。
-- parameters=双按时切换延迟 (ms)
-- tags=bc_snap_tap
-- permissions=game.input,game.control
-- required=game.input,game.control

local o = weave.options
local cfg = {
    delay = o.slider("delay", "双按时切换延迟 (ms)", 0, 0, 200),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.control") then print("等待授权 game.control") return end

local left, right, slot, wanted, before, due, edge
local function reset()
    edge = nil
    left, right, slot, wanted, before, due = false, false, -1, 0, 0, 0
end
reset()
weave.on("control.lost", reset)
weave.on("session.reset", reset)
weave.on("control.presses",function(p)
    if p[6]~=0 then edge=p end
end)
weave.on("control.sample", function(s)
    local press=edge
    edge=nil
    if s[1] ~= slot then reset() slot = s[1] end
    local l, r = s[2] ~= 0, s[3] ~= 0
    if not l or not r then
        wanted, before, due = s[4], s[4], 0
    elseif press and press[1]==s[1] then
        -- 本轮内先后按下两个方向，或松开再按下同一个方向时，用实际按下顺序。
        if wanted~=press[6] then before=if wanted~=0 then wanted else before end
        wanted=press[6]
        due=press[if wanted<0 then 2 else 3]+cfg.delay
    elseif l ~= left or r ~= right then
        -- 载入插件前已按住时没有边沿信息，保留已有输入。
        wanted = if left == right then 0 elseif left then 1 else -1
        due = s[11] + cfg.delay
    end
    left, right = l, r
    if l and r and wanted ~= 0 then weave.control.move(if s[11] >= due then wanted else before) end
end)
