-- id=fog.ash
-- name=Fog 死亡灰烬
-- version=1.0.0
-- default=0

-- 死亡点的碎屑先向外迸散，随后向上飘散并熄灭。
local o = weave.options
local cfg = {
    scope = o.choice("scope", "事件范围", 2, "自己|所有人"),
    count = o.slider("count", "每次碎屑数", 32, 4, 84),
    wind = o.slider("wind", "横向风力", 18, -80, 80),
    ember = o.choice("ember", "火星", 1, "开|关"),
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
    local e,me=weave.world.objects(4),weave.game.local_id()
    for i=1,#e,4 do
        if e[i]~=4 or cfg.scope==1 and e[i+3]~=me then continue end
        for j=1,cfg.count do
            if #sparks>=384 then return end
            local a=math.random()*6.283
            local c=if j%4==0 and cfg.ember==1 then 0xFF944600 elseif j%3==0 then colors[cfg.color] else 0x443F4800
            local v=math.random()*76
            spawn(e[i+1]+math.cos(a)*11,e[i+2]+math.sin(a)*11,math.cos(a)*v+cfg.wind,math.sin(a)*v-20,
                0.7+math.random()*0.78,3+math.random()*5,c,-100,a,math.sin(a)*7)
        end
    end
end)
