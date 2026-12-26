-- id=best.frozen
-- name=Best 冰层牵引与冻结闪电
-- version=2.0.0
-- default=0
-- category=世界特效
-- description=用光丝表现与附近冻结格的距离，角色由可移动变为冻结时在冻结点落下闪电。
-- usage=只绘制光效，不产生拉力。牵引数量和范围决定附近可见的光丝数。闪电可选角色范围和闪光。
-- parameters=开启冰层牵引、作用距离、最多冰丝、护盾、护盾半径、线宽、冰屑、不透明度 (%)、配色、开启冻结闪电、对象、高度、线宽 (%)、分叉数、冰霜火花、持续毫秒、闪电颜色
-- tags=bc_freeze_pull bc_freeze_lightning 冰层牵引 冻结闪电 best.freeze-pull best.freeze-lightning
-- groups=ice_on|冰层牵引,strike_on|冻结闪电
-- conflicts=best.freeze-pull,best.freeze-lightning
-- imports=best.freeze-pull|range|ice_range,best.freeze-pull|n|ice_n,best.freeze-pull|shield|ice_shield,best.freeze-pull|radius|ice_radius,best.freeze-pull|width|ice_width,best.freeze-pull|chips|ice_chips,best.freeze-pull|alpha|ice_alpha,best.freeze-pull|color|ice_color,best.freeze-lightning|scope|strike_scope,best.freeze-lightning|height|strike_height,best.freeze-lightning|width|strike_width,best.freeze-lightning|branches|strike_branches,best.freeze-lightning|flash|strike_flash,best.freeze-lightning|duration|strike_duration,best.freeze-lightning|color|strike_color

