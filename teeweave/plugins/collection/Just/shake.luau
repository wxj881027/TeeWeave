-- id=just.shake
-- name=Just 撞击镜头反馈
-- version=1.0.0
-- default=0
-- permissions=camera.control

-- 附近爆炸、锤击和高速撞墙给镜头一个短暂的衰减振动，按触发距离减弱。
-- 操作 对镜头晃动敏感时请保持关闭。与其他偏移插件请求不同值时保留原版镜头。
local o = weave.options
local cfg = {
    explosion = o.choice("explosion", "爆炸", 1, "开|关"),
    hammer = o.choice("hammer", "锤击", 1, "开|关"),
    wall = o.choice("wall", "撞墙", 1, "开|关"),
    power = o.slider("power", "强度 (%)", 60, 1, 200),
    radius = o.slider("radius", "影响距离", 570, 80, 1800),
    length = o.slider("length", "衰减 (毫秒)", 280, 60, 600),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("camera.control") then print("等待授权 camera.control") return end

local time,force,phase,last,prev=0,0,0,nil,nil
weave.on("session.reset",function() time,force,phase,last,prev=0,0,0,nil,nil end)
weave.on("tick",function(t,swap)
    if t==last then return end
    last=t
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then prev=nil return end
    local e=weave.world.objects(4)
    local function impulse(strength)
        force=math.min(12,force+strength)
        time=0
    end
    for i=1,#e,4 do
        local strength=if cfg.explosion==1 and e[i]==2 then 8 elseif cfg.hammer==1 and e[i]==1 then 2.8 else 0
        local d=math.sqrt((e[i+1]-a[2])^2+(e[i+2]-a[3])^2)
        if d<cfg.radius and strength>0 then impulse((1-d/cfg.radius)^2*strength) end
    end
    if cfg.wall==1 and prev and prev[1]==a[1] and not swap then
        local xHit=math.abs(prev[4])>10 and math.abs(a[4])<1 and weave.map.solid(a[2]+math.sign(prev[4])*17,a[3])
        local yHit=math.abs(prev[5])>11 and math.abs(a[5])<1 and weave.map.solid(a[2],a[3]+math.sign(prev[5])*17)
        if xHit or yHit then impulse(4.5) end
    end
    prev=a
end)
weave.on("camera.update",function(_,_,_,spectate,dt)
    time+=dt
    phase=(phase+dt*101)%628.3185
    if time*1000>=cfg.length then force=0 return end
    if force<=0 or spectate then return end
    local amplitude=force*(1-time*1000/cfg.length)^2*cfg.power/100
    weave.camera.pan(math.sin(phase)*amplitude,math.cos(phase*1.33)*amplitude)
end)
