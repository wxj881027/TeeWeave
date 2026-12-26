-- id=exora.arrivals
-- name=Exora 传送、检查点和重生特效
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=传送入口、出口、检查点和重生位置出现多层光环。死亡时可选灵魂、爱心、像素或闪电。
-- usage=四个场景分别开关。传送按连续位置和传送格估算，只在入口与出口匹配时绘制。检查点可选计时格或服务器传送检查点，快照之间跨过整格可能漏判。
-- parameters=开启传送光环、生效角色、位置、最短跃迁距离、持续 (ms)、半径、光环层数、闪光束、配色、色彩变化、不透明度 (%)、开启检查点闪光、触发条件、开启重生光环、角色范围、开启死亡动画、外观、持续时间 (ms)、扩散距离、数量
-- tags=xc_teleport_fx xc_checkpoint_fx xc_spawn_fx xc_death_fx 传送门跃迁 计时点闪光 重生聚光 离场特效 exora.teleport exora.checkpoint exora.spawn exora.departure
-- groups=portal_on|传送光环,check_on|检查点闪光,spawn_on|重生光环,death_on|死亡动画
-- conflicts=exora.teleport,exora.checkpoint,exora.spawn,exora.departure
-- imports=exora.teleport|duo|portal_duo,exora.teleport|ends|portal_ends,exora.teleport|min|portal_min,exora.teleport|life|portal_life,exora.teleport|radius|portal_radius,exora.teleport|layers|portal_layers,exora.teleport|rays|portal_rays,exora.teleport|color|portal_color,exora.teleport|rainbow|portal_rainbow,exora.teleport|alpha|portal_alpha,exora.checkpoint|duo|check_duo,exora.checkpoint|kind|check_kind,exora.checkpoint|life|check_life,exora.checkpoint|radius|check_radius,exora.checkpoint|layers|check_layers,exora.checkpoint|rays|check_rays,exora.checkpoint|color|check_color,exora.checkpoint|rainbow|check_rainbow,exora.checkpoint|alpha|check_alpha,exora.spawn|scope|spawn_scope,exora.spawn|life|spawn_life,exora.spawn|radius|spawn_radius,exora.spawn|layers|spawn_layers,exora.spawn|rays|spawn_rays,exora.spawn|color|spawn_color,exora.spawn|rainbow|spawn_rainbow,exora.spawn|alpha|spawn_alpha,exora.departure|scope|death_scope,exora.departure|style|death_style,exora.departure|life|death_life,exora.departure|range|death_range,exora.departure|count|death_count,exora.departure|color|death_color,exora.departure|alpha|death_alpha

