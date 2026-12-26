-- id=best.hook
-- name=Best 钩索与聚能
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=为钩索和抓取点设置风格，按持续抓钩时间蓄力。钩中玩家时可显示套索、脉冲和向自身聚拢的光点。
-- usage=钩索特效可按角色范围生效。聚能只跟随受控角色，收钩后可扩散消散。两种效果可单独启用。
-- parameters=开启钩索特效、风格、钩索、抓取点、钩中玩家、蓄力时间 (毫秒)、抓取点大小 (%)、线宽 (%)、动画速度 (%)、扭动幅度 (%)、碎屑数量、细节、抓取冲击环、配色、角色范围、开启钩中聚能、能量微粒、光环、释放爆发、速度 (%)
-- tags=bc_hook_rope bc_gathered_energy 钩索特效 钩中聚能 best.hook-effects best.gathered-energy
-- groups=chain_on|钩索特效,charge_on|钩中聚能
-- conflicts=best.hook-effects,best.gathered-energy
-- imports=best.hook-effects|style|chain_style,best.hook-effects|rope|chain_rope,best.hook-effects|tip|chain_tip,best.hook-effects|lasso|chain_lasso,best.hook-effects|charge|chain_charge,best.hook-effects|size|chain_size,best.hook-effects|width|chain_width,best.hook-effects|speed|chain_speed,best.hook-effects|wave|chain_wave,best.hook-effects|bits|chain_bits,best.hook-effects|detail|chain_detail,best.hook-effects|burst|chain_burst,best.hook-effects|color|chain_color,best.hook-effects|scope|chain_scope,best.gathered-energy|count|charge_count,best.gathered-energy|aura|charge_aura,best.gathered-energy|burst|charge_burst,best.gathered-energy|rate|charge_rate,best.gathered-energy|color|charge_color

