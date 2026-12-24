-- id=fog.dust
-- name=Fog 动作尘土
-- version=1.0.0
-- default=0

-- 检测落地、起跳、急停和反向滑动，在脚下卷起一小团尘土。
local o = weave.options
local cfg = {
    dust = o.slider("dust", "扬尘数量", 12, 3, 32),
    jump = o.choice("jump", "起跳", 1, "开|关"),
    land = o.choice("land", "落地", 1, "开|关"),
    brake = o.choice("brake", "急停与换向", 1, "开|关"),
    size = o.slider("size", "颗粒大小", 8, 2, 20),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
    color = o.choice("color", "配色", 6, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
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
local function grounded(a)
    local x,y=a[2],a[3]+16
    return weave.map.solid(x-11,y) or weave.map.solid(x+11,y)
end

local prev
weave.on("tick",function(t,swapped)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then prev=nil return end
    local ground=grounded(a)
    if prev and prev.id==a[1] and not swapped and t>prev.t and t-prev.t<=6 and (a[2]-prev.x)^2+(a[3]-prev.y)^2<128^2 then
        local land=cfg.land==1 and ground and not prev.floor and prev.vy>3
        local jump=cfg.jump==1 and prev.floor and not ground and a[5]<-3
        local brake=cfg.brake==1 and ground and math.abs(prev.vx)>5 and
            (a[4]*prev.vx<=0 or math.abs(a[4])<math.abs(prev.vx)*0.46 or a[7]*prev.vx<0 and prev.dir~=a[7])
        if land or jump or brake then
            local pressure=if land then math.min(2,prev.vy/8) else 0.9
            for i=1,cfg.dust do
                local sign=if brake then math.sign(prev.vx) elseif i%2==0 then 1 else -1
                spawn(a[2]+sign*7,a[3]+11,sign*(14+math.random()*60)*pressure,-12-math.random()*46*pressure,
                    0.23+math.random()*0.28,cfg.size*math.max(0.6,pressure),colors[cfg.color],63,math.random()*3,2,4)
            end
        end
    end
    prev={id=a[1],floor=ground,vx=a[4],vy=a[5],t=t,x=a[2],y=a[3],dir=a[7]}
end)
weave.on("session.reset",function() prev=nil clearSparks() end)
weave.on("frame",advance)
weave.on("world.before_players",function() drawSparks() flush() end)