local o = weave.options
local cfg = {
    portal_on = o.choice("portal_on", "开启传送光环", 1, "开|关"),
    portal_duo = o.choice("portal_duo", "生效角色", 1, "当前控制|本体和分身"),
    portal_ends = o.choice("portal_ends", "位置", 1, "两端|仅入口|仅出口"),
    portal_min = o.slider("portal_min", "最短跃迁距离", 84, 40, 480),
    portal_life = o.slider("portal_life", "持续 (ms)", 540, 100, 2400),
    portal_radius = o.slider("portal_radius", "半径", 47, 12, 128),
    portal_layers = o.slider("portal_layers", "光环层数", 2, 1, 4),
    portal_rays = o.slider("portal_rays", "闪光束", 10, 0, 24),
    portal_color = o.choice("portal_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    portal_rainbow = o.choice("portal_rainbow", "色彩变化", 1, "固定|随时间"),
    portal_alpha = o.slider("portal_alpha", "不透明度 (%)", 80, 4, 100),
    check_on = o.choice("check_on", "开启检查点闪光", 1, "开|关"),
    check_duo = o.choice("check_duo", "生效角色", 1, "当前控制|本体和分身"),
    check_kind = o.choice("check_kind", "触发条件", 1, "计时格|传送检查点|两者"),
    check_life = o.slider("check_life", "持续 (ms)", 540, 100, 2400),
    check_radius = o.slider("check_radius", "半径", 47, 12, 128),
    check_layers = o.slider("check_layers", "光环层数", 2, 1, 4),
    check_rays = o.slider("check_rays", "闪光束", 10, 0, 24),
    check_color = o.choice("check_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    check_rainbow = o.choice("check_rainbow", "色彩变化", 1, "固定|随时间"),
    check_alpha = o.slider("check_alpha", "不透明度 (%)", 80, 4, 100),
    spawn_on = o.choice("spawn_on", "开启重生光环", 1, "开|关"),
    spawn_scope = o.choice("spawn_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    spawn_life = o.slider("spawn_life", "持续 (ms)", 540, 100, 2400),
    spawn_radius = o.slider("spawn_radius", "半径", 47, 12, 128),
    spawn_layers = o.slider("spawn_layers", "光环层数", 2, 1, 4),
    spawn_rays = o.slider("spawn_rays", "闪光束", 10, 0, 24),
    spawn_color = o.choice("spawn_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    spawn_rainbow = o.choice("spawn_rainbow", "色彩变化", 1, "固定|随时间"),
    spawn_alpha = o.slider("spawn_alpha", "不透明度 (%)", 80, 4, 100),
    death_on = o.choice("death_on", "开启死亡动画", 1, "开|关"),
    death_scope = o.choice("death_scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    death_style = o.choice("death_style", "外观", 1, "灵魂|爱心|像素|闪电"),
    death_life = o.slider("death_life", "持续时间 (ms)", 1000, 230, 2800),
    death_range = o.slider("death_range", "扩散距离", 68, 12, 140),
    death_count = o.slider("death_count", "数量", 14, 3, 36),
    death_color = o.choice("death_color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    death_alpha = o.slider("death_alpha", "不透明度 (%)", 80, 4, 100),
}

local portal, check, spawn, death = {}, {}, {}, {}
local groups = {portal = portal, check = check, spawn = spawn, death = death}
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
local vertices={}
local function paint()
    if #vertices>0 then weave.draw.mesh(vertices) table.clear(vertices) end
end
local function surface(x1,y1,c1,x2,y2,c2,x3,y3,c3,x4,y4,c4)
    local n=#vertices
    if n==6144 then paint() n=0 end
    vertices[n+1],vertices[n+2],vertices[n+3]=x1,y1,c1
    vertices[n+4],vertices[n+5],vertices[n+6]=x2,y2,c2
    vertices[n+7],vertices[n+8],vertices[n+9]=x3,y3,c3
    vertices[n+10],vertices[n+11],vertices[n+12]=x4,y4,c4
end
local function glow(x,y,rx,ry,c,alpha,n)
    local ax,ay=x+rx,y
    local middle=c+math.clamp(math.floor(alpha),0,255)
    for j=1,n do
        local t=j*6.283185307/n
        local bx,by=x+math.cos(t)*rx,y+math.sin(t)*ry
        surface(x,y,middle,ax,ay,c,bx,by,c,bx,by,c)
        ax,ay=bx,by
    end
end
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local points, previousPortal, previousCheck = {}, {}, {}
portal.bursts, check.bursts, spawn.bursts = {}, {}, {}
local function reset()
    table.clear(points)
    table.clear(portal.bursts)
    table.clear(check.bursts)
    table.clear(spawn.bursts)
    table.clear(previousPortal)
    table.clear(previousCheck)
end
weave.on("session.reset", reset)
weave.on("options.changed", function(key)
    if key == "portal_on" then table.clear(previousPortal) table.clear(portal.bursts) end
    if key == "check_on" then table.clear(previousCheck) table.clear(check.bursts) end
    if key == "spawn_on" then table.clear(spawn.bursts) end
    if key == "death_on" then table.clear(points) end
end)
local function burst(settings, x, y, variant)
    local bursts = settings.bursts
    if #bursts >= 32 then table.remove(bursts, 1) end
    bursts[#bursts + 1] = {x = x, y = y, at = time, variant = variant}
end
local function drawRings(cfg)
    local bursts = cfg.bursts
    for i=#bursts,1,-1 do
        local p=bursts[i]
        local t=(time-p.at)*1000/cfg.life
        if t>=1 then table.remove(bursts,i) continue end
        local power=math.floor(cfg.alpha*2.55*(1-t*t))
        local c=if cfg.rainbow==2 then hue(p.at*0.41) else colors[cfg.color]
        local x,y=p.x,p.y
        local shrinking=p.variant==1
        local r=(if shrinking then (1-t)^2 else 1-(1-t)^3)*cfg.radius+3
        glow(x,y,r+12,r+12,c,power*0.58,18)
        for layer=1,cfg.layers do
            ring(x,y,r*layer/cfg.layers,1+2*(1-t),c+math.floor(power*layer/cfg.layers),28)
        end
        for j=1,cfg.rays do
            local ang=j*6.2831853/cfg.rays+(if shrinking then t else -t)
            local dx,dy=math.cos(ang),math.sin(ang)
            local len=6+math.abs(math.sin(j*2.1))*(1-t)*14
            local start=r*0.83
            stroke(x+dx*start,y+dy*start,x+dx*(start+len),y+dy*(start+len),1.6,c+power)
        end
    end
end
local function drawDeath()
    for i=#points,1,-1 do
        local p=points[i]
        local f=(time-p[3])*1000/death.life
        if f>=1 then table.remove(points,i) continue end
        local x,y=p[1],p[2]
        local a=math.floor(death.alpha*2.55*(1-f^2))
        local c=colors[death.color]
        if death.style==1 then
            local px=x+math.sin(f*6)*12
            local py=y-f*death.range*1.3
            glow(px,py,24,23,c,a*0.8,20)
            for j=-7,7 do
                local hh=math.sqrt(64-j*j)+6+math.sin(f*10+j*0.92)*1.5
                quad(px+j,py,1.1,hh,0,c+a)
            end
            for sign=-1,1,2 do quad(px+sign*3,py-2,1.7,3.3,0,0x142C4F00+a) end
        elseif death.style==4 then
            for j=1,math.min(8,death.count) do
                local theta=j*2.4+0.4
                local ax,ay=x,y
                for n=1,8 do
                    local len=death.range*n*0.125*(1-(1-f)^4)
                    local t=theta+math.sin(n*j*7+math.floor(f*16))*0.16
                    local bx,by=x+math.cos(t)*len,y+math.sin(t)*len
                    stroke(ax,ay,bx,by,5,c+math.floor(a*0.27))
                    stroke(ax,ay,bx,by,1.4,c+a)
                    ax,ay=bx,by
                end
            end
        else
            for j=1,death.count do
                local r=death.range*(0.6+(j*0.29)%0.5)
                local px=x+math.cos(j*2.4)*r*f
                local py=y+math.sin(j*2.4)*r*0.48*f
                if death.style==2 then
                    py-=f*r
                    for sign=-1,1,2 do quad(px+sign*1.3,py,3.7,6.3,sign*0.66,c+a) end
                else
                    py+=r*(f*f-f*1.1)
                    quad(math.floor(px*0.25)*4,math.floor(py*0.25)*4,4,4,0,c+a)
                end
            end
        end
    end
end
weave.on("world.after_players", function()
    drawRings(portal)
    drawRings(check)
    drawRings(spawn)
    drawDeath()
    paint()
    flush()
end)
local function nearestPortal(x,y,enter)
    local l,r=math.floor(x/32)-1,math.floor(y/32)-1
    local region=weave.map.region(l,r,3,3,0)
    local best,dist
    for n,bits in ipairs(region) do
        local kind=math.floor(bits/65536)%256
        if enter and (kind==10 or kind==26 or kind==31 or kind==63) or not enter and (kind==27 or kind==30) then
            local tx,ty=(l+(n-1)%3)*32+16,(r+math.floor((n-1)/3))*32+16
            local d=(tx-x)^2+(ty-y)^2
            if not dist or d<dist then best={tx,ty,math.floor(bits/16777216),kind} dist=d end
        end
    end
    return best
end
local function teleport(a, conn, tick, ev)
    local id,x,y=a[1],a[2],a[3]
    local p=previousPortal[conn]
    previousPortal[conn]={id,x,y,tick}
    if not p or id~=p[1] or tick<=p[4] or tick-p[4]>5 or (p[2]-x)^2+(p[3]-y)^2<portal.min^2 then return end
    for i=1,#ev,4 do
        if ev[i]==4 and ev[i+3]==id or ev[i]==3 and (x-ev[i+1])^2+(y-ev[i+2])^2<48^2 then return end
    end
    local entry=nearestPortal(p[2],p[3],true)
    local exit=nearestPortal(x,y,false)
    if not entry or not exit then return end
    if entry[4]==26 or entry[4]==10 then
        if exit[4]~=27 or entry[3]~=exit[3] then return end
    elseif exit[4]~=30 then return end
    if portal.ends~=3 then burst(portal,entry[1],entry[2],1) end
    if portal.ends~=2 then burst(portal,exit[1],exit[2],2) end
end
local function checkpoint(a, conn, tick)
    local p=previousCheck[conn]
    local id,x,y=a[1],a[2],a[3]
    local cp=if check.kind~=1 then weave.world.checkpoint(id) else -1
    local tile=0
    if check.kind~=2 then
        local row=weave.map.tile(x,y)
        for n=1,3,2 do
            if row[n] and row[n]>=35 and row[n]<=59 then tile=row[n] break end
        end
    end
    previousCheck[conn]={id,cp,tile,tick}
    if not p or p[1]~=id or p[4]>=tick or tick-p[4]>6 then return end
    if cp>0 and p[2]>=0 and cp~=p[2] or tile>0 and tile~=p[3] then burst(check,x,y,2) end
end

-- 遍历一次本地角色，复用同帧的重生和死亡事件排除假传送。
weave.on("tick", function(tick, switched)
    if switched then table.clear(previousPortal) table.clear(previousCheck) end
    if portal.on ~= 1 and check.on ~= 1 and spawn.on ~= 1 and death.on ~= 1 then return end
    local c = weave.world.clock()
    if not c[6] then return end
    local ev = if portal.on == 1 or spawn.on == 1 or death.on == 1 then weave.world.objects(4) else nil
    local mine, other
    for conn = 0, 1 do
        local id = c[4 + conn]
        if id < 0 then continue end
        local selected = conn == c[6]
        local teleporting = portal.on == 1 and (selected or portal.duo == 2)
        local checking = check.on == 1 and (selected or check.duo == 2)
        if not teleporting and not checking and (spawn.on ~= 1 or #ev == 0) then continue end
        local a = weave.world.actor(id)
        if not a[1] then continue end
        if selected then mine = a else other = a end
        if teleporting then teleport(a, conn, tick, ev) end
        if checking then checkpoint(a, conn, tick) end
    end
    if spawn.on ~= 1 and death.on ~= 1 then return end
    for i = 1, #ev, 4 do
        local x, y = ev[i + 1], ev[i + 2]
        if ev[i] == 3 and spawn.on == 1 then
            local self = mine and (mine[2] - x)^2 + (mine[3] - y)^2 <= 32^2
            local owned = self or other and (other[2] - x)^2 + (other[3] - y)^2 <= 32^2
            if spawn.scope == 1 and self or spawn.scope == 2 and owned or spawn.scope == 3 or spawn.scope == 4 and not owned then
                burst(spawn, x, y, 1)
            end
        elseif ev[i] == 4 and death.on == 1 then
            local id = ev[i + 3]
            local own = id == c[4] or id == c[5]
            if death.scope == 1 and id ~= c[4 + c[6]] or death.scope == 2 and not own or death.scope == 4 and own then continue end
            if #points >= 16 then table.remove(points, 1) end
            points[#points + 1] = {x, y, time}
        end
    end
end)
