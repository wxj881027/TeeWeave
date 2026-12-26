-- id=qm.recorder
-- name=Qm 练习录制与双人幽灵
-- version=1.1.0
-- default=0
-- category=练习与保护
-- description=按键录制本体和分身的位置、武器、钩线与冻结，暂停后可续录，保存后在同一地图用半透明角色回看。
-- usage=绑定开始、停止和开关回看等动作。录制满一秒后可保存。来自本地练习时需在 Qm 本地练习中开启轨迹共享，并授权读取轨迹。游戏快照可独立录制。跟随镜头需另授权。私有空间只留最后一条约 60 KB 的录制，满时暂停。换图或停用丢弃未保存内容。幽灵沿用当前皮肤，朝向按速度估计，不写 DDNet 的 ghost 或 demo。
-- parameters=位置来源、录制对象、采样频率上限、播放模式、播放速度 (%)、尾线秒数、保留武器、保留钩线、回看镜头、幽灵大小、不透明度 (%)、本体、分身
-- tags=fast_practice_recording.cpp
-- permissions=game.bind,practice.observe,camera.control
-- required=game.bind
-- actions=qm.rec|开始或继续录制,qm.rec-pause|暂停录制或回看,qm.rec-stop|停止并保存,qm.ghost|开关回看,qm.rewind|回到开头,qm.rec-discard|丢弃暂停的录制
-- groups=source|录制,mode|回看,size|幽灵外观
-- needs=focus|camera.control

