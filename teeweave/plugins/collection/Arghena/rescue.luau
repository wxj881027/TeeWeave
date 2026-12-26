-- id=arghena.rescue
-- name=Arghena 练习落点自救
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=练习中冻结后从附近可达的地面寻找落点。找不到地面时，可在上方留出下落空间。
-- usage=两项权限按场景选授。本地需要 Qm 本地练习开启自救协作。服务器只向已有练习队请求 /tpxy。未解冻前仅尝试一次，候选位置不模拟移动门和其他角色。
-- parameters=作用场景、等待时间 (ms)、水平搜索 (格)、向上搜索 (格)、空中候选、脚下净空 (格)、落点圆环 (%)、配色
-- tags=tc_spec_auto_rescue
-- permissions=practice.assist,game.practice_move

local o = weave.options
local cfg = {
    place = o.choice("place", "作用场景", 1, "按授权自动|仅本地练习|仅服务器练习"),
    wait = o.slider("wait", "等待时间 (ms)", 3000, 500, 8000),
    radius = o.slider("radius", "水平搜索 (格)", 12, 1, 30),
    height = o.slider("height", "向上搜索 (格)", 18, 4, 96),
    fallback = o.choice("fallback", "空中候选", 1, "开|关"),
    air = o.slider("air", "脚下净空 (格)", 3, 1, 8),
    ring = o.slider("ring", "落点圆环 (%)", 72, 0, 180),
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end

local localOK=weave.allowed("practice.assist")
local serverOK=weave.allowed("game.practice_move")
if not (localOK or serverOK) then print("请选择本地自救或服务器练习移动授权") return end

local function safe(x,y)
    local info=weave.map.info()
    if not info[1] then return end
    local r,up=cfg.radius,cfg.height
    local cx,cy=math.floor(x/32),math.floor(y/32)
    local l,t=cx-r,cy-up
    local w,h=2*r+1,up+math.min(r,14)+2
    local grid=weave.map.region(l,t,w,h,0)
    local switches=weave.map.region(l,t,w,h,1)
    if #grid~=w*h or #switches~=#grid then return end
    local start=1+up*w+r
    local queue={start}
    local seen={[start]=true}
    local function wall(k) return k==1 or k==3 end
    local function clear(k)
        if not grid[k] or grid[k]>=65536 or switches[k]~=0 then return false end
        local g,f=grid[k]%256,bit32.extract(grid[k],8,8)
        return (g==0 or g==11 or g==13 or g==145) and (f==0 or f==11 or f==13 or f==145)
    end
    local function add(k)
        if not seen[k] and grid[k] and not wall(grid[k]%256) and grid[k]%256~=2 then
            seen[k]=true
            queue[#queue+1]=k
        end
    end
    local head=1
    local airborne
    while head<=#queue do
        local k=queue[head]
        head+=1
        local col,row=(k-1)%w,math.floor((k-1)/w)
        local a,b=l+col,t+row
        if a<0 or b<0 or a>=info[1] or b>=info[2] then continue end
        if clear(k) and k~=start and row<h-1 and (a-cx)^2+(b-cy)^2<=95^2 then
            local gx,gy=a*32+16,b*32+16
            if wall(grid[k+w]%256) then return gx,gy end
            if not airborne and cfg.fallback==1 and cy-b>=cfg.air and b+cfg.air<info[2] then
                local open=true
                for j=1,cfg.air-1 do
                    if not clear(k+j*w) then open=false break end
                end
                if open then airborne={gx,gy} end
            end
        end
        add(k-w)
        if col>0 then add(k-1) end
        if col<w-1 then add(k+1) end
        add(k+w)
    end
    if airborne then return airborne[1],airborne[2] end
end
local attempt
local function reset() attempt=nil end
weave.on("game.death",reset)
weave.on("session.reset",reset)
weave.on("options.changed",reset)
local function check(sim,id,x,y,tick,rate,ice)
    if not ice then reset() return end
    if not attempt or attempt.id~=id or attempt.sim~=sim or attempt.start>tick then
        local a,b=safe(x,y)
        attempt={id=id,x=a,y=b,start=tick,sim=sim,progress=0}
    end
    local s=attempt
    if not s.x or s.done then return end
    if (s.x-x)^2+(s.y-y)^2>(96*32)^2 then s.done=true return end
    s.progress=math.min(1,(tick-s.start)*1000/(cfg.wait*rate))
    if s.progress<1 then return end
    s.done=true
    if sim then weave.practice.rescue(id,s.x,s.y)
    else weave.game.practice_move(id,s.x,s.y) end
end
weave.on("tick",function(tick,swapped)
    local c=weave.world.clock()
    if swapped or not c[6] or c[7]==1 then reset() return end
    if localOK and cfg.place~=3 then
        local sim=weave.practice.rescue_target()
        if sim[1] then check(true,sim[1],sim[2],sim[3],sim[4],c[2],sim[5]==1) return end
    end
    if not serverOK or cfg.place==2 then reset() return end
    local id=c[4+c[6]]
    local row=weave.world.actor(id)
    local s=weave.world.status(id)
    if not row[1] or s[4]~=1 or s[2]~=0 or s[3]~=0 or s[10]~=0 then reset() return end
    check(false,id,s[5],s[6],tick,c[2],frozen(row,1,tick))
end)
weave.on("world.after_foreground",function()
    local s=attempt
    if not s or not s.x or s.done or cfg.ring==0 then return end
    local r=cfg.ring*0.25
    ring(s.x,s.y,r,2,0x040E2699,32)
    local c=colors[cfg.color]+238
    for i=0,math.floor(32*s.progress)-1 do
        local t=i*math.pi/16-math.pi/2
        local u=t+math.pi/16
        stroke(s.x+math.cos(t)*r,s.y+math.sin(t)*r,s.x+math.cos(u)*r,s.y+math.sin(u)*r,2,c)
    end
    quad(s.x,s.y,5,5,0.785,c)
    flush()
end)
