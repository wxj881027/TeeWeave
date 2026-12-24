-- id=qm.dynamic-fov
-- name=Qm 动态视野
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 按移动速度平滑扩大视野，停下后回到玩家原先的缩放。
-- 操作 受原版允许的缩放范围限制。只改变当前主视角，不保存游戏缩放值。
local o = weave.options
local cfg = {
    amount = o.slider("amount", "强度", 50, 0, 200),
    smooth = o.slider("smooth", "平滑程度", 80, 0, 100),
    limit = o.slider("limit", "最大缩放 (%)", 250, 100, 400),
    axis = o.choice("axis", "速度来源", 1, "合速度|水平速度|垂直速度"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local current,id=1,nil
weave.on("session.reset",function() current,id=1,nil end)
weave.on("camera.update",function(_,_,_,spec,dt)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] or spec then current,id=1,nil return end
    if a[1]~=id then current,id=1,a[1] end
    local speed=if cfg.axis==1 then math.sqrt(a[4]^2+a[5]^2) elseif cfg.axis==2 then math.abs(a[4]) else math.abs(a[5])
    local target=math.min(cfg.limit/100,1+speed*(1+speed/10)*cfg.amount/25000)
    local k=if cfg.smooth==0 then 1 else math.clamp(dt*math.max(0.1,10-0.1*cfg.smooth),0,1)
    current+=(target-current)*k
    if current>1.0001 then weave.camera.zoom(current) end
end)
