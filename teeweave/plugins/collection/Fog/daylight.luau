-- id=fog.daylight
-- name=Fog 昼夜调色
-- version=1.0.0
-- default=0
-- permissions=clock.local

-- 按清晨、正午、黄昏和深夜的色温给世界调色。支持自定义循环、固定时刻或按本机小时。
-- 操作 默认采用游戏内计时。选择本机时间并授权后只读取小时，未授权时使用固定时刻。
local o = weave.options
local cfg = {
    drive = o.choice("drive", "时间来源", 1, "模拟循环|固定时间|本机时间"),
    hour = o.slider("hour", "初始或固定时刻", 17, 0, 23),
    period = o.slider("period", "模拟一天 (秒)", 480, 30, 4200),
    amount = o.slider("amount", "调色强度 (%)", 86, 0, 160),
    glow = o.choice("glow", "晨昏暖色", 1, "开|关"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local d = weave.draw
local batch = {}
local function flush()
    if #batch > 0 then d.sprites(batch) table.clear(batch) end
end
local function quad(x, y, w, h, angle, rgba)
    local n = #batch
    if n == 6144 then flush() n = 0 end
    batch[n + 1], batch[n + 2], batch[n + 3] = x, y, w
    batch[n + 4], batch[n + 5], batch[n + 6] = h, angle, rgba
end

local time,hour,check=0,nil,0
weave.on("frame",function(dt)
    time+=math.max(0,dt)
    if cfg.drive==3 and weave.allowed("clock.local") and time>=check then
        hour=weave.game.local_hour()
        check=time+12
    end
end)
weave.on("world.after_foreground",function()
    local r=weave.world.bounds()
    if not r[1] or cfg.amount==0 then return end
    local h=if cfg.drive==1 then (cfg.hour+time*24/cfg.period)%24 elseif cfg.drive==3 and hour then hour else cfg.hour
    local level=math.cos((h-12)*math.pi/12)
    local cool=math.clamp(0.43-level*0.72,0,1)
    local warm=math.max(0,1-math.abs(level-0.09)*2.5)
    local function tint(c,amount)
        local alpha=math.floor(amount*cfg.amount/100)
        if alpha>0 then quad((r[1]+r[3])/2,(r[2]+r[4])/2,r[3]-r[1],r[4]-r[2],0,c+alpha) end
    end
    tint(0x0A184300,cool*109)
    if cfg.glow==1 then tint(if h<12 then 0xFFC77600 else 0xFD743600,warm*52) end
    flush()
end)
