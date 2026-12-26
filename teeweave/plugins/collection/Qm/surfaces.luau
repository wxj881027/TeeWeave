-- id=qm.surfaces
-- name=Qm 实体层动态轮廓
-- version=1.1.0
-- default=0
-- category=地图
-- description=按实体类别拼合外沿，支持圆角、延伸地图边缘、渐变辉光和沿墙脉冲，底色和边框可分别自定义。
-- usage=底色和轮廓可填 ice=70AFFF|death=FF6677 ，清空可恢复默认。类别按选项顺序为 hook、solid、death、ice、deep、thaw、unfreeze、start、finish、enter、exit。默认随实体层开启，每帧生成至多 4 块缓存，最多画 1800 段边。缩远时优先覆盖镜头附近，缓存不足可能只画轮廓。不改地图或碰撞。填好后点「应用」。
-- parameters=生效场景、底色 (%)、边缘亮度 (%)、描边宽度 (十分之一)、圆角半径、光晕宽度、脉冲流速、边界延伸、可钩墙、不可钩墙、死亡、冻结、深冻、解冻、解深冻、起点、终点、传送入口、传送出口
-- tags=qm_entity_surface_outline
-- texts=fill|各类格子底色,edge|各类格子轮廓色
-- groups=where|显示条件与轮廓,hook|地形类别