local o = weave.options
local cfg = {
    source = o.choice("source", "位置来源", 1, "本地练习|游戏快照"),
    track = o.choice("track", "录制对象", 1, "本体和分身|只本体|只分身"),
    rate = o.choice("rate", "采样频率上限", 1, "10 Hz|25 Hz|50 Hz"),
    mode = o.choice("mode", "播放模式", 1, "单次|循环|停在终点"),
    pace = o.slider("pace", "播放速度 (%)", 100, 10, 300),
    trail = o.slider("trail", "尾线秒数", 2, 0, 10),
    weapon = o.choice("weapon", "保留武器", 1, "开|关"),
    hooks = o.choice("hooks", "保留钩线", 1, "开|关"),
    focus = o.choice("focus", "回看镜头", 1, "原位|跟随本体|跟随分身|两人居中"),
    size = o.slider("size", "幽灵大小", 59, 24, 100),
    alpha = o.slider("alpha", "不透明度 (%)", 48, 8, 98),
    color = o.choice("color", "本体", 1, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
    other = o.choice("other", "分身", 4, "薄荷|琥珀|薰衣草|蔷薇|冰蓝|雪白"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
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
local rec,play,loading
local function reset()
    rec,play,loading=nil,nil,nil
end
weave.on("session.reset",reset)
weave.on("game.map_ready",reset)

-- 使用可打印字符保存。每个数位六位，角色位置量化到半个世界单位，钩端相对角色保存。
local function pair(v) return string.char(33+math.floor(v/64)%64,33+v%64) end
local function position(v)
    local n=math.clamp(math.round(v*2)+8388608,0,16777215)
    return pair(math.floor(n/4096))..pair(n%4096)
end
local function encode(x,y,vx,vy,weapon,hook,hx,hy,frozen)
    local flags=math.clamp(weapon,0,5)+(if frozen then 8 else 0)
    local line=""
    if hook>0 and math.abs(hx-x)<2047 and math.abs(hy-y)<2047 then
        flags+=16
        line=pair(math.round(hx-x)+2048)..pair(math.round(hy-y)+2048)
    end
    local angle=math.atan2(vy,vx)
    return position(x)..position(y)..string.char(33+math.round(angle*32/math.pi)%64,33+flags)..line
end
local function takePoint()
    local r=rec
    local c=weave.world.clock()
    if not c[6] or c[7]==1 then return end
    local tick,serial,sample
    if r.source==1 then
        sample=weave.practice.track()
        serial,tick=sample[1],sample[2]
    else
        serial,tick=c[6],c[1]
    end
    if not tick then r.cut=true return end
    local stride=math.max(1,math.ceil(c[2]/r.hz))
    local delta=if r.tick then tick-r.tick else 0
    local cut=r.cut or serial~=r.serial or delta<0 or delta>math.max(12,stride*2)
    if not cut and delta<stride then return end
    local mark,a,b=0,"",""
    local function add(conn,chunk)
        if r.track==2 and conn==1 or r.track==3 and conn==0 then return end
        if conn==0 then mark+=1 a=chunk else mark+=2 b=chunk end
    end
    if sample then
        for i=3,#sample,11 do
            add(sample[i],encode(sample[i+2],sample[i+3],sample[i+4],sample[i+5],sample[i+6],sample[i+7],
                sample[i+8],sample[i+9],sample[i+10]~=0))
        end
    else
        for conn=0,1 do
            local id=c[4+conn]
            if id<0 then continue end
            local row=weave.world.actor(id)
            if row[1] then
                add(conn,encode(row[2],row[3],row[4],row[5],row[8],row[11],row[12],row[13],
                    row[16]==-1 or row[16]>tick or bit32.band(row[17],3)~=0))
            end
        end
    end
    if mark==0 then r.cut=true return end
    if cut then delta=if r.tick then stride else 0 end
    delta=math.clamp(delta,0,63)
    local row=string.char(33+mark+(if cut then 4 else 0),33+delta)..a..b
    if r.bytes+#row>60000 then
        r.paused=true
        print("录制空间已满，请停止保存")
        return
    end
    table.insert(r.rows,row)
    r.tick,r.serial,r.cut=tick,serial,false
    r.bytes+=#row
    r.ticks+=delta
    if not r.ready and r.ticks>=r.tps then r.ready=true print("录制已满一秒") end
end

local function start()
    if rec then
        if rec.paused then rec.paused=false rec.cut=true print("继续录制") end
        return
    end
    local c=weave.world.clock()
    local map=weave.map.fingerprint()
    if not c[6] or c[7]==1 or #map~=64 then return end
    if cfg.source==1 and (not weave.allowed("practice.observe") or #weave.practice.track()==0) then
        print("请授权 practice.observe，并在本地练习中开启轨迹共享")
        return
    end
    play,loading=nil,nil
    local head="TR1"..map..pair(c[2])
    rec={rows={head},bytes=#head,tps=c[2],ticks=0,source=cfg.source,track=cfg.track,
        hz=({10,25,50})[cfg.rate],cut=true,elapsed=0}
    takePoint()
    print("已开始轨迹录制")
end
local function stop()
    if not rec then return end
    rec.paused=true
    if not rec.ready then print("不足一秒，已暂停，仍可续录") return end
    if not weave.storage.write("last",table.concat(rec.rows)) then
        print("保存失败，保留本次录制，可重试")
        return
    end
    print("已保存轨迹",#rec.rows-1,rec.ticks)
    rec=nil
end

-- 每帧只解析有限数量的记录，遇到损坏或不同地图的文件就拒绝回看。
local function decode(r)
    local function digit()
        local ch=string.byte(r.data,r.pos)
        assert(ch and ch>=33 and ch<=96)
        r.pos+=1
        return ch-33
    end
    local function number()
        local n=digit()
        return n*64+digit()
    end
    local function world()
        local high=number()
        return (high*4096+number()-8388608)*0.5
    end
    local function actor()
        local x,y=world(),world()
        local angle=digit()*math.pi/32
        local flags=digit()
        assert(flags<32 and flags%8<6)
        local a={x=x,y=y,dx=math.cos(angle),dy=math.sin(angle),weapon=flags%8,frozen=bit32.band(flags,8)~=0}
        if flags>=16 then
            local dx=number()-2048
            local dy=number()-2048
            a.hx,a.hy=x+dx,y+dy
        end
        return a
    end
    if not r.tps then
        r.tps=number()
        assert(r.tps>0 and r.tps<1001)
    end
    for n=1,96 do
        if r.pos>#r.data then
            assert(#r.rows>1 and r.total>=r.tps)
            play={rows=r.rows,tps=r.tps,length=r.total,i=1,t=0}
            loading=nil
            print("轨迹回看开始",#r.rows,r.total)
            return
        end
        local flags=digit()
        local delta=digit()
        assert(flags<8 and flags%4~=0 and (#r.rows==0 and delta==0 or #r.rows>0 and delta>0))
        r.total+=delta
        local row={time=r.total,cut=flags>=4}
        if flags%2==1 then row[1]=actor() end
        if bit32.band(flags,2)~=0 then row[2]=actor() end
        table.insert(r.rows,row)
    end
end
local function view()
    if play or loading then play=nil loading=nil print("已退出轨迹回看") return end
    if rec then print("请先停止录制") return end
    local f=weave.storage.read("last")
    local id=weave.map.fingerprint()
    if not f or #id~=64 or #f>60000 or string.sub(f,1,67)~="TR1"..id then
        print("没有当前地图的已保存轨迹")
        return
    end
    loading={data=f,rows={},pos=68,total=0}
end
weave.on("game.binding",function(key,down)
    if not down then return end
    if key=="qm.rec" then start()
    elseif key=="qm.rec-pause" then
        if rec then rec.paused=true print("轨迹录制暂停")
        elseif play then play.paused=not play.paused end
    elseif key=="qm.rec-stop" then stop()
    elseif key=="qm.ghost" then view()
    elseif key=="qm.rewind" and play then play.t,play.i=0,1 play.paused=false
    elseif key=="qm.rec-discard" and rec and rec.paused then
        rec=nil
        print("已放弃本次录制")
    end
end)
weave.on("frame",function(dt)
    if rec and not rec.paused then
        rec.elapsed+=math.max(0,dt)
        if rec.elapsed>=0.01 then rec.elapsed%=0.01 takePoint() end
    end
    if loading then
        if not pcall(decode,loading) then loading,play=nil,nil print("轨迹损坏，无法回看") end
    elseif play and not play.paused then
        play.t+=math.max(0,dt)*play.tps*cfg.pace/100
        if play.t>=play.length then
            if cfg.mode==1 then play=nil return end
            if cfg.mode==2 then play.t%=play.length play.i=1
            else play.t=play.length play.paused=true end
        end
        while play.i<#play.rows and play.rows[play.i+1].time<=play.t do play.i+=1 end
    end
end)
local function close(a,b)
    return (b.x-a.x)^2+(b.y-a.y)^2<144^2
end
local function pose(k)
    local p=play
    local u,v=p.rows[p.i],p.rows[p.i+1]
    local a=u[k]
    if not a then return nil end
    local x,y=a.x,a.y
    if v and v[k] and not v.cut and close(a,v[k]) then
        local t=(p.t-u.time)/(v.time-u.time)
        x+=(v[k].x-x)*t
        y+=(v[k].y-y)*t
    end
    return x,y,a
end
if weave.allowed("camera.control") then
    weave.on("camera.update",function()
        if not play or cfg.focus==1 then return end
        local ax,ay=pose(if cfg.focus==3 then 2 else 1)
        if cfg.focus==4 then
            local bx,by=pose(2)
            if not ax then ax,ay=bx,by
            elseif bx then ax,ay=(ax+bx)*0.5,(ay+by)*0.5 end
        end
        if ax then weave.camera.center(ax,ay) end
    end)
end
weave.on("world.after_foreground",function()
    if not play then return end
    local c=weave.world.clock()
    for k=1,2 do
        local x,y,a=pose(k)
        if not a then continue end
        local rgb=colors[if k==1 then cfg.color else cfg.other]
        local alpha=cfg.alpha/100
        local col=rgb+math.floor(alpha*255)
        local tail=cfg.trail*play.tps
        if tail>0 then
            local px,py=x,y
            for i=play.i,math.max(1,play.i-512),-1 do
                local row=play.rows[i]
                local b=row[k]
                local elapsed=play.t-row.time
                if elapsed>tail or not b or (px-b.x)^2+(py-b.y)^2>144^2 then break end
                stroke(px,py,b.x,b.y,2.3,rgb+math.floor(alpha*255*(1-elapsed/tail)))
                if row.cut then break end
                px,py=b.x,b.y
            end
        end
        if cfg.hooks==1 and a.hx then stroke(x,y,a.hx,a.hy,2,col) end
        ring(x,y,cfg.size*0.34,1.6,col,24)
        local id=c[3+k]
        if id and id>=0 then
            weave.draw.tee(id,x,y,cfg.size,a.dx,a.dy,if a.frozen then 1 else 0,alpha)
        else
            quad(x,y,cfg.size*0.28,cfg.size*0.28,0.785,col)
        end
        if cfg.weapon==1 then
            weave.draw.icon(0,a.weapon,x+a.dx*17,y+a.dy*17,cfg.size*0.51,cfg.size*0.26,
                math.atan2(a.dy,a.dx),0xFFFFFF00+math.floor(alpha*255))
        end
    end
    flush()
end)
