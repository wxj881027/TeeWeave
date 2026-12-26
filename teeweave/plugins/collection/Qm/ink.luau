-- id=qm.ink
-- name=Qm 地图画笔
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=直接在地图背景画路线、擦除整笔或撤销。可用插件私有空间按地图内容自动存取。
-- usage=给绘制、擦除和撤销等动作分别绑定空闲键。双击清空本图，自动保存模式在收笔时保存，也可手动保存和读取。只使用插件私有空间，淡出按本次加载后的时间计算。
-- parameters=笔宽、配色、不透明度 (%)、最小点间距、吸附到格点、擦除半径、保留秒数 (0 永久)、最多线段数、保存方式
-- tags=qm_bg_draw_width
-- permissions=game.input,game.bind
-- required=game.input,game.bind
-- actions=qm.draw|按住绘制,qm.erase|按住擦除,qm.undo|撤销,qm.clear|双击清空本图,qm.ink-save|保存本图,qm.ink-load|读取本图
-- groups=width|笔触,gap|采样和擦除,life|保留和保存

local o = weave.options
local cfg = {
    width = o.slider("width", "笔宽", 5, 1, 50),
    color = o.choice("color", "配色", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    alpha = o.slider("alpha", "不透明度 (%)", 92, 5, 100),
    gap = o.slider("gap", "最小点间距", 4, 1, 24),
    grid = o.choice("grid", "吸附到格点", 1, "关|8|16|32"),
    eraser = o.slider("eraser", "擦除半径", 22, 4, 96),
    life = o.slider("life", "保留秒数 (0 永久)", 0, 0, 600),
    limit = o.slider("limit", "最多线段数", 512, 32, 2048),
    persist = o.choice("persist", "保存方式", 1, "自动|手动|仅内存"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("game.input") then print("等待授权 game.input") return end
if not weave.allowed("game.bind") then print("等待授权 game.bind") return end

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
local colors = {0x76FBE000, 0xFFBC6700, 0xAC91FF00, 0xFF6D9600, 0xAADBFF00, 0xF8F8FF00}
local time = 0
weave.on("frame", function(dt) time += math.max(0, dt) end)
local lines,mapId,last={},nil,nil
local draw,erase,tap,dirty=false,false,0,false
local serial,confirm=0,-10
local function save()
    if not mapId or cfg.persist==3 then return end
    local out={}
    for i,s in ipairs(lines) do
        out[i]=string.format("%d,%d,%d,%d,%d,%d,%d",s[1],s[2],s[3],s[4],s[5],s[6],s[7])
    end
    local data=table.concat(out,"\n")
    if #data>57000 or not weave.storage.write(mapId,data) then
        print("画笔保存失败，私有空间可能已满，已保留内存中的笔迹")
        return
    end
    dirty=false
end
local function load()
    if not mapId or cfg.persist==3 then return end
    local data=weave.storage.read(mapId) or ""
    local restored={}
    local count=0
    for line in string.gmatch(data,"[^\n]+") do
        local x,y,u,v,w,c,n=string.match(line,"^(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+),(%d+),(%d+),(%d+)$")
        if not n or #line>82 then print("地图笔迹格式错误") return end
        x,y,u,v,w,c,n=tonumber(x),tonumber(y),tonumber(u),tonumber(v),tonumber(w),tonumber(c),tonumber(n)
        if math.max(math.abs(x),math.abs(y),math.abs(u),math.abs(v))>8000000 or w<1 or w>50
            or c<1 or c>#colors or n<1 or n>1000000000 or #restored>=2048 then print("地图笔迹越界") return end
        count=math.max(count,n)
        table.insert(restored,{x,y,u,v,w,c,n,time})
    end
    lines,serial,last,dirty=restored,count,nil,false
    if #lines>0 then print("已恢复地图笔迹",#lines) end
end
local function finish()
    draw,erase,tap,last=false,false,0,nil
    if dirty and cfg.persist==1 then save() end
end
local function reset()
    finish()
    table.clear(lines)
    serial,confirm,mapId,dirty=0,-10,nil,false
end
weave.on("session.reset",reset)
weave.on("game.map_ready",function()
    reset()
    local key=weave.map.fingerprint()
    if #key==64 and string.match(key,"^%x+$") then mapId=key end
    if cfg.persist==1 then load() end
end)
weave.on("control.lost",finish)
weave.on("game.binding_lost",finish)
local function remove(id)
    local n=0
    for _,s in ipairs(lines) do
        if s[7]~=id then n+=1 lines[n]=s end
    end
    for i=#lines,n+1,-1 do lines[i]=nil end
    dirty=true
end
weave.on("game.binding",function(key,down)
    if key=="qm.draw" or key=="qm.erase" then
        if down then
            finish()
            draw,erase=key=="qm.draw",key=="qm.erase"
            if draw then serial+=1 end
            tap=if draw then 1 else 2
        elseif draw and key=="qm.draw" or erase and key=="qm.erase" then
            if tap~=0 then draw,erase=false,false else finish() end
        end
    elseif down and key=="qm.undo" and lines[1] then
        remove(lines[#lines][7])
        finish()
    elseif down and key=="qm.clear" then
        if time-confirm<=1.5 then
            table.clear(lines)
            dirty,confirm=true,-10
            finish()
        else confirm=time print("1.5 秒内再按一次清空本图笔迹") end
    elseif down and key=="qm.ink-save" then save()
    elseif down and key=="qm.ink-load" then finish() load() end
end)
local function update()
    if not draw and not erase and tap==0 then return end
    local p=weave.game.cursor_world()
    if not p[1] or math.max(math.abs(p[1]),math.abs(p[2]))>8000000 then finish() return end
    local unit=if cfg.grid==1 then 1 else 2^(cfg.grid+1)
    local x,y=math.round(p[1]/unit)*unit,math.round(p[2]/unit)*unit
    local useEraser=erase or tap==2
    tap=0
    if useEraser then
        for i=#lines,1,-1 do
            local s=lines[i]
            local dx,dy=s[3]-s[1],s[4]-s[2]
            local t=math.clamp(((x-s[1])*dx+(y-s[2])*dy)/math.max(1,dx*dx+dy*dy),0,1)
            if (x-s[1]-t*dx)^2+(y-s[2]-t*dy)^2<=(cfg.eraser+s[5]/2)^2 then
                remove(s[7])
                break
            end
        end
    else
        local ax,ay=x,y
        if last then
            ax,ay=last[3],last[4]
            local dist=(ax-x)^2+(ay-y)^2
            if dist<cfg.gap^2 then return end
            if dist>640^2 then ax,ay=x,y serial+=1 end
        end
        while #lines>=cfg.limit do table.remove(lines,1) end
        last={ax,ay,x,y,cfg.width,cfg.color,serial,time}
        table.insert(lines,last)
        dirty=true
    end
    if not draw and not erase then finish() end
end
weave.on("world.after_background",function()
    update()
    local bounds=weave.world.bounds()
    if not bounds[1] then return end
    local n=0
    for _,s in ipairs(lines) do
        if cfg.life>0 and time-s[8]>=cfg.life then dirty=true continue end
        n+=1
        lines[n]=s
        if math.max(s[1],s[3])<bounds[1]-50 or math.min(s[1],s[3])>bounds[3]+50 or
            math.max(s[2],s[4])<bounds[2]-50 or math.min(s[2],s[4])>bounds[4]+50 then continue end
        local c=colors[s[6]]+math.floor(cfg.alpha*2.55)
        stroke(s[1],s[2],s[3],s[4],s[5],c)
        quad(s[3],s[4],s[5],s[5],0,c)
    end
    for i=#lines,n+1,-1 do lines[i]=nil end
    flush()
end)
