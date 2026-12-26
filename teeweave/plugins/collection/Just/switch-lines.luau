-- id=just.switch-lines
-- name=Just 开关与门的连线
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=按编号匹配开关与门、激光和其他机关。开启与关闭使用两种颜色，光点从开关流向目标。
-- usage=显示角色周围的静态机关关系。默认颜色表示开关的用途。也可按客户端所见机关状态着色，缺少数据时用灰色。
-- parameters=显示时机、触发距离 (格)、搜索半径 (格)、颜色依据、连接对象、线宽、最多连线、配色
-- tags=jc_switch_xray

local o = weave.options
local cfg = {
    trigger = o.choice("trigger", "显示时机", 1, "靠近时|附近全部"),
    distance = o.slider("distance", "触发距离 (格)", 5, 1, 20),
    radius = o.slider("radius", "搜索半径 (格)", 32, 8, 43),
    tint = o.choice("tint", "颜色依据", 1, "开关用途|当前机关状态"),
    objects = o.choice("objects", "连接对象", 1, "只连门|门和实体|所有开关目标"),
    width = o.slider("width", "线宽", 2, 1, 6),
    capacity = o.slider("capacity", "最多连线", 20, 1, 60),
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)

local switches,loads,cx,cy,cache,due = {},{}
local function reset() switches,loads,cx,cy,cache,due = {},{},nil,nil,nil,nil end
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)
weave.on("tick",function(t)
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then reset() return end
    local x,y=math.floor(a[2]/32),math.floor(a[3]/32)
    local key=cfg.radius*4+cfg.objects
    if cache==key and due and t>=due-6 and t<due then return end
    if cache==key and cx==x and cy==y then return end
    cache,cx,cy,due=key,x,y,t+6
    switches,loads={},{}
    local r=cfg.radius
    local width=2*r+1
    local cells=weave.map.region(x-r,y-r,width,width,1)
    for i,p in ipairs(cells) do
        local k,num=p%256,bit32.extract(p,8,8)
        if num==0 or k==0 then continue end
        local wx,wy=(x-r+(i-1)%width)*32+16,(y-r+math.floor((i-1)/width))*32+16
        if k>=22 and k<=25 then
            table.insert(switches,{wx,wy,num,k==22 or k==24})
        elseif k==240 or cfg.objects>=2 and k>191 or cfg.objects==3 then
            local group=loads[num]
            if not group then group={} loads[num]=group end
            if #group<64 then table.insert(group,{wx,wy}) end
        end
    end
    table.sort(switches,function(u,v)
        return (u[1]-a[2])^2+(u[2]-a[3])^2 < (v[1]-a[2])^2+(v[2]-a[3])^2
    end)
end)
weave.on("world.after_foreground",function()
    local a=weave.world.actor(weave.game.local_id())
    if not a[1] then return end
    local n=0
    for i=1,math.min(#switches,96) do
        local s=switches[i]
        if cfg.trigger==1 and (a[2]-s[1])^2+(a[3]-s[2])^2>(32*cfg.distance)^2 then continue end
        local group=loads[s[3]]
        if not group then continue end
        local tint=if s[4] then colors[cfg.color] else 0xFF716500
        if cfg.tint==2 then
            local state=weave.world.switch(s[3])
            tint=if not state[1] then 0xB6B7BB00 elseif state[1]==1 then colors[cfg.color] else 0xFF716500
        end
        ring(s[1],s[2],14,cfg.width,tint+210,16)
        for _,q in ipairs(group) do
            stroke(s[1],s[2],q[1],q[2],cfg.width+5,tint+31)
            stroke(s[1],s[2],q[1],q[2],cfg.width,tint+164)
            local t=time*0.68%1
            quad(s[1]+(q[1]-s[1])*t,s[2]+(q[2]-s[2])*t,6,6,0.785,0xFFFEFFEB)
            quad(q[1],q[2],9,9,0.785,tint+220)
            n+=1
            if n>=cfg.capacity then break end
        end
        if n>=cfg.capacity then break end
    end
    flush()
end)
