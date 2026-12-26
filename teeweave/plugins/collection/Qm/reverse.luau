-- id=qm.reverse
-- name=Qm 加速带反穿指引
-- version=1.1.0
-- default=0
-- category=几何辅助
-- description=合并连续同向加速格，沿反穿方向画箭头。用当前轴向速度和分区调参估计沿通道通过的可能性。
-- usage=箭头表示逆推力方向。绿为各次采样均通过，黄为部分通过，红为当前速度受阻，灰为未估算。仅适用水平或竖直通道，按当前速度、轴向输入和静态分区近似估计，不含其他玩家、钩、动态门和武器作用。
-- parameters=通道方向、入口判断、判断半径 (格)、最多估算通道、线宽、各格分隔线、不透明度 (%)
-- tags=qm_speedup_reverse_hint

local o = weave.options
local cfg = {
    axis = o.choice("axis", "通道方向", 1, "横向和纵向|只横向|只纵向"),
    motion = o.choice("motion", "入口判断", 1, "多次采样|从格边开始|只画方向"),
    reach = o.slider("reach", "判断半径 (格)", 12, 2, 26),
    lines = o.slider("lines", "最多估算通道", 10, 1, 28),
    width = o.slider("width", "线宽", 2, 1, 6),
    mark = o.choice("mark", "各格分隔线", 1, "开|关"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 4, 100),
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
local function frozen(a, i, tick)
    local endTick = a[i + 15]
    return endTick == -1 or endTick > tick or bit32.band(a[i + 16], 3) ~= 0
end

local lanes={}
local sampled,nextCheck
local function reset()
    table.clear(lanes)
    sampled,nextCheck=nil,nil
end
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)
weave.on("options.changed",reset)
local function classify(cell)
    local kind=bit32.rshift(cell,24)
    return (kind==28 or kind==29) and kind
