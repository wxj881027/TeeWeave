-- id=best.hook-effects
-- name=Best 钩索特效
-- version=1.0.0
-- default=0

-- 钩索和抓取点分别可调。八种风格随持续抓钩蓄力。钩到玩家时可显示套索和移动脉冲。
local o = weave.options
local cfg = {
    style = o.choice("style", "风格", 1, "旋风|黑洞|法阵|火焰|怪脸|彩带|雷电|触手"),
    rope = o.choice("rope", "钩索", 1, "开|关"),
    tip = o.choice("tip", "抓取点", 1, "开|关"),
    lasso = o.choice("lasso", "钩中玩家", 2, "关|套索|套索与四角"),
    charge = o.slider("charge", "蓄力时间 (毫秒)", 1200, 200, 4000),
    size = o.slider("size", "抓取点大小 (%)", 100, 20, 250),
    width = o.slider("width", "线宽 (%)", 100, 25, 300),
    speed = o.slider("speed", "动画速度 (%)", 100, 20, 300),
    wave = o.slider("wave", "扭动幅度 (%)", 100, 0, 200),
    bits = o.slider("bits", "碎屑数量", 11, 0, 32),
    detail = o.choice("detail", "细节", 1, "开|关"),
    burst = o.choice("burst", "抓取冲击环", 1, "开|关"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local function each(fn)
    local clock = weave.world.clock()
    if not clock[1] then return end
    if cfg.scope == 1 then
        local a = weave.world.actor(weave.game.local_id())
        if a[1] then fn(a[1],a,1,clock) end
        return
    end
    local a = weave.world.actors()
    for i = 1,#a,18 do
        local id = a[i]
        local own = id == clock[4] or id == clock[5]
        if cfg.scope == 2 and not own or cfg.scope == 4 and own then continue end
        fn(id,a,i,clock)
    end
end

local times = {}
weave.on("session.reset", function() table.clear(times) end)
local tau = math.pi*2
local function point(x,y,r,t,scale)
    return x+r*math.cos(t),y+r*math.sin(t)*(scale or 1)
end
local function rope(x,y,ex,ey,t,k,rgb)
    local dx,dy = ex-x,ey-y
    local length = math.sqrt(dx*dx+dy*dy)
    if length < 22 then return end
    local nx,ny = -dy/length,dx/length
    local n = math.clamp(math.floor(length/10),5,42)
    local ax,ay = x,y
    local w = cfg.width/100
    for i = 1,n do
        local f = i/n
        local a = math.sin(f*math.pi)
        local b = math.sin(f*14-t*7)
        if k == 7 then b = math.sin(i*123.15+math.floor(t*18)*0.8)*1.4 end
        local off = a*b*(if k >= 7 then 0.099 else 0.027)*cfg.wave
        local bx,by = x+dx*f+nx*off,y+dy*f+ny*off
        local color = if k == 6 then hue(f-t*0.5) elseif k == 4 then 0xFF702C00 else rgb
        local size = if k == 8 then 4+9*(1-f) elseif k == 6 then 6 else 2
        if k == 2 then stroke(ax,ay,bx,by,w*7,0x1B0928EB) end
        stroke(ax,ay,bx,by,w*(size+4),color+54)
        stroke(ax,ay,bx,by,w*size,color+202)
        if cfg.detail == 1 then
            if k == 8 then ring(bx+nx*w*size*0.4,by+ny*w*size*0.4,1.7*w,1.1,0xFFE9EECC,6)
            elseif k == 3 and i%3 == 0 then quad(bx,by,4,4,t+i,0xFFFFFFFF)
            elseif k == 7 and i%5 == 0 then stroke(bx,by,bx+nx*off,by+ny*off,1.4,0xADDBFFFF)
            elseif k == 4 then stroke(bx,by,bx+2,by-5-b*5,1.5,0xFFDF63AB)
            elseif k == 1 then quad(bx,by,2,4,math.atan2(ny,nx),0xE8FBFFA8) end
        end
        ax,ay = bx,by
    end
end
local function grip(x,y,t,k,s,rgb,age)
    local n = cfg.bits
    local r = 22*s
    if cfg.burst == 1 and age < 0.32 then ring(x,y,(0.75+age*4)*r,2,rgb+math.floor((1-age/0.32)*230),24) end
    if k == 1 or k == 2 then
        local narrow = if k == 2 then 0.38 else 0.84
        if k == 2 then ring(x,y,r*0.33,r*0.58,0x11091CFF,26) end
        for l = 1,4 do
            local angle = l*math.pi/2+t*3.5
            local a,b = point(x,y,r*0.43,angle,narrow)
            for j = 1,13 do
                local q,v = point(x,y,r*(0.43+j/16),angle+j*0.22,narrow)
                stroke(a,b,q,v,math.max(0.8,(14-j)*s*0.25),rgb+math.floor(241-j*11))
                a,b = q,v
            end
        end
        if cfg.detail == 1 then ring(x,y,r*0.46,1.4,if k == 2 then 0xFFE9D7FF else 0xDBFEFFCA,22) end
    elseif k == 3 then
        ring(x,y,r,1.4,rgb+211,30)
        ring(x,y,r*0.86,1,rgb+115,28)
        for j = 1,6 do
            local a = j*math.pi/3+t
            local ax,ay = point(x,y,r*0.8,a)
            local bx,by = point(x,y,r*0.8,a+tau/3)
            stroke(ax,ay,bx,by,1.3,rgb+188)
            if cfg.detail == 1 then
                local q,v = point(x,y,r*1.18,a-t*2)
                quad(q,v,r*0.17,r*0.17,a,0xFFFCFFCF)
            end
        end
    elseif k == 4 then
        for j = -4,4 do
            local px = x+j*r/6
            local h = r*(1.41-0.18*math.abs(j)+0.27*math.cos(j*6.92+t*15))
            stroke(px,y,px+s*math.sin(j*3+t*7)*4,y-h,6*s,0xFF441988)
            stroke(px,y,px,y-h*0.61,3*s,0xFFEC75E2)
        end
    elseif k == 5 then
        ring(x,y,r,2,rgb+245,22)
        for j = -1,1,2 do
            quad(x+j*r*0.4,y-r*0.17,r*0.28,r*0.17,j*0.23,0x171128FA)
            stroke(x,y+r*0.53,x+j*r*0.54,y+r*(0.26+0.10*j),2,0x231329FF)
        end
    elseif k == 6 then
        for j = 0,11 do
            local a = t+j*math.pi/6
            local ax,ay = point(x,y,r*0.45,a)
            local q,v = point(x,y,r*(0.89+0.2*math.sin(j+t*3)),a)
            stroke(ax,ay,q,v,2*s,hue(j/12+t*0.1)+210)
        end
    elseif k == 7 then
        for j = 1,5 do
            local ax,ay = x,y
            for l = 1,5 do
                local a = t+j*tau/5+math.sin(math.floor(t*21)+j+l*1.4)*0.31
                local bx,by = point(x,y,l*r/5,a)
                stroke(ax,ay,bx,by,4*s,rgb+87)
                stroke(ax,ay,bx,by,1.2,0xEDFFFFE3)
                ax,ay = bx,by
            end
        end
    else
        for j = 1,12 do
            local ax,ay = point(x,y,r*(1-j/14),t*2+j*0.73)
            ring(ax,ay,(2.5-j*0.08)*s,1.25,rgb+217,7)
        end
    end
    for j = 1,n do
        local f = (j*0.618+t*0.65)%1
        local ax,ay = point(x,y,r*(if k == 2 then 2-f*1.6 else 0.5+f),j*3.2+t*2)
        if k == 4 then ay = y-r*f*2 ax = x+math.sin(j*17+t)*r*0.69 end
        if k == 8 then ay = y+r*f*1.6 end
        quad(ax,ay,(2+f)*s,2*s,j+t,(if k == 4 then 0xFF9F3700 elseif k == 6 then hue(f) else rgb)+math.floor(196*(1-f)))
    end
end
local function render(id,a,i)
    if a[i+10] <= 0 then times[id] = nil return end
    local x,y,u,v = a[i+1],a[i+2],a[i+11],a[i+12]
    local k,t,rgb = cfg.style,time*cfg.speed/100,colors[cfg.color]
    if cfg.rope == 1 then rope(x,y,u,v,t,k,rgb) end
    if a[i+10] ~= 5 then times[id] = nil return end
    times[id] = times[id] or time
    local age = time-times[id]
    local s = (0.48+0.52*math.min(1,age*1000/cfg.charge))*cfg.size/100
    if a[i+13] >= 0 and cfg.lasso > 1 then
        ring(u,v,26+math.sin(t*5)*3,2,rgb+210,32)
        for j = 0,2 do
            local f = (t*1.3+j/3)%1
            ring(x+(u-x)*f,y+(v-y)*f,3+f*3,1.7,rgb+205,9)
        end
        if cfg.lasso == 3 then
            for l = -1,1,2 do for m = -1,1,2 do
                quad(u+l*28,v+m*22,2,14,0,rgb+221)
                quad(u+l*22,v+m*28,14,2,0,rgb+221)
            end end
        end
    elseif cfg.tip == 1 then grip(u,v,t,k,s,rgb,age) end
end
weave.on("world.after_players",function() each(render) flush() end)
