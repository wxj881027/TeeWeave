-- id=qm.camera-drift
-- name=Qm 速度镜头
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 根据角色速度给镜头添加提前量，支持反向拖曳、平滑过渡和限幅。
-- 操作 默认随水平速度漂移，可改为线性提前取景并提升垂直权重。只改变本地画面。
local o = weave.options
local cfg = {
    curve = o.choice("curve", "镜头响应", 1, "Qm 水平漂移|匀速前视"),
    threshold = o.slider("threshold", "速度死区", 0, 0, 12),
    vertical = o.slider("vertical", "垂直权重 (%)", 0, 0, 140),
    ahead = o.slider("ahead", "线性提前 (毫秒)", 140, 10, 600),
    amount = o.slider("amount", "偏移强度", 50, 0, 200),
    smooth = o.slider("smooth", "平滑程度", 80, 0, 100),
    reverse = o.choice("reverse", "方向", 1, "向前看|向后拖"),
    max = o.slider("max", "最大位移", 180, 20, 640),
    when = o.choice("when", "场景", 1, "游戏和回放|仅游戏|仅回放"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local ox,oy,prev = 0,0,nil
weave.on("session.reset", function() prev = nil end)
weave.on("camera.update", function(_,_,_,spectating,dt)
    local c = weave.world.clock()
    local me = weave.world.actor(weave.game.local_id())
    if not me[1] or spectating or (cfg.when == 2 and c[7] == 1) or (cfg.when == 3 and c[7] == 0) then prev = nil return end
    if prev ~= me[1] then prev,ox,oy = me[1],0,0 end
    local function speed(v) return math.sign(v)*math.max(0,math.abs(v)-cfg.threshold) end
    local x,y = speed(me[4]),speed(me[5])*cfg.vertical/100
    local length = math.sqrt(x*x+y*y)
    local lead = if cfg.curve==1 then 1+length/10 else c[2]*cfg.ahead/1000
    local scale = math.min(cfg.max/math.max(0.01,length),cfg.amount*lead/50) * (if cfg.reverse == 1 then 1 else -1)
    local k = if cfg.smooth == 0 then 1 else math.clamp(dt*math.max(0.1,10-0.1*cfg.smooth),0,1)
    ox += (x*scale-ox)*k
    oy += (y*scale-oy)*k
    if ox*ox+oy*oy>0.001 then weave.camera.pan(ox,oy) end
end)
