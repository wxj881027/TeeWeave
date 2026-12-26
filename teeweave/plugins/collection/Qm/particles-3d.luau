-- id=qm.particles-3d
-- name=Qm 立体背景粒子
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=在地图背景前投影旋转线框。八种造型可单独使用或混合，支持景深、排斥、互撞、微光、拖尾和闪烁。
-- usage=先选造型和数量，再按需开启混合、碰撞、拖尾和闪烁。若帧率下降，优先减少数量或关闭互撞。
-- parameters=造型、混合造型、粒子数量、漂移速度、旋转速度 (%)、最小半径、最大半径、景深、视野外留白、出现过渡 (毫秒)、消失过渡 (毫秒)、粒子互撞、角色排斥半径、排斥强度、微光宽度 (0 关闭)、残影长度、呼吸幅度 (%)、呼吸频率 (%)、闪烁幅度 (%)、不透明度 (%)、配色、多色
-- tags=qm_3d_particles
-- groups=shape|造型和运动,small|尺寸与景深,collide|碰撞和排斥,glow|光效与颜色

local o = weave.options
local cfg = {
    shape = o.choice("shape", "造型", 1, "立方体|爱心|球体|金字塔|钻石|圆环|五角星|弯月"),
    mix = o.choice("mix", "混合造型", 1, "关|方块与心|全部"),
    count = o.slider("count", "粒子数量", 45, 1, 200),
    speed = o.slider("speed", "漂移速度", 18, 1, 500),
    spin = o.slider("spin", "旋转速度 (%)", 100, 0, 300),
    small = o.slider("small", "最小半径", 4, 2, 64),
    large = o.slider("large", "最大半径", 10, 2, 64),
    depth = o.slider("depth", "景深", 300, 10, 1000),
    margin = o.slider("margin", "视野外留白", 120, 0, 1000),
    fadein = o.slider("fadein", "出现过渡 (毫秒)", 400, 1, 5000),
    fadeout = o.slider("fadeout", "消失过渡 (毫秒)", 400, 1, 5000),
    collide = o.choice("collide", "粒子互撞", 2, "开|关"),
    push = o.slider("push", "角色排斥半径", 120, 0, 1000),
    power = o.slider("power", "排斥强度", 120, 0, 2000),
    glow = o.slider("glow", "微光宽度 (0 关闭)", 0, 0, 20),
    trail = o.slider("trail", "残影长度", 0, 0, 6),
    pulse = o.slider("pulse", "呼吸幅度 (%)", 0, 0, 50),
    rate = o.slider("rate", "呼吸频率 (%)", 100, 10, 300),
    spark = o.slider("spark", "闪烁幅度 (%)", 0, 0, 100),
    alpha = o.slider("alpha", "不透明度 (%)", 68, 1, 100),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    rainbow = o.choice("rainbow", "多色", 1, "开|关"),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end

local tau = math.pi*2
-- 预先生成各个线框的顶点和边，只在绘制时旋转及投影。
local meshes = {}
for k = 1,8 do
    local vertices,edges = {},{}
    meshes[k] = {vertices,edges}
    local function v(x,y,z) table.insert(vertices,{x,y,z}) end
    local function edge(a,b)
        edges[#edges+1] = a
        edges[#edges+1] = b
    end
    local function loop(n,fn)
        local first = #vertices
        for i = 0,n-1 do
            fn(tau*i/n,i)
            edge(first+i+1,first+(i+1)%n+1)
        end
    end
    if k == 1 then
        for z = -1,1,2 do loop(4,function(t) v(math.cos(t+0.785), math.sin(t+0.785),z*0.707) end) end
        for i = 1,4 do edge(i,i+4) end
    elseif k == 2 then
        loop(18,function(t) v(math.sin(t)^3,(-13*math.cos(t)+5*math.cos(2*t)+2*math.cos(3*t)+math.cos(4*t))/16-0.15,0.21*math.sin(2*t)) end)
    elseif k == 3 then
        loop(10,function(t) v(math.cos(t),math.sin(t),0) end)
        loop(10,function(t) v(math.cos(t),0,math.sin(t)) end)
        loop(10,function(t) v(0,math.sin(t),math.cos(t)) end)
    elseif k == 4 or k == 5 then
        loop(4,function(t) v(math.cos(t),if k == 4 then 0.6 else 0,math.sin(t)) end)
        v(0,-1.2,0)
        if k == 5 then v(0,1.2,0) end
        for i = 1,4 do edge(i,5) if k == 5 then edge(i,6) end end
    elseif k == 6 then
        loop(14,function(t) v(math.cos(t),math.sin(t),0) end)
        loop(14,function(t) v(math.cos(t)*0.59,math.sin(t)*0.59,0.18) end)
        for i = 1,14,2 do edge(i,i+14) end
    elseif k == 7 then
        loop(10,function(t,i)
            local r = if i%2 == 0 then 1 else 0.45
            v(r*math.sin(t),-r*math.cos(t),0)
        end)
        v(0,0,0.5)
        for i = 1,10,2 do edge(i,11) end
    else
        loop(18,function(_,i)
            if i <= 10 then
                local t = -2.24+4.48*i/10
                v(-math.cos(t),math.sin(t),0)
            else
                local t = (i-10)/8
                v(0.62-0.82*math.sin(t*math.pi),0.785-1.57*t,0.18)
            end
        end)
    end
end
local ps,grid,px,py,pz = {},{},{},{},{}
local t,step,cx,cy = 0,0
weave.on("session.reset",function() table.clear(ps) t,step,cx = 0,0,nil end)
weave.on("frame",function(dt)
    dt = math.clamp(dt,0,0.1)
    t,step = t+dt,step+dt
end)
local function simulate(view,dt)
    local mx,my = (view[1]+view[3])/2,(view[2]+view[4])/2
    local w,h = view[3]-view[1]+cfg.margin*2,view[4]-view[2]+cfg.margin*2
    local a = weave.world.actor(weave.game.local_id())
    table.clear(grid)
    local cell = math.max(cfg.small,cfg.large)*2.6
    for i = 1,cfg.count do
        local p = ps[i]
        if not p then
            local angle = math.random()*tau
            p = {x=mx+(math.random()-0.5)*w,y=my+(math.random()-0.5)*h,depth=math.random(),r=math.random(),
                phase=angle,u=math.cos(angle),v=math.sin(angle),vx=0,vy=0,born=t-0.12}
            ps[i] = p
        end
        local z = 500/(500+cfg.depth*p.depth)
        p.z,p.size = z,(cfg.small+(cfg.large-cfg.small)*p.r)*z
        p.x += (mx-(cx or mx))*(1-z)
        p.y += (my-(cy or my))*(1-z)
        local k = 1-math.exp(-dt*1.4)
        p.vx += (p.u*cfg.speed*z-p.vx)*k
        p.vy += (p.v*cfg.speed*z-p.vy)*k
        if a[1] and cfg.push > 0 then
            local dx,dy = p.x-a[2],p.y-a[3]
            local r = math.max(1,math.sqrt(dx*dx+dy*dy))
            if r < cfg.push then
                local f = cfg.power*(1-r/cfg.push)*dt/r
                p.vx += dx*f
                p.vy += dy*f
            end
        end
        if cfg.collide == 1 then
            local key = math.floor(p.y/cell)*2000000+math.floor(p.x/cell)
            for j = -1,1 do
                for l = -1,1 do
                    local q = grid[key+j*2000000+l]
                    while q do
                        local dx,dy = p.x-q.x,p.y-q.y
                        local r2 = dx*dx+dy*dy
                        if r2 > 0.001 and r2 < (p.size+q.size)^2 and math.abs(q.z-z) < 0.22 then
                            local r = math.sqrt(r2)
                            local f = math.max(0,((q.vx-p.vx)*dx+(q.vy-p.vy)*dy)/r2)
                            local s = (p.size+q.size-r)*0.5/r
                            p.x += dx*s p.y += dy*s q.x -= dx*s q.y -= dy*s
                            p.vx += dx*f p.vy += dy*f q.vx -= dx*f q.vy -= dy*f
                        end
                        q = q.next
                    end
                end
            end
            p.next = grid[key]
            grid[key] = p
        end
        p.x += p.vx*dt p.y += p.vy*dt
        if math.abs(p.x-mx) > w/2 or math.abs(p.y-my) > h/2 then
            p.x = mx+(p.x-mx+w/2)%w-w/2
            p.y = my+(p.y-my+h/2)%h-h/2
            p.born = t
        end
        p.fade = math.min(1, (t-p.born)*1000/cfg.fadein, math.max(0,math.min(w/2-math.abs(p.x-mx),h/2-math.abs(p.y-my)))*1000/
            (cfg.fadeout*math.max(12,math.abs(p.vx),math.abs(p.vy))))
    end
    cx,cy = mx,my
end
weave.on("world.after_background",function()
    local view = weave.world.bounds()
    if not view[1] then return end
    if step >= 1/60 or not cx or not ps[cfg.count] then simulate(view,math.min(step,0.1)) step = 0 end
    for i = 1,cfg.count do
        local p = ps[i]
        local x,y = p.x+p.vx*step,p.y+p.vy*step
        if x < view[1]-90 or x > view[3]+90 or y < view[2]-90 or y > view[4]+90 then continue end
        local k = if cfg.mix == 1 then cfg.shape elseif cfg.mix == 2 then 1+(i-1)%2 else 1+(i-1)%8
        local a = p.phase+t*cfg.spin/100
        local r = p.size*(1+cfg.pulse*0.01*math.sin(p.phase+t*cfg.rate*0.022))
        local alpha = math.floor(2.55*cfg.alpha*p.z*p.fade*(1-cfg.spark*0.005*(1+math.sin(t*5+p.phase))))
        local rgb = if cfg.rainbow == 1 then hue(p.phase/tau+t*0.014) else colors[cfg.color]
        local ca,sa = math.cos(a),math.sin(a)
        local b = if k == 2 or k >= 7 then 0.55*math.sin(a) else a*0.67
        local cb,sb = math.cos(b),math.sin(b)
        local u = if k == 2 or k >= 7 then 0.3*math.cos(a*0.62) else a
        local cu,su = math.cos(u),math.sin(u)
        local vs,es = meshes[k][1],meshes[k][2]
        for j,v in ipairs(vs) do
            local xx,zz = v[1]*cb-v[3]*sb,v[1]*sb+v[3]*cb
            local yy = v[2]*cu-zz*su
            local z = v[2]*su+zz*cu
            local f = 5*r/(5+z)
            px[j],py[j],pz[j] = x+(xx*ca-yy*sa)*f,y+(xx*sa+yy*ca)*f,z
        end
        for j = 1,cfg.trail do
            local size = r*0.7*(1-j/(cfg.trail+1))
            quad(x-p.vx*j*0.055,y-p.vy*j*0.055,size,size,a,rgb+math.floor(alpha*0.5/(1+j)))
        end
        local line = math.clamp(r*0.16,0.8,3)
        for j = 1,#es,2 do
            local l,m = es[j],es[j+1]
            local value = math.floor(alpha*math.clamp(0.79-(pz[l]+pz[m])*0.11,0.36,1))
            if cfg.glow > 0 then stroke(px[l],py[l],px[m],py[m],line+cfg.glow,rgb+math.floor(value*0.17)) end
            stroke(px[l],py[l],px[m],py[m],line,rgb+value)
        end
    end
    flush()
end)