end
local function build()
    local cells,sorted={},{}
    table.clear(lanes)
    for n=1,math.min(128,#spots) do
        local p=spots[n]
        local x,y=p[1],p[2]
        local s=weave.map.speedup(x,y)
        if not s[1] or s[3]<=0 or weave.map.solid(x,y) then continue end
        local dx,dy=math.round(s[1]),math.round(s[2])
        if math.abs(dx)+math.abs(dy)~=1 or math.abs(s[1]-dx)+math.abs(s[2]-dy)>0.001 then continue end
        if cfg.axis==2 and dy~=0 or cfg.axis==3 and dx~=0 then continue end
        local tile=weave.map.tile(x,y)
        local tuning=weave.map.region(math.floor(x/32),math.floor(y/32),1,1,3)
        if not tile[1] or not tuning[1] then continue end
        local cell={x=x,y=y,dx=dx,dy=dy,force=s[3],cap=s[4],old=s[5]==28,zone=tuning[1]%256,
            ground=weave.map.solid(x,y+32),g=tile[1],f=tile[3],index=x+y*33554432}
        cells[cell.index]=cell
        sorted[#sorted+1]=cell
    end
    for _,p in ipairs(sorted) do
        local delta=(p.dx+p.dy*33554432)*32
        local a=cells[p.index+delta]
        if a and a.dx==p.dx and a.dy==p.dy then continue end
        local b=p
        local path={}
        while b and b.dx==p.dx and b.dy==p.dy do
            path[#path+1]=b
            b=cells[b.index-delta]
        end
        local last=path[#path]
        local function cut(pos,dir)
            local s=weave.map.speedup(pos.x+dir*p.dx*32,pos.y+dir*p.dy*32)
            return s[1] and (s[1]*p.dx+s[2]*p.dy)>0.9999
        end
        lanes[#lanes+1]={path=path,x=p.x+p.dx*16,y=p.y+p.dy*16,dx=-p.dx,dy=-p.dy,
            truncated=cut(p,1) or cut(last,-1),color=0xCDDCE800}
    end
end

-- 一维试算只追踪通道轴向；不改玩家输入。进入冰区以后下一次移动不再加速。
local function crosses(lane,velocity,other,entry,ice,tunings)
    local x=entry
    local horizontal=lane.dx~=0
    for _=1,80 do
        local cell=lane.path[1+math.floor(x/32)]
        if not cell then return x>=32*#lane.path end
        local z=cell.zone
        if not tunings[z] then tunings[z]=weave.world.motion(z) end
        local tune=tunings[z]
        if not tune[10] or tune[9]<=0 or tune[10]<=0 then return nil end
        if horizontal then
            other+=tune[1]
            if not ice then
                local cap=cell.ground and tune[2] or tune[5]
                local accel=cell.ground and tune[3] or tune[6]
                if velocity<cap then velocity=math.min(cap,velocity+accel) end
            else velocity*=cell.ground and tune[4] or tune[7] end
        else
            velocity+=tune[1]*lane.dy
            other*=cell.ground and tune[4] or tune[7]
        end
        if cell.old and cell.force==255 and cell.cap>0 then return false end
        local remaining=velocity+math.max(cell.old and 1 or 0,cell.cap/5)
        if cell.old and cell.cap>0 and math.floor(remaining)<=cell.force then return false end
        velocity-=cell.force
        if velocity<=0 then return false end
        if cell.g==9 or cell.g==12 or cell.g==144 or cell.f==9 or cell.f==12 or cell.f==144 then ice=true end
        if cell.g==11 or cell.g==13 or cell.g==145 or cell.f==11 or cell.f==13 or cell.f==145 then ice=false end
        local motion=velocity
        if horizontal then
            local speed=math.sqrt(velocity^2+other^2)*50
            if speed>tune[8] then motion/=tune[10]^((speed-tune[8])/tune[9]) end
            if cell.ground and other>0 then other=0 end
        end
        if motion~=motion or motion>6000 then return nil end
        x+=math.round(motion)
        if x>=32*#lane.path then return true end
        velocity,other=math.round(velocity*256)/256,math.round(other*256)/256
    end
    return nil
end

weave.on("tick",function(tick)
    local me=weave.world.actor(weave.game.local_id())
    if not me[1] then reset() return end
    gather(tick,1,cfg.axis,classify)
    if sampled~=spots[1] then sampled=spots[1] build() end
    if nextCheck and tick>=nextCheck-3 and tick<nextCheck then return end
    nextCheck=tick+3
    local tunes={}
    local tested=0
    for _,lane in ipairs(lanes) do
        local dx,dy=lane.dx,lane.dy
        local speed=me[4]*dx+me[5]*dy
        local along=(me[2]-lane.x)*dx+(me[3]-lane.y)*dy
        local across=(me[3]-lane.y)*dx-(me[2]-lane.x)*dy
        lane.color=0xCDDCE800
        if cfg.motion==3 or lane.truncated or tested>=cfg.lines or speed<0.5 or math.abs(across)>48
            or along< -cfg.reach*32 or along>=#lane.path*32 then continue end
        tested+=1
        local successes,total=0,0
        local count=cfg.motion==1 and along<0 and 5 or 1
        for k=1,count do
            local entry=along>=0 and along or math.min(31,speed)*(k-1)/4
            local ok=crosses(lane,speed,dx~=0 and me[5] or me[4],entry,frozen(me,1,tick),tunes)
            if ok==nil then continue end
            total+=1
            if ok then successes+=1 end
        end
        if total>0 then
            lane.color=successes==0 and 0xFF526900 or successes==count and 0x5AFFAB00 or 0xFEC65200
        end
    end
end)
weave.on("world.after_foreground",function()
    for _,p in ipairs(lanes) do
        local c=p.color+math.floor(cfg.alpha*2.55)
        local length=#p.path*32
        local dx,dy=p.dx,p.dy
        local x,y=p.x+(length-4)*dx,p.y+(length-4)*dy
        stroke(p.x+3*dx,p.y+3*dy,x,y,cfg.width,c)
        for _,side in ipairs({-1,1}) do
            stroke(x,y,x-dx*8+dy*6*side,y-dy*8+dx*6*side,cfg.width,c)
        end
        if cfg.mark==1 then
            for j=0,#p.path-1 do
                local ax,ay=p.x+32*dx*j,p.y+32*dy*j
                stroke(ax-dy*6,ay+dx*6,ax+dy*6,ay-dx*6,cfg.width,c)
            end
        end
    end
    flush()
end)