local o = weave.options
local cfg = {
    ice_on = o.choice("ice_on", "开启冰层牵引", 1, "开|关"),
    ice_range = o.slider("ice_range", "作用距离", 184, 50, 460),
    ice_n = o.slider("ice_n", "最多冰丝", 7, 1, 16),
    ice_shield = o.choice("ice_shield", "护盾", 1, "开|关"),
    ice_radius = o.slider("ice_radius", "护盾半径", 30, 20, 55),
    ice_width = o.slider("ice_width", "线宽", 2, 1, 6),
    ice_chips = o.slider("ice_chips", "冰屑", 3, 0, 7),
    ice_alpha = o.slider("ice_alpha", "不透明度 (%)", 80, 4, 100),
    ice_color = o.choice("ice_color", "配色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    strike_on = o.choice("strike_on", "开启冻结闪电", 1, "开|关"),
    strike_scope = o.choice("strike_scope", "对象", 1, "自己|可见角色"),
    strike_height = o.slider("strike_height", "高度", 400, 100, 900),
    strike_width = o.slider("strike_width", "线宽 (%)", 100, 50, 200),
    strike_branches = o.slider("strike_branches", "分叉数", 3, 0, 8),
    strike_flash = o.choice("strike_flash", "冰霜火花", 1, "开|关"),
    strike_duration = o.slider("strike_duration", "持续毫秒", 390, 150, 1200),
    strike_color = o.choice("strike_color", "闪电颜色", 5, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}

local ice, strike = {}, {}
local groups = {ice = ice, strike = strike}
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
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
local function stroke(ax, ay, bx, by, size, color)
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0.001 then quad((ax + bx) / 2, (ay + by) / 2, len + 0.35, size, math.atan2(dy, dx), color) end
end
-- 仅在越过几个地图格后重取邻域，连续帧复用结果。
local spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil
local function clearArea() spots,lastX,lastY,settings,nextTick={},nil,nil,nil,nil end
weave.on("session.reset",clearArea)
weave.on("game.map_ready",clearArea)
local function gather(t,layer,key,accept)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y=math.floor(a[2]/32),math.floor(a[3]/32)
    if settings==key and lastX and math.abs(x-lastX)<=3 and math.abs(y-lastY)<=3 then return end
    if settings==key and nextTick and t>=nextTick-5 and t<nextTick then return end
    lastX,lastY,settings,nextTick=x,y,key,t+5
    local width,height=65,43
    local grid=weave.map.region(x-32,y-21,width,height,layer)
    table.clear(spots)
    for i,p in ipairs(grid) do
        if p==0 then continue end
        local kind=accept(p)
        if not kind then continue end
        local tx,ty=x-32+(i-1)%width,y-21+math.floor((i-1)/width)
        local d=(tx-x)^2+(ty-y)^2
        table.insert(spots,{tx*32+16,ty*32+16,kind,d})
    end
    if #spots>1 then table.sort(spots,function(a,b) return a[4]<b[4] end) end
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local function frozen(k) return k==9 or k==12 or k==144 end
local function icy(p) return frozen(p%256) or frozen(bit32.extract(p,8,8)) end
weave.on("world.before_players",function()
    if ice.on ~= 1 then return end
    if not spots[1] then return end
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local x,y=a[2],a[3]
    local radius=ice.radius
    local tint=colors[ice.color]
    local count=0
    for i=1,math.min(#spots,96) do
        local p=spots[i]
        local dx,dy=p[1]-x,p[2]-y
        local dist=math.sqrt(dx*dx+dy*dy)
        if dist<=radius or dist>=ice.range then continue end
        dx,dy=dx/dist,dy/dist
        local pull=1-dist/ice.range
        local alpha=math.floor(ice.alpha*2.55*math.sqrt(pull))
        local sx,sy=x+dx*radius,y+dy*radius
        local ax,ay=sx,sy
        for k=1,13 do
            local u=k/13
            local bend=math.sin(u*3.14159)*(3*math.sin(time*9-u*8+i)+math.sin(time*4+i)*dist*0.085)
            local bx,by=sx+(p[1]-sx)*u+dy*bend,sy+(p[2]-sy)*u-dx*bend
            stroke(ax,ay,bx,by,ice.width+3,tint+math.floor(alpha*0.14))
            stroke(ax,ay,bx,by,ice.width*(1-u*0.52),tint+math.floor(alpha*(1-u*0.7)))
            ax,ay=bx,by
        end
        glow(sx,sy,9,9,tint,alpha,10)
        if ice.shield==1 then
            local base=math.atan2(dy,dx)
            local prevX,prevY
            for k=-4,4 do
                local r=base+k*0.105
                local bx,by=x+math.cos(r)*radius,y+math.sin(r)*radius
                if prevX then stroke(prevX,prevY,bx,by,1.7,tint+math.floor(alpha*(1-math.abs(k-0.5)/4))) end
                prevX,prevY=bx,by
            end
        end
        for k=1,ice.chips do
            local u=(time*1.7+k/7+i*0.37)%1
            local v=math.sin(i*17+k*8)*u*20
            quad(sx-dx*u*7+dy*v,sy-dy*u*7-dx*v+u*u*10,3-u,2,u*6,tint+math.floor(alpha*(1-u)))
        end
        count+=1
        if count>=ice.n then break end
    end
    paint()
    flush()
end)

local seen, strikes = {}, {}
local function clearBolts()
    table.clear(seen)
    table.clear(strikes)
end
weave.on("session.reset", clearBolts)
weave.on("options.changed", function(key)
    if key == "strike_on" then clearBolts() end
    if key == "ice_on" then clearArea() end
end)
local function bolt(x, y)
    local points = {}
    for j = 0, 15 do
        local w = j * 1.3 + 6
        points[j + 1] = {x + (if j == 0 then 0 else (math.random() * 2 - 1) * w), y - strike.height * j / 15}
    end
    if #strikes >= 10 then table.remove(strikes, 1) end
    table.insert(strikes, {pos = points, start = time})
end
weave.on("tick", function(tick, switched)
    if ice.on == 1 then gather(tick, 0, 1, icy) end
    if strike.on ~= 1 then return end
    if switched then table.clear(seen) end
    for _, id in ipairs(weave.game.players()) do
        local p = weave.game.player(id)
        if p[8] ~= 1 or p[13] ~= 1 then seen[id] = nil continue end
        local frozen = p[9] == -1 or p[9] > tick
        if seen[id] == false and frozen and (strike.scope == 2 or id == weave.game.local_id()) then bolt(p[11], p[12]) end
        seen[id] = frozen
    end
end)
weave.on("world.after_players", function()
    for n = #strikes, 1, -1 do
        local s = strikes[n]
        local age = (time - s.start) * 1000 / strike.duration
        if age >= 1 then table.remove(strikes, n) continue end
        local opacity = (1 - age)^2
        local col = colors[strike.color]
        local w = strike.width / 100
        for j = 2, #s.pos do
            local a, b = s.pos[j - 1], s.pos[j]
            stroke(a[1], a[2], b[1], b[2], 12 * w, col + math.floor(65 * opacity))
            stroke(a[1], a[2], b[1], b[2], 4 * w, col + math.floor(230 * opacity))
            stroke(a[1], a[2], b[1], b[2], w, 0xFFFFFF00 + math.floor(249 * opacity))
        end
        for j = 1, strike.branches do
            local a = s.pos[3 + (j * 5) % 12]
            local dx = (if j % 2 == 0 then 1 else -1) * (24 + j * 2)
            stroke(a[1], a[2], a[1] + dx, a[2] + 26, w, col + math.floor(180 * opacity))
            stroke(a[1] + dx, a[2] + 26, a[1] + dx * 1.3, a[2] + 70, w, col + math.floor(120 * opacity))
        end
        if strike.flash == 1 then
            local origin = s.pos[1]
            for j = 1, 16 do
                local theta = j * 2.4
                local r = (30 + (j * 17) % 44) * math.sqrt(age)
                quad(origin[1] + math.cos(theta) * r, origin[2] + math.sin(theta) * r, 8, 2, theta, col + math.floor(255 * opacity))
            end
        end
    end
    flush()
end)
