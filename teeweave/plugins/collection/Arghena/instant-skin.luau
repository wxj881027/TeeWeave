-- id=arghena.instant-skin
-- name=Arghena 换肤即时预览
-- version=1.1.0
-- default=0
-- category=外观
-- description=更换本地 0.6 皮肤后，在服务器返回新外观之前先套用已安装的皮肤，同时在角色处扬起烟雾。
-- usage=仅本地 0.6 皮肤生效，不代发换肤请求。如果服务器指定了不同的皮肤，预览会延续到配置一致或插件关闭。
-- parameters=应用角色、烟雾颗数、上升强度、不透明度 (%)
-- tags=tc_arghena_instant_skin_swap
-- permissions=render.style,assets.skin
-- required=render.style,assets.skin

local o = weave.options
local cfg = {
    target = o.choice("target", "应用角色", 1, "本体和分身|仅本体|仅分身"),
    amount = o.slider("amount", "烟雾颗数", 10, 0, 48),
    lift = o.slider("lift", "上升强度", 100, 10, 200),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end
if not weave.allowed("assets.skin") then print("等待授权 assets.skin") return end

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
local pending={}
weave.on("session.reset",function() table.clear(pending) end)
weave.on("render.players",function()
    local t=weave.world.clock()
    if not t[1] or t[7]==1 then return end
    for conn=0,1 do
        local id=t[4+conn]
        if id<0 or cfg.target~=1 and cfg.target~=conn+2 then pending[conn]=nil continue end
        if weave.render.preferred_skin(conn) then
            if pending[conn]==id then continue end
            local a=weave.world.actor(id)
            if not a[1] then continue end
            pending[conn]=id
            for _=1,cfg.amount do
                local angle=math.random()*6.283
                local x,y=math.cos(angle),math.sin(angle)
                local speed=20+math.random()*100
                spawn(a[2]+x*9,a[3]+y*9,x*speed,y*speed,0.35+math.random()*0.4,18+math.random()*12,
                    0xDBDDE300,-(40+120*math.random())*cfg.lift/100,angle,1,4)
            end
        else pending[conn]=nil end
    end
end)
