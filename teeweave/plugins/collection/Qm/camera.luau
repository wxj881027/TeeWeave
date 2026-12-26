-- id=qm.camera
-- name=Qm 速度与旁观镜头
-- version=2.0.0
-- default=0
-- category=镜头
-- description=镜头随运动方向偏移，高速时逐渐拉远。旁观时可平滑跟随目标，长距离跳转直接重置。
-- usage=速度镜头、动态视野和旁观平滑分别开关。仅当服务器允许缩放时动态视野生效，与其他缩放插件同时要求不同倍率时保留原版。
-- parameters=开启速度镜头、镜头响应、速度死区、垂直权重 (%)、线性提前 (毫秒)、偏移强度、平滑程度、方向、最大位移、场景、开启动态视野、强度、最大缩放 (%)、速度来源、开启旁观平滑、瞬移阈值
-- tags=qm_camera_drift qm_dynamic_fov qm_cinematic_camera 速度镜头 动态视野 旁观平滑镜头 qm.camera-drift qm.dynamic-fov qm.cinema
-- permissions=camera.control
-- required=camera.control
-- groups=drift_on|速度镜头,fov_on|动态视野,cinema_on|旁观平滑
-- conflicts=qm.camera-drift,qm.dynamic-fov,qm.cinema
-- imports=qm.camera-drift|curve|drift_curve,qm.camera-drift|threshold|drift_threshold,qm.camera-drift|vertical|drift_vertical,qm.camera-drift|ahead|drift_ahead,qm.camera-drift|amount|drift_amount,qm.camera-drift|smooth|drift_smooth,qm.camera-drift|reverse|drift_reverse,qm.camera-drift|max|drift_max,qm.camera-drift|when|drift_when,qm.dynamic-fov|amount|fov_amount,qm.dynamic-fov|smooth|fov_smooth,qm.dynamic-fov|limit|fov_limit,qm.dynamic-fov|axis|fov_axis,qm.cinema|smooth|cinema_smooth,qm.cinema|limit|cinema_limit,qm.cinema|mode|cinema_mode

local o = weave.options
local cfg = {
    drift_on = o.choice("drift_on", "开启速度镜头", 1, "开|关"),
    drift_curve = o.choice("drift_curve", "镜头响应", 1, "Qm 水平漂移|匀速前视"),
    drift_threshold = o.slider("drift_threshold", "速度死区", 0, 0, 12),
    drift_vertical = o.slider("drift_vertical", "垂直权重 (%)", 0, 0, 140),
    drift_ahead = o.slider("drift_ahead", "线性提前 (毫秒)", 140, 10, 600),
    drift_amount = o.slider("drift_amount", "偏移强度", 50, 0, 200),
    drift_smooth = o.slider("drift_smooth", "平滑程度", 80, 0, 100),
    drift_reverse = o.choice("drift_reverse", "方向", 1, "向前看|向后拖"),
    drift_max = o.slider("drift_max", "最大位移", 180, 20, 640),
    drift_when = o.choice("drift_when", "场景", 1, "游戏和回放|仅游戏|仅回放"),
    fov_on = o.choice("fov_on", "开启动态视野", 1, "开|关"),
    fov_amount = o.slider("fov_amount", "强度", 50, 0, 200),
    fov_smooth = o.slider("fov_smooth", "平滑程度", 80, 0, 100),
    fov_limit = o.slider("fov_limit", "最大缩放 (%)", 250, 100, 400),
    fov_axis = o.choice("fov_axis", "速度来源", 1, "合速度|水平速度|垂直速度"),
    cinema_on = o.choice("cinema_on", "开启旁观平滑", 1, "开|关"),
    cinema_smooth = o.slider("cinema_smooth", "平滑程度", 80, 0, 100),
    cinema_limit = o.slider("cinema_limit", "瞬移阈值", 950, 128, 4000),
    cinema_mode = o.choice("cinema_mode", "场景", 1, "游戏与回放|仅回放|仅游戏"),
}
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local drift, fov, cinema = {}, {}, {}
local groups = {drift = drift, fov = fov, cinema = cinema}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)


local ox, oy, prev = 0, 0, nil
local current, id = 1, nil
local px, py, conn
local function reset()
    prev, current, id, px = nil, 1, nil, nil
end
weave.on("session.reset", reset)
weave.on("options.changed", function(key)
    if key == "drift_on" then prev = nil end
    if key == "fov_on" then current, id = 1, nil end
    if key == "cinema_on" then px = nil end
end)
local function tracking(me, c, dt)
    if (drift.when == 2 and c[7] == 1) or (drift.when == 3 and c[7] == 0) then prev = nil return end
    if prev ~= me[1] then prev,ox,oy = me[1],0,0 end
    local function speed(v) return math.sign(v)*math.max(0,math.abs(v)-drift.threshold) end
    local x,y = speed(me[4]),speed(me[5])*drift.vertical/100
    local length = math.sqrt(x*x+y*y)
    local lead = if drift.curve==1 then 1+length/10 else c[2]*drift.ahead/1000
    local scale = math.min(drift.max/math.max(0.01,length),drift.amount*lead/50) * (if drift.reverse == 1 then 1 else -1)
    local k = if drift.smooth == 0 then 1 else math.clamp(dt*math.max(0.1,10-0.1*drift.smooth),0,1)
    ox += (x*scale-ox)*k
    oy += (y*scale-oy)*k
    if ox*ox+oy*oy>0.001 then weave.camera.pan(ox,oy) end
end
local function zoomOut(a, dt)
    if a[1]~=id then current,id=1,a[1] end
    local speed=if fov.axis==1 then math.sqrt(a[4]^2+a[5]^2) elseif fov.axis==2 then math.abs(a[4]) else math.abs(a[5])
    local target=math.min(fov.limit/100,1+speed*(1+speed/10)*fov.amount/25000)
    local k=if fov.smooth==0 then 1 else math.clamp(dt*math.max(0.1,10-0.1*fov.smooth),0,1)
    current+=(target-current)*k
    if current>1.0001 then weave.camera.zoom(current) end
end
local function spectate(x, y, zoom, dt, c)
    if (cinema.mode == 2 and c[7] == 0) or (cinema.mode == 3 and c[7] ~= 0) then px = nil return end
    if not px or conn ~= c[6] or (x-px)^2+(y-py)^2 > (cinema.limit*zoom)^2 then px,py,conn = x,y,c[6] end
    local k = if cinema.smooth == 0 then 1 else 1-math.exp(-math.clamp(dt,0,0.2)*320/cinema.smooth)
    px += (x-px)*k
    py += (y-py)*k
    weave.camera.center(px,py)
end
weave.on("camera.update", function(x, y, zoom, spec, dt)
    if spec then
        prev, current, id = nil, 1, nil
        if cinema.on == 1 then spectate(x, y, zoom, dt, weave.world.clock()) end
        return
    end
    px = nil
    if drift.on ~= 1 and fov.on ~= 1 then return end
    local actor = weave.world.actor(weave.game.local_id())
    if not actor[1] then reset() return end
    if drift.on == 1 then tracking(actor, weave.world.clock(), dt) end
    if fov.on == 1 then zoomOut(actor, dt) end
end)
