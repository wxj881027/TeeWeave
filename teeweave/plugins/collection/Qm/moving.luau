-- id=qm.moving
-- name=Qm 动态机关实体
-- version=1.1.0
-- default=0
-- category=地图
-- description=在实体层中还原带机关标记的移动四边形。冻结、解冻、死亡、停止和可钩性分色，跟随原图的包络和视差。
-- usage=按 QFr、QUnFr、QDeath、QStopa、QCfrm、QHook、QUnHook 识别。默认只在实体比例 100% 时显示。普通模式的 water 命名可能只是美术，需手动开启。结果不参与碰撞。
-- parameters=显示条件、含 water 的图层和图片、机关范围、墙体、区域、描边宽度、不透明度 (%)、最多四边形
-- tags=qm_moving_tiles_entities

local o = weave.options
local cfg = {
    where = o.choice("where", "显示条件", 1, "全实体|任意实体比例|始终"),
    water = o.choice("water", "含 water 的图层和图片", 1, "仅 Gores|忽略|所有模式"),
    only = o.choice("only", "机关范围", 1, "全部命名机关|只画位置动画"),
    wall = o.choice("wall", "墙体", 1, "开|关"),
    zone = o.choice("zone", "区域", 1, "开|关"),
    edge = o.slider("edge", "描边宽度", 1, 0, 5),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 5, 100),
    budget = o.slider("budget", "最多四边形", 1024, 64, 2048),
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
local points,tmp={},{}
local function clipSide(input,output,axis,edge,keep)
    table.clear(output)
    local n=#input
    if n<6 then return end
    local x,y=input[n-1],input[n]
    local old=((if axis==1 then x else y)-edge)*keep
    for i=1,n,2 do
        local u,v=input[i],input[i+1]
        local new=((if axis==1 then u else v)-edge)*keep
        if (old<0)~=(new<0) then
            local t=old/(old-new)
            local k=#output
            output[k+1],output[k+2]=x+(u-x)*t,y+(v-y)*t
        end
        if new>=0 then
            local k=#output
            output[k+1],output[k+2]=u,v
        end
        x,y,old=u,v,new
    end
end
local function clip(group)
    clipSide(points,tmp,1,group[8],1)
    clipSide(tmp,points,1,group[8]+group[10],-1)
    clipSide(points,tmp,2,group[9],1)
    clipSide(tmp,points,2,group[9]+group[11],-1)
end
local kinds={QFr=1,QUnFr=2,QDeath=3,QStopa=4,QCfrm=5,QHook=6,QUnHook=7}
local shades={0x2489FF00,0x57EAAB00,0xFA435600,0xFFAD3900,0xC979FF00,0xC9CDD900,0x98785500}
local layers,info,gid,current,index,total={},nil,0,nil,0,0
local function reset()
    table.clear(layers)
    info,gid,current,index,total=nil,0,nil,0,0
end
weave.on("game.map_ready",reset)
weave.on("session.reset",reset)
weave.on("options.changed",function(key)
    if key=="water" or key=="budget" then reset() end
end)
local function scan()
    if not info then info=weave.map.info() end
    if not info[4] then info=nil return end
    if total>=cfg.budget or gid>=info[3] then return end
    local water=cfg.water==3 or cfg.water==1 and string.find(string.lower(weave.game.mode()),"gores",1,true)
    -- 单帧只检查有限数量的图层。跳过越界的组。
    for _=1,36 do
        if gid>=info[3] or total>=cfg.budget then break end
        if not current then
            current=weave.map.group(gid)
            if not current[11] or current[1]<0 or current[2]<=0 or current[1]+current[2]>info[4] then
                gid+=1 current=nil continue
            end
            index=current[1]
        end
        local layer=weave.map.layer(index)
        if layer[1]==3 and layer[3]>0 then
            local name=weave.map.layer_name(index)
            local kind=kinds[name]
            if not kind and water then
                local image=if layer[6]>=0 then weave.map.image_name(layer[6]) else ""
                if string.find(string.lower(name),"water",1,true) or string.find(string.lower(image),"water",1,true) then kind=1 end
            end
            if kind then
                local n=math.min(cfg.budget-total,layer[3])
                table.insert(layers,{group=current,gid=gid,layer=index,n=n,kind=kind})
                total+=n
            end
        end
        index+=1
        if index>=current[1]+current[2] then gid+=1 current=nil end
    end
end
local function show()
    local value=weave.map.overlay()
    return cfg.where==3 or cfg.where==2 and value>0 or value==100
end
local function drawLayer(entry,rect)
    local shade=shades[entry.kind]
    for start=0,entry.n-1,256 do
        local a=weave.map.world_quads(entry.gid,entry.layer,start,math.min(256,entry.n-start))
        for i=1,#a,14 do
            if cfg.only==2 and a[i+12]<0 then continue end
            local x1,y1,x2,y2,x3,y3,x4,y4=a[i],a[i+1],a[i+3],a[i+4],a[i+6],a[i+7],a[i+9],a[i+10]
            if math.max(x1,x2,x3,x4)<rect[1] or math.max(y1,y2,y3,y4)<rect[2]
                or math.min(x1,x2,x3,x4)>rect[3] or math.min(y1,y2,y3,y4)>rect[4] then continue end
            local alpha=(a[i+2]%256+a[i+5]%256+a[i+8]%256+a[i+11]%256)*cfg.alpha/400
            if alpha<1 then continue end
            local c=shade+math.floor(alpha)
            table.clear(points)
            points[1],points[2],points[3],points[4]=x1,y1,x2,y2
            points[5],points[6],points[7],points[8]=x3,y3,x4,y4
            if entry.group[7]~=0 then clip(entry.group) end
            if #points<6 then continue end
            if #points==8 then
                surface(points[1],points[2],c,points[3],points[4],c,points[5],points[6],c,points[7],points[8],c)
            else
                for j=3,#points-3,2 do
                    local u,v=points[j+2],points[j+3]
                    surface(points[1],points[2],c,points[j],points[j+1],c,u,v,c,u,v,c)
                end
            end
            if cfg.edge>0 then
                local edge=0x17172C00+math.floor(alpha*0.84)
                local prev=#points-1
                for j=1,#points,2 do
                    stroke(points[prev],points[prev+1],points[j],points[j+1],cfg.edge,edge)
                    prev=j
                end
            end
        end
    end
end
local function stage(wall)
    if not show() then return end
    if not wall then scan() end
    if #layers==0 or (if wall then cfg.wall else cfg.zone)==2 then return end
    local rect=weave.world.bounds()
    if not rect[4] then return end
    for _,entry in ipairs(layers) do
        if (entry.kind>=6)==wall then drawLayer(entry,rect) end
    end
    paint()
    flush()
end
weave.on("world.after_background",function() stage(false) end)
weave.on("world.after_foreground",function() stage(true) end)
