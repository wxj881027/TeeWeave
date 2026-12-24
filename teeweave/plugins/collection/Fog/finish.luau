-- id=fog.finish
-- name=Fog 终点彩纸
-- version=1.0.0
-- default=0

-- 终点或生日事件触发纸片喷泉，纸片旋转、下落后淡出。
local o = weave.options
local cfg = {
    count = o.slider("count", "纸片数量", 52, 6, 100),
    speed = o.slider("speed", "抛射速度", 220, 80, 400),
    party = o.choice("party", "包含生日", 1, "开|关"),
    style = o.choice("style", "颜色", 1, "灰白|彩色|单色"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
-- 到期时与末尾互换，不在逐帧循环中移动整条队列。
local sparks={}
local function spawn(x,y,vx,vy,life,size,color,gravity,angle,spin,style)
    if #sparks>=384 then return end
    sparks[#sparks+1]={x=x,y=y,vx=vx,vy=vy,life=life,t=0,size=size,color=color,g=gravity,
        rot=angle or 0,spin=spin or 0,style=style or 1}
end
local function clearSparks() table.clear(sparks) end
local function advance(dt)
    dt=math.max(0,dt)
    for i=#sparks,1,-1 do
        local p=sparks[i]
        p.t+=dt
        if p.t>=p.life then
            sparks[i]=sparks[#sparks]
            sparks[#sparks]=nil
        else
            p.x+=p.vx*dt
            p.y+=p.vy*dt+0.5*p.g*dt*dt
            p.vy+=p.g*dt
            p.rot+=p.spin*dt
        end
    end
end
local function drawSparks()
    for _,p in ipairs(sparks) do
        local u=p.t/p.life
        local pulse=math.min(1,3*(1-u))
        local radius=p.size*(1-u*0.63)
        local alpha=math.floor(cfg.alpha*pulse*2.55)
        if p.style==2 then
            quad(p.x,p.y,radius*3.2,radius*0.52,p.rot,p.color+alpha)
        elseif p.style==3 then
            local angle=math.atan2(p.vy,p.vx)
            quad(p.x,p.y,radius*5,radius*1.8,angle,p.color+math.floor(alpha*0.16))
            quad(p.x,p.y,radius*3.4,radius*0.62,angle,p.color+alpha)
        elseif p.style==4 then
            local size=p.size*(0.4+1.7*u)
            quad(p.x,p.y,size,size,p.rot,p.color+math.floor(alpha*0.24*(1-u)))
        else
            quad(p.x,p.y,radius,radius,p.rot,p.color+alpha)
        end
    end
end
weave.on("frame",advance)
weave.on("session.reset",clearSparks)
weave.on("world.after_players",function() drawSparks() flush() end)

local last
weave.on("tick",function(t)
    if t==last then return end
    last=t
    local e=weave.world.objects(4)
    for i=1,#e,4 do
        if e[i]~=5 and not (e[i]==7 and cfg.party==1) then continue end
        for j=1,cfg.count do
            if #sparks>=384 then return end
            local a=math.random()*1.8-0.9
            local v=cfg.speed*(0.6+math.random()*0.7)
            local c=if cfg.style==1 then (if j%2==0 then 0x7B859500 else 0xFAFDFF00) elseif cfg.style==2 then hue(math.random()) else colors[cfg.color]
            spawn(e[i+1],e[i+2],math.sin(a)*v,-math.cos(a)*v,
                1.2+math.random()*0.9,4.6,c,290,a,math.random()*15-7,2)
        end
    end
end)