local o = weave.options
local cfg = {
    where = o.choice("where", "生效场景", 1, "实体层开启|只全实体|所有地图"),
    fill = o.slider("fill", "底色 (%)", 32, 0, 100),
    alpha = o.slider("alpha", "边缘亮度 (%)", 80, 4, 100),
    width = o.slider("width", "描边宽度 (十分之一)", 16, 4, 46),
    round = o.slider("round", "圆角半径", 5, 0, 11),
    glow = o.slider("glow", "光晕宽度", 9, 1, 19),
    motion = o.slider("motion", "脉冲流速", 92, 0, 225),
    extend = o.choice("extend", "边界延伸", 1, "关|开"),
    hook = o.choice("hook", "可钩墙", 2, "隐藏|描边|辉光|脉冲"),
    solid = o.choice("solid", "不可钩墙", 2, "隐藏|描边|辉光|脉冲"),
    death = o.choice("death", "死亡", 4, "隐藏|描边|辉光|脉冲"),
    ice = o.choice("ice", "冻结", 3, "隐藏|描边|辉光|脉冲"),
    deep = o.choice("deep", "深冻", 3, "隐藏|描边|辉光|脉冲"),
    thaw = o.choice("thaw", "解冻", 3, "隐藏|描边|辉光|脉冲"),
    unfreeze = o.choice("unfreeze", "解深冻", 3, "隐藏|描边|辉光|脉冲"),
    start = o.choice("start", "起点", 2, "隐藏|描边|辉光|脉冲"),
    finish = o.choice("finish", "终点", 4, "隐藏|描边|辉光|脉冲"),
    enter = o.choice("enter", "传送入口", 4, "隐藏|描边|辉光|脉冲"),
    exit = o.choice("exit", "传送出口", 3, "隐藏|描边|辉光|脉冲"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local defaults = {fill = "", edge = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 350 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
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
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
-- 每块 14×14，外围多读一圈。镜头微移时不重复构建，缓存按地图和选项失效。
local page, serial, age, current = {}, 0, 0, ""
local function clear()
    for _,p in pairs(page) do if p.allocated then weave.draw.release(p.id) end end
    table.clear(page)
    serial,age = 0,0
end
weave.on("session.reset", clear)
weave.on("game.map_ready", clear)
local function visible(style, drawBlock,render)
    if style ~= current then clear() current = style end
    local rect = weave.world.bounds()
    if not rect[1] then return end
    local cx,cy = math.floor((rect[1]+rect[3])/896),math.floor((rect[2]+rect[4])/896)
    age += 1
    local quota = 4
    for key,p in pairs(page) do
        if p.age < age-4 then
            if p.allocated then weave.draw.release(p.id) end
            page[key] = nil
        end
    end
    for yy = math.max(cy-3, math.floor(rect[2]/448)), math.min(cy+3, math.floor(rect[4]/448)) do
        for xx = math.max(cx-4, math.floor(rect[1]/448)), math.min(cx+4, math.floor(rect[3]/448)) do
            local key = yy*131072+xx
            local p = page[key]
            if not p and quota > 0 then
                serial += 1
                quota -= 1
                local geometry,lines = drawBlock(xx*14, yy*14)
                p = {id=serial, age=age, lines=lines, empty=#geometry==0}
                if not p.empty then
                    p.allocated = weave.draw.cache(p.id, geometry)
                    if not p.allocated then
                        -- 资源不足时暂时仅画边界，避免把密集地图的完整批次再存一份。
                        if #geometry<=768 then p.fallback=geometry end
                    end
                end
                page[key] = p
            end
            if p then
                p.age = age
                render(p.lines)
                if p.fallback then weave.draw.sprites(p.fallback)
                elseif p.allocated and not weave.draw.cached(p.id) then page[key] = nil end
            end
        end
    end
end
local function push(a,x,y,w,h,angle,c)
    local n = #a
    a[n+1],a[n+2],a[n+3],a[n+4],a[n+5],a[n+6] = x,y,w,h,angle,c
end
local keys={"hook","solid","death","ice","deep","thaw","unfreeze","start","finish","enter","exit"}
local colors={0xD1ECFF00,0xD89C6800,0xFF454A00,0x50ACFF00,0x956BFF00,0x47E5AB00,
    0xB0EB5D00,0x64FF8A00,0xFFD04F00,0xFDA5FA00,0x73D9F300}
local indices={[1]=1,[3]=2,[2]=3,[9]=4,[12]=5,[144]=5,[11]=6,[13]=7,[145]=7,[33]=8,[34]=9}
local portals={[10]=10,[14]=10,[15]=10,[26]=10,[31]=10,[63]=10,[27]=11,[30]=11}
local fill,edge,mode={},{},{}
local changed=true
weave.on("options.text",function() changed=true end)
weave.on("options.changed",function() changed=true end)
local function parse(value,target)
    for id,c in ipairs(colors) do target[id]=c end
    for key,hex in string.gmatch(value,"([a-z]+)=([%x]+)") do
        local index=table.find(keys,key)
        if index and #hex==6 then target[index]=tonumber(hex,16)*256 end
    end
end
local function update()
    clear()
    for i,name in ipairs(keys) do mode[i]=cfg[name] end
    parse(text.fill,fill)
    parse(text.edge,edge)
    changed=false
end

-- 一条边可被相邻格共享。同类格之间略过这条边，转角只在外露位置生成。
local function segment(lines,k,x,y,u,v)
    local dx,dy=u-x,v-y
    local len=math.sqrt(dx*dx+dy*dy)
    if len<0.1 then return end
    local n=#lines
    lines[n+1],lines[n+2],lines[n+3],lines[n+4]=x,y,u,v
    lines[n+5],lines[n+6],lines[n+7],lines[n+8]=k,-dy/len,dx/len,math.atan2(dy,dx)
end
local function corner(lines,k,x,y,theta,r)
    if r==0 then return end
    local a,b=x+r*math.cos(theta),y+r*math.sin(theta)
    for j=1,3 do
        local t=theta+j*math.pi/6
        local u,v=x+r*math.cos(t),y+r*math.sin(t)
        segment(lines,k,a,b,u,v)
        a,b=u,v
    end
end
local function chunk(l,t)
    local grid=weave.map.region(l-1,t-1,16,16,0)
    local switches=weave.map.region(l-1,t-1,16,16,1)
    local w=weave.map.info()
    local list,lines,tiles={},{},{}
    if not w[1] or w[1]<1 or w[2]<1 then return list,buffer.create(0) end
    local extend=cfg.extend==2
    -- 当一整块位于图外时，读取最近的一列或一行，避免逐格跨语言查询。
    local x0,y0=math.clamp(l-1,0,w[1]-1),math.clamp(t-1,0,w[2]-1)
    local bw,bh=math.clamp(l+14,0,w[1]-1)-x0+1,math.clamp(t+14,0,w[2]-1)-y0+1
    if extend and (bw<16 or bh<16) then
        grid=weave.map.region(x0,y0,bw,bh,0)
        switches=weave.map.region(x0,y0,bw,bh,1)
    end
    for j=1,256 do
        local idx=j
        if extend and (bw<16 or bh<16) then
            local gx=math.clamp(l-1+(j-1)%16,0,w[1]-1)-x0
            local gy=math.clamp(t-1+math.floor((j-1)/16),0,w[2]-1)-y0
            idx=gy*bw+gx+1
        end
        local cell=grid[idx] or 0
        local sw=(switches[idx] or 0)%256
        local k=portals[bit32.extract(cell,16,8)] or indices[bit32.extract(cell,8,8)] or indices[cell%256]
        if not k and (sw==9 or sw==11 or sw==12 or sw==13) then k=indices[sw] end
        if k and mode[k]>1 then tiles[j]=k end
    end
    local r=cfg.round
    for row=1,14 do
        for col=1,14 do
            local j=row*16+col+1
            local k=tiles[j]
            if not k then continue end
            local x,y=(l+col-1)*32,(t+row-1)*32
            local north,south=tiles[j-16]~=k,tiles[j+16]~=k
            local west,east=tiles[j-1]~=k,tiles[j+1]~=k
            local tl,tr=if north and west then r else 0,if north and east then r else 0
            local bl,br=if south and west then r else 0,if south and east then r else 0
            if cfg.fill>0 then
                local color=fill[k]+math.floor(cfg.fill*2.55)
                if tl+tr+bl+br==0 then
                    push(list,x+16,y+16,32,32,0,color)
                else
                    push(list,x+16,y+16,32,32-2*r,0,color)
                    for n=1,2 do
                        local shift=if n==1 then 0.35 else 0.04
                        local py=r*(n*0.5-0.25)
                        push(list,x+16+(tl-tr)*shift/2,y+py,32-(tl+tr)*shift,r/2,0,color)
                        push(list,x+16+(bl-br)*shift/2,y+32-py,32-(bl+br)*shift,r/2,0,color)
                    end
                end
            end
            if north then segment(lines,k,x+tl,y,x+32-tr,y) end
            if east then segment(lines,k,x+32,y+tr,x+32,y+32-br) end
            if south then segment(lines,k,x+32-br,y+32,x+bl,y+32) end
            if west then segment(lines,k,x,y+32-bl,x,y+tl) end
            corner(lines,k,x+r,y+r,math.pi,tl)
            corner(lines,k,x+32-r,y+r,-math.pi/2,tr)
            corner(lines,k,x+32-r,y+32-r,0,br)
            corner(lines,k,x+r,y+32-r,math.pi/2,bl)
        end
    end
    -- 密集图块在 Lua 表里会占用大量空间，缓存改存与绘制精度一致的浮点数。
    local packed=buffer.create(#lines*4)
    for i,v in ipairs(lines) do buffer.writef32(packed,(i-1)*4,v) end
    return list,packed
end

local draws=0
local function render(lines)
    local read=buffer.readf32
    for n=0,buffer.len(lines)-32,32 do
        if draws>=1800 then return end
        local x,y,u,v,k=read(lines,n),read(lines,n+4),read(lines,n+8),read(lines,n+12),read(lines,n+16)
        local c=edge[k]
        local pulse=if mode[k]==4 then 0.69+0.31*math.sin(time*cfg.motion*0.04-(x+y)*0.023) else 1
        local a=math.floor(pulse*cfg.alpha*2.55)
        local dx,dy=u-x,v-y
        quad((x+u)*0.5,(y+v)*0.5,math.sqrt(dx*dx+dy*dy)+0.55,cfg.width*0.1,read(lines,n+28),c+a)
        if mode[k]>=3 then
            local inset=cfg.glow*(0.65+pulse*0.35)
            local nx,ny=read(lines,n+20)*inset,read(lines,n+24)*inset
            local start=c+math.floor(a*0.56)
            surface(x,y,start,u,v,start,u+nx,v+ny,c,x+nx,y+ny,c)
        end
        draws+=1
    end
end
weave.on("world.after_foreground",function()
    local overlay=weave.map.overlay()
    if cfg.where==1 and overlay==0 or cfg.where==2 and overlay<100 then return end
    if changed then update() end
    draws=0
    visible("surfaces",chunk,render)
    paint()
    flush()
end)
