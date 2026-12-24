-- id=just.shock
-- name=Just 冲击波
-- version=1.0.0
-- default=0

-- 爆炸、锤击和撞墙时扩散冲击波，余烬受重力回落。
local o = weave.options
local cfg = {
    hammer = o.choice("hammer", "锤击", 1, "开|关"),
    explosion = o.choice("explosion", "爆炸", 1, "开|关"),
    wall = o.choice("wall", "自己撞墙", 1, "开|关"),
    power = o.slider("power", "冲击波大小 (%)", 100, 20, 200),
    embers = o.slider("embers", "余烬数量", 12, 0, 36),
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
local function ring(x, y, r, size, color, n)
    local ax, ay = x + r, y
    for i = 1, n do
        local t = i * 6.2831853 / n
        local bx, by = x + math.cos(t) * r, y + math.sin(t) * r
        stroke(ax, ay, bx, by, size, color)
        ax, ay = bx, by
    end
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

local shock,last,prev={},nil,nil
local function hit(x,y,r,color)
    if #shock>=14 then return end
    table.insert(shock,{x,y,0,r*cfg.power/100,color})
    for j=1,cfg.embers do
        local a=math.random()*math.pi*2
        local v=r*(0.55+math.random()*1.3)
        spawn(x,y,math.cos(a)*v,math.sin(a)*v-80,0.4+math.random()*0.43,3,color,400,0,0,3)
    end
end
weave.on("tick",function(t,swap)
    if t==last then return end
    last=t
    local e=weave.world.objects(4)
    for i=1,#e,4 do
        if e[i]==1 and cfg.hammer==1 then hit(e[i+1],e[i+2],62,colors[cfg.color])
        elseif e[i]==2 and cfg.explosion==1 then hit(e[i+1],e[i+2],164,0xFFB05800) end
    end
    local a=weave.world.actor(weave.game.local_id())
    if cfg.wall==1 and not swap and a[1] and prev and a[1]==prev[1] then
        for axis=1,2 do
            local v=prev[3+axis]
            if math.abs(v)>9 and math.abs(a[3+axis])<2 then
                local x=a[2]+(if axis==1 then math.sign(v)*17 else 0)
                local y=a[3]+(if axis==2 then math.sign(v)*17 else 0)
                if weave.map.solid(x,y) then hit(x,y,math.min(120,50+math.abs(v)*2),colors[cfg.color]) end
            end
        end
    end
    prev=a
end)
weave.on("session.reset",function() clearSparks() table.clear(shock) prev,last=nil,nil end)
weave.on("frame",function(dt)
    advance(dt)
    for i=#shock,1,-1 do
        shock[i][3]+=dt/0.48
        if shock[i][3]>=1 then table.remove(shock,i) end
    end
end)
weave.on("world.after_foreground",function()
    for _,s in ipairs(shock) do
        local r=s[4]*(1-(1-s[3])^3)
        local k=(1-s[3])^2*cfg.alpha
        ring(s[1],s[2],r,7,s[5]+math.floor(k*0.62),32)
        ring(s[1],s[2],r,2,s[5]+math.floor(k*2.5),32)
    end
    drawSparks()
    flush()
end)
