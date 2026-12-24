-- id=best.fine-zoom
-- name=Best 分档缩放
-- version=1.0.0
-- default=0
-- permissions=game.input,camera.control

-- 独立动作键细调世界相机缩放。按下反向键时可立即逆转镜头。仅在服务器允许缩放时改变画面。
-- 操作 分别绑定 +tw_action best.in、+tw_action best.out、+tw_action best.reset。与动态视野同时修改缩放且请求不同时保留原版。
local o = weave.options
local cfg = {
    step = o.slider("step", "每档缩放 (千分比)", 50, 10, 350),
    time = o.slider("time", "过渡时间 (毫秒)", 140, 0, 1000),
    reverse = o.choice("reverse", "立即反向", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local target,current = 1,1
weave.on("session.reset",function() target,current = 1,1 end)
weave.on("game.action",function(key,down)
    if not down then return end
    if key == "best.reset" then target = 1 return end
    if key ~= "best.in" and key ~= "best.out" then return end
    local dir = if key == "best.in" then -1 else 1
    if (target-current)*dir < 0 and cfg.reverse == 1 then target = current end
    target = math.clamp(target*(1+cfg.step/1000)^dir,0.25,4)
end)
weave.on("camera.update",function(_,_,_,_,dt)
    if current == 1 and target == 1 then return end
    current += (target-current)*(if cfg.time == 0 then 1 else 1-math.exp(-math.max(0,dt)*4600/cfg.time))
    if math.abs(current-target) < 0.0003 then current = target end
    weave.camera.zoom(current)
end)