local o = weave.options
local cfg = {
    chain_on = o.choice("chain_on", "开启钩索特效", 1, "开|关"),
    chain_style = o.choice("chain_style", "风格", 1, "旋风|黑洞|法阵|火焰|怪脸|彩带|雷电|触手"),
    chain_rope = o.choice("chain_rope", "钩索", 1, "开|关"),
    chain_tip = o.choice("chain_tip", "抓取点", 1, "开|关"),
    chain_lasso = o.choice("chain_lasso", "钩中玩家", 2, "关|套索|套索与四角"),
    chain_charge = o.slider("chain_charge", "蓄力时间 (毫秒)", 1200, 200, 4000),
    chain_size = o.slider("chain_size", "抓取点大小 (%)", 100, 20, 250),
    chain_width = o.slider("chain_width", "线宽 (%)", 100, 25, 300),
    chain_speed = o.slider("chain_speed", "动画速度 (%)", 100, 20, 300),
    chain_wave = o.slider("chain_wave", "扭动幅度 (%)", 100, 0, 200),
    chain_bits = o.slider("chain_bits", "碎屑数量", 11, 0, 32),
    chain_detail = o.choice("chain_detail", "细节", 1, "开|关"),
    chain_burst = o.choice("chain_burst", "抓取冲击环", 1, "开|关"),
    chain_color = o.choice("chain_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    chain_scope = o.choice("chain_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    charge_on = o.choice("charge_on", "开启钩中聚能", 1, "开|关"),
    charge_count = o.slider("charge_count", "能量微粒", 28, 6, 100),
    charge_aura = o.choice("charge_aura", "光环", 1, "开|关"),
    charge_burst = o.choice("charge_burst", "释放爆发", 1, "开|关"),
    charge_rate = o.slider("charge_rate", "速度 (%)", 100, 15, 300),
    charge_color = o.choice("charge_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}

local chain, charge = {}, {}
local groups = {chain = chain, charge = charge}
local function configure(key, value)
    local group, field = string.match(key, "^([a-z]+)_(.+)$")
    if groups[group] then groups[group][field] = value end
end
for key, value in pairs(cfg) do configure(key, value) end
weave.on("options.changed", configure)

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
local function visible(settings, id, clock)
    if settings.on ~= 1 then return false end
    if settings.scope == 1 then return id == weave.game.local_id() end
    local own = id == clock[4] or id == clock[5]
    return settings.scope == 3 or (settings.scope == 2 and own) or (settings.scope == 4 and not own)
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
    local w = chain.width/100
    for i = 1,n do
        local f = i/n
        local a = math.sin(f*math.pi)
        local b = math.sin(f*14-t*7)
        if k == 7 then b = math.sin(i*123.15+math.floor(t*18)*0.8)*1.4 end
        local off = a*b*(if k >= 7 then 0.099 else 0.027)*chain.wave
        local bx,by = x+dx*f+nx*off,y+dy*f+ny*off
        local color = if k == 6 then hue(f-t*0.5) elseif k == 4 then 0xFF702C00 else rgb
        local size = if k == 8 then 4+9*(1-f) elseif k == 6 then 6 else 2
        if k == 2 then stroke(ax,ay,bx,by,w*7,0x1B0928EB) end
        stroke(ax,ay,bx,by,w*(size+4),color+54)
        stroke(ax,ay,bx,by,w*size,color+202)
        if chain.detail == 1 then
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
    local n = chain.bits
    local r = 22*s
    if chain.burst == 1 and age < 0.32 then ring(x,y,(0.75+age*4)*r,2,rgb+math.floor((1-age/0.32)*230),24) end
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
        if chain.detail == 1 then ring(x,y,r*0.46,1.4,if k == 2 then 0xFFE9D7FF else 0xDBFEFFCA,22) end
    elseif k == 3 then
        ring(x,y,r,1.4,rgb+211,30)
        ring(x,y,r*0.86,1,rgb+115,28)
        for j = 1,6 do
            local a = j*math.pi/3+t
            local ax,ay = point(x,y,r*0.8,a)
            local bx,by = point(x,y,r*0.8,a+tau/3)
            stroke(ax,ay,bx,by,1.3,rgb+188)
            if chain.detail == 1 then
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
    local k,t,rgb = chain.style,time*chain.speed/100,colors[chain.color]
    if chain.rope == 1 then rope(x,y,u,v,t,k,rgb) end
    if a[i+10] ~= 5 then times[id] = nil return end
    times[id] = times[id] or time
    local age = time-times[id]
    local s = (0.48+0.52*math.min(1,age*1000/chain.charge))*chain.size/100
    if a[i+13] >= 0 and chain.lasso > 1 then
        ring(u,v,26+math.sin(t*5)*3,2,rgb+210,32)
        for j = 0,2 do
            local f = (t*1.3+j/3)%1
            ring(x+(u-x)*f,y+(v-y)*f,3+f*3,1.7,rgb+205,9)
        end
        if chain.lasso == 3 then
            for l = -1,1,2 do for m = -1,1,2 do
                quad(u+l*28,v+m*22,2,14,0,rgb+221)
                quad(u+l*22,v+m*28,14,2,0,rgb+221)
            end end
        end
    elseif chain.tip == 1 then grip(u,v,t,k,s,rgb,age) end
end
local held, last, x, y
weave.on("session.reset", function() held, last = nil, nil end)
weave.on("options.changed", function(key)
    if key == "chain_on" then table.clear(times) end
    if key == "charge_on" then held, last = nil, nil end
end)
local function gather(a, i)
    local active = a[i+10] == 5 and a[i+13] >= 0
    local rgb = colors[charge.color]
    if active then
        held = held or time
        last,x,y = time,a[i+1],a[i+2]
    else
        held = nil
        if charge.burst == 2 or not last or time-last > 0.55 then return end
    end
    local t = time*charge.rate*0.01
    local fade = if active then math.min(1,(time-held)*4) else 1-(time-last)/0.55
    for j = 1,charge.count do
        local f = (j*0.618-t*0.91)%1
        local angle = j*2.4+t*1.9+f*1.2
        local r = 19+f*79*(if active then 1 else 1-fade)+110*(if active then 0 else 1-fade)
        local px,py = x+r*math.cos(angle),y+r*math.sin(angle)
        quad(px,py,6+4*f,5,angle,rgb+math.floor(45*fade))
        quad(px,py,4.5,1.8,angle,rgb+math.floor(233*fade))
    end
    if charge.aura == 1 then
        ring(x,y,24+math.sin(t*7)*3,2,rgb+math.floor(175*fade),24)
        for j = 1,28 do
            local a,b = j*math.pi/14,(j+1)*math.pi/14
            stroke(x+34*math.cos(a),y+17+6*math.sin(a),x+34*math.cos(b),y+17+6*math.sin(b),1.6,rgb+math.floor(160*fade))
        end
    end
end
weave.on("world.after_players", function()
    if chain.on ~= 1 and charge.on ~= 1 then return end
    local clock = weave.world.clock()
    if not clock[1] then return end
    local me = weave.game.local_id()
    local actors = if chain.on == 1 and chain.scope ~= 1 then weave.world.actors() else weave.world.actor(me)
    local present = false
    for i = 1, #actors, 18 do
        if visible(chain, actors[i], clock) then render(actors[i], actors, i) end
        if charge.on == 1 and actors[i] == me then
            present = true
            gather(actors, i)
        end
    end
    if not present then held, last = nil, nil end
    flush()
end)
