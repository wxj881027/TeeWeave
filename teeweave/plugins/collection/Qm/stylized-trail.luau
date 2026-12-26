-- id=qm.stylized-trail
-- name=Qm 风格拖尾
-- version=1.1.0
-- default=0
-- category=世界特效
-- description=按移动距离排布漫画笔锋、魔法双带、像素格、极光、墨迹、烈焰、星尘或黑闪，支持多角色。
-- usage=每秒采样 60 次。瞬移、死亡和换图时断开轨迹。多人同时拖尾时降低每人的绘制密度。
-- parameters=角色范围、风格、漫画与魔法、颜色来源、配色、采样长度、宽度、末端收尖、末端渐隐、不透明度 (%)、像素格边长、点缀间隔
-- tags=qm_tee_trail_style
-- groups=scope|范围和样式,length|尺寸和淡出,cell|细节

local o = weave.options
local cfg = {
    scope = o.choice("scope", "角色范围", 1, "自己|本体和分身|所有人|其他玩家"),
    style = o.choice("style", "风格", 4, "漫画|魔法|像素|极光|水墨|烈焰|星尘|黑闪"),
    classic = o.choice("classic", "漫画与魔法", 2, "旧版笔触|新版笔触"),
    palette = o.choice("palette", "颜色来源", 1, "风格预设|角色颜色|自选配色|彩虹"),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    length = o.slider("length", "采样长度", 25, 5, 200),
    width = o.slider("width", "宽度", 15, 2, 48),
    taper = o.choice("taper", "末端收尖", 1, "开|关"),
    fade = o.choice("fade", "末端渐隐", 1, "开|关"),
    alpha = o.slider("alpha", "不透明度 (%)", 80, 1, 100),
    cell = o.slider("cell", "像素格边长", 5, 2, 15),
    gap = o.slider("gap", "点缀间隔", 20, 6, 100),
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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local function blend(a,b,weight)
    weight=math.clamp(weight,0,1)
    local function channel(k)
        local v=math.floor(a/k)%256
        return math.floor(v+((math.floor(b/k)%256)-v)*weight+0.5)*k
    end
    return channel(16777216)+channel(65536)+channel(256)
end
local function hue(t)
    local function channel(p)
        return math.floor(87 + 168 * math.clamp(math.abs((t * 6 + p) % 6 - 3) - 1, 0, 1))
    end
    return channel(0) * 16777216 + channel(4) * 65536 + channel(2) * 256
end
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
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
-- 固定时间采样，保留累计移动距离。瞬移、死亡和切换角色后不连接旧采样。
local paths, nextAt = {}, 0
local function reset() table.clear(paths) nextAt = 0 end
weave.on("session.reset",reset)
weave.on("game.death",function(id) paths[id] = nil end)
weave.on("options.changed",function(key) if key == "scope" then reset() end end)
local function record(id,a,i)
    local x,y = a[i+1],a[i+2]
    local path = paths[id]
    if not path then path = {} paths[id] = path end
    if path.live and time-path.live > 0.2 then table.clear(path) end
    path.live = time
    local prev = path[#path]
    local length = 0
    if prev then
        length = math.sqrt((x-prev.x)^2+(y-prev.y)^2)
        if length > 220 then
            table.clear(path)
            path.live,prev,length = time,nil,0
        elseif length < 0.6 then return end
    end
    local d = if prev then prev.d + length else 0
    path[#path+1] = {x=x,y=y,at=time,d=d}
    if #path > cfg.length then table.remove(path,1) end
end
local function sample()
    if time < nextAt then return end
    nextAt = time+1/60-math.min(1/120,time-nextAt)
    each(record)
    for id,path in pairs(paths) do
        if path.live < time then paths[id] = nil continue end
        while #path > 1 and (#path > cfg.length or time-path[2].at > cfg.length/60) do
            table.remove(path,1)
        end
    end
end
local presets = {
    {0x181B2F00,0xF9F8EE00}, {0xAF67FF00,0xFFE8F900},
    {0x287EFF00,0xA2FAFF00}, {0x6045F300,0x40FFC200},
    {0x211B2C00,0x82728500}, {0xF11D2300,0xFFD65D00},
    {0x6A6AFA00,0xFFE6FF00}, {0x100A1F00,0xFE215200},
}
local function beam(ax,ay,bx,by,nx,ny,r1,r2,a,b)
    surface(ax+nx*r1,ay+ny*r1,a,bx+nx*r2,by+ny*r2,b,
        bx-nx*r2,by-ny*r2,b,ax-nx*r1,ay-ny*r1,a)
end
local function star(x,y,r,c)
    quad(x,y,r*0.36,r*2,0.19,c)
    quad(x,y,r*1.46,r*0.36,0.19,c)
end
local function pixel(x,y,cell,rgb,alpha)
    local ix,iy=math.floor(x/cell),math.floor(y/cell)
    local salt=(ix*17+iy*31)%19
    local c=blend(rgb,0xFFFFFF00,salt/36)
    quad((ix+0.5)*cell,(iy+0.5)*cell,cell-0.2,cell-0.2,0,c+math.floor(alpha))
end
local function segment(p,q,style,base,shine,u,v,step)
    local dx,dy=q.x-p.x,q.y-p.y
    local dist=q.d-p.d
    if dist<0.1 or v<=0 then return end
    local nx,ny=-dy/dist,dx/dist
    local r=cfg.width*0.5
    local ra=if cfg.taper==1 then r*u else r
    local rb=if cfg.taper==1 then r*v else r
    local aa=math.floor(cfg.alpha*2.55*(if cfg.fade==1 then u else 1))
    local ab=math.floor(cfg.alpha*2.55*(if cfg.fade==1 then v else 1))
    local seed=math.floor(q.d/9)
    local salt=(seed*83+9)%97/96
    local hit=math.floor(q.d/step)~=math.floor(p.d/step)
    if style==1 then
        local jag=if cfg.classic==1 then 1 else 0.72+0.55*salt
        beam(p.x,p.y,q.x,q.y,nx,ny,ra,rb*jag,base+aa,base+ab)
        local offset=r*0.38
        stroke(p.x+nx*offset,p.y+ny*offset,q.x+nx*offset,q.y+ny*offset,1.2,shine+ab)
        if hit then
            local sign=if salt<0.5 then 1 else -1
            stroke(q.x,q.y,q.x+nx*rb*sign*1.8+ny*15,q.y+ny*rb*sign*1.8-nx*15,1+salt*2,base+ab)
        end
    elseif style==2 then
        for side=-1,1,2 do
            local function offset(t)
                local wave=if cfg.classic==1 then t.d/20 else t.d/16-time*3
                return r*math.sin(wave)*side
            end
            local a,b=offset(p),offset(q)
            local c=if side==1 then shine else base
            beam(p.x+nx*a,p.y+ny*a,q.x+nx*b,q.y+ny*b,nx,ny,ra*0.42,rb*0.42,c+aa,c+ab)
        end
        if hit then star(q.x+nx*r,q.y+ny*r,3+4*salt,shine+ab) end
    elseif style==3 then
        local cell=cfg.cell
        local count=math.clamp(math.ceil(dist/cell),1,18)
        for i=1,count do
            local x,y=p.x+dx*i/count,p.y+dy*i/count
            pixel(x,y,cell,base,ab)
            if rb>=cell then
                pixel(x+nx*cell,y+ny*cell,cell,shine,ab*0.8)
                pixel(x-nx*cell,y-ny*cell,cell,base,ab*0.72)
            end
        end
        if hit then pixel(q.x+nx*rb*2*salt,q.y+ny*rb*2*salt,cell,shine,ab*0.6) end
    elseif style==4 then
        local a,b=math.sin(p.d/41-time*2),math.sin(q.d/41-time*2)
        local col=blend(base,shine,0.5+b*0.5)
        local h1,h2=ra*(2.7+a),rb*(2.7+b)
        surface(p.x,p.y,col+aa,q.x,q.y,col+ab,q.x+nx*h2,q.y+ny*h2,shine,p.x+nx*h1,p.y+ny*h1,shine)
        surface(p.x,p.y,shine+aa,q.x,q.y,shine+ab,q.x-nx*rb,q.y-ny*rb,base,p.x-nx*ra,p.y-ny*ra,base)
        if hit then star(q.x+nx*h2*salt,q.y+ny*h2*salt,3,col+ab) end
    elseif style==5 then
        beam(p.x,p.y,q.x,q.y,nx,ny,ra,rb*(0.53+salt),base+aa,base+ab)
        if hit then
            local spread=rb*(salt*6-3)
            local size=1+salt*5
            quad(q.x+nx*spread,q.y+ny*spread,size,size*0.63,seed,base+ab)
            stroke(q.x,q.y,q.x-dx*2+nx*spread,q.y-dy*2+ny*spread,0.9,shine+ab)
        end
    elseif style==6 then
        beam(p.x,p.y,q.x,q.y,nx,ny,ra,rb,base+aa,shine+ab)
        local top=(2+salt)*rb
        local tilt=math.sin(q.d*0.27-time*11)*rb
        surface(p.x,p.y,base+aa,q.x,q.y,shine+ab,q.x+tilt,q.y-top,base,p.x+tilt,p.y-top*0.7,base)
        if hit then quad(q.x+tilt,q.y-top*(0.75+salt),2,4,tilt,shine+ab) end
    elseif style==7 then
        beam(p.x,p.y,q.x,q.y,nx,ny,ra*0.55,rb*0.55,base+aa,shine+ab)
        if hit then
            local spread=rb*(salt-0.5)*4
            star(q.x+nx*spread,q.y+ny*spread,rb*(0.6+0.3*math.sin(time*5+seed)),shine+ab)
        end
    else
        local function zap(dist)
            return ((math.floor(dist/12)*53)%19/9-1)*r
        end
        local z1,z2=zap(p.d),zap(q.d)
        local ax,ay,bx,by=p.x+nx*z1,p.y+ny*z1,q.x+nx*z2,q.y+ny*z2
        beam(ax,ay,bx,by,nx,ny,ra,rb,shine+aa,shine+ab)
        beam(ax,ay,bx,by,nx,ny,ra*0.64,rb*0.64,base+aa,base+ab)
        if hit then stroke(bx,by,bx-nx*z2*3,by-ny*z2*3,1.3,shine+ab) end
    end
end
weave.on("world.before_players",function()
    sample()
    local rect = weave.world.bounds()
    if #rect<4 then return end
    local count=0
    for _,p in pairs(paths) do if #p>1 then count+=1 end end
    if count==0 then return end
    local quota=math.floor((if cfg.style==3 then 260 else 760)/count)
    for id,path in pairs(paths) do
        if #path<2 then continue end
        local base,shine=unpack(presets[cfg.style])
        if cfg.palette~=1 then
            base=colors[cfg.color]
            if cfg.palette==2 then
                local skin=weave.world.colors(id)
                if skin[1] then base=skin[1]-skin[1]%256 end
            elseif cfg.palette==4 then base=hue(time*0.22+id*0.14) end
            shine=blend(base,0xFFFFFF00,0.55)
        end
        local j=#path
        local stride=math.max(1,math.ceil((j-1)/quota))
        while j>1 do
            local q=path[j]
            j=math.max(1,j-stride)
            local p=path[j]
            if q.x<rect[1]-128 or q.x>rect[3]+128 or q.y<rect[2]-128 or q.y>rect[4]+128 then continue end
            local u=math.max(0,1-(time-p.at)*60/cfg.length)
            local v=math.max(0,1-(time-q.at)*60/cfg.length)
            segment(p,q,cfg.style,base,shine,u,v,cfg.gap)
        end
    end
    paint()
    flush()
end)
