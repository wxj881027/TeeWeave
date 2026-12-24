-- id=arghena.spring
-- name=Arghena 弹簧角色
-- version=1.0.0
-- default=0
-- permissions=render.style

-- 用阻尼弹簧连续响应水平移动、坠落和落地，独立调整弹性和回正速度。
-- 操作 只作用于当前控制的角色。建议单独使用，避免与其他形变效果互相抵消。
local o = weave.options
local cfg = {
    strength = o.slider("strength", "形变幅度 (%)", 100, 0, 250),
    spring = o.slider("spring", "弹簧强度 (%)", 100, 10, 300),
    recover = o.slider("recover", "回正阻尼 (%)", 100, 10, 300),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end

local prev, speed, offset, dt, id
local function reset() prev,speed,offset,dt,id = nil,0,0,0,nil end
reset()
weave.on("session.reset", reset)
weave.on("frame", function(delta) dt = math.clamp(delta,0,0.08) end)
weave.on("render.players", function()
    local a = weave.world.actor(weave.game.local_id())
    if not a[1] then reset() return end
    if id ~= a[1] then reset() id = a[1] end
    local target = math.clamp((math.abs(a[4])-math.abs(a[5]))*0.004,-0.18,0.12)
    if prev and math.abs(prev - a[5]) > 4 then speed += math.clamp((prev-a[5])*0.36,-6,6) end
    prev = a[5]
    local n = math.max(1,math.ceil(dt*180))
    local h = dt/n
    for _ = 1,n do
        local acceleration = (target-offset)*cfg.spring*3.4-speed*cfg.recover*0.18
        speed += acceleration*h
        offset = math.clamp(offset+speed*h,-0.42,0.6)
    end
    local dist = math.clamp(offset*cfg.strength/100,-0.42,0.6)
    if math.abs(dist) > 0.001 then
        weave.render.set(id,"scale_x",1+dist)
        weave.render.set(id,"scale_y",1/(1+dist))
    end
end)
