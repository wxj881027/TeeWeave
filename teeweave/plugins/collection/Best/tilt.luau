-- id=best.tilt
-- name=Best 动态倾斜镜头
-- version=1.1.0
-- default=0
-- category=镜头
-- description=随本地角色横向速度平滑倾斜世界，静止时回正。准星跟随投影，HUD 保持水平。
-- usage=需要相机授权。转动时裁掉画面边缘以填满窗口。调整过渡速度或减小角度可以减轻眩晕。
-- parameters=最大倾斜角 (度)、过渡速度、满角速度 (格/秒)、倾斜方向
-- tags=bc_dynamic_camera
-- permissions=camera.control
-- required=camera.control

local o = weave.options
local cfg = {
    strength = o.slider("strength", "最大倾斜角 (度)", 6, 1, 30),
    speed = o.slider("speed", "过渡速度", 5, 1, 10),
    threshold = o.slider("threshold", "满角速度 (格/秒)", 16, 1, 100),
    direction = o.choice("direction", "倾斜方向", 1, "跟随|反向"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local roll, prev = 0, -1
weave.on("session.reset",function() roll, prev = 0, -1 end)
weave.on("camera.update",function(_,_,_,spectating,dt)
    local id = weave.game.local_id()
    if prev ~= id then prev, roll = id, 0 end
    local a = weave.world.actor(id)
    if spectating or not a[4] then roll = 0 return end
    local speed = a[4] * weave.world.clock()[2] / 32
    local target = math.rad(cfg.strength)*math.clamp(speed/cfg.threshold,-1,1)
    if cfg.direction == 2 then target = -target end
    roll += (target-roll)*(1-math.exp(-cfg.speed*2*math.clamp(dt,0,0.10)))
    if math.abs(roll)<0.00005 and target == 0 then roll = 0 return end
    if roll ~= 0 then weave.camera.roll(math.clamp(roll,-math.pi/6,math.pi/6)) end
end)
