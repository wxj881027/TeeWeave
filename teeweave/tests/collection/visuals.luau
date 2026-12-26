local function draw(f,phase)
    table.clear(f.geometry)
    f.emit(phase or "world.after_foreground")
    return f.geometry
end

do
    local f = scenario("Qm/dummy-link",{style=1})
    assert(#draw(f,"world.before_players")==0)
    f.clock[5]=12
    f.snaps = {[1]={99,12,4,10,0,0,0,1,0,0,0,12,192,64,0,0,1,0,0,0}}
    local g = draw(f,"world.before_players")
    assert(#g==6 and g[1]==128 and g[2]==64 and g[5]==0)
    f.change("style",4)
    assert(#draw(f,"world.before_players")>60)
    f.add(12,64,64)
    assert(#draw(f,"world.before_players")==0)
    f.clock[5]=-1
    assert(#draw(f,"world.before_players")==0)
end

do
    local f = scenario("Qm/zones",{tune_form=2})
    f.bounds={0,0,400,240}
    f.zones[3]={[2]={[2]=1,[3]=1,[4]=2}}
    local g = draw(f,"world.after_background")
    assert(#g==10*6) -- 同一区域邻接边不应重复画出来
    local tint=g[6]
    assert(g[#g]~=tint)
    f.change("tune_zone",1)
    assert(#draw(f,"world.after_background")==6*6)
    f.change("tune_form",3)
    g=draw(f,"world.after_background")
    assert(#g==12 and g[3]==32 and g[4]==32 and g[6]==g[12])
    f.emit("session.reset")
    assert(next(f.cache)==nil)
    f.denyCache=true
    assert(#draw(f,"world.after_background")==12)
    f.emit("game.map_ready",160,96)
    f.zones={}
    assert(#draw(f,"world.after_background")==0)
end

do
    local f = scenario("Arghena/reveal",{duration=500,delay=100})
    f.zones[0]={[2]={[2]=1,[9]=3,[19]=9}}
    assert(#draw(f,"world.before_players")==0)
    f.emit("frame",0.12)
    assert(#draw(f,"world.before_players")>0)
    f.emit("frame",0.6)
    assert(#draw(f,"world.before_players")==0)
end

do
    local f = scenario("Qm/geometry", {body_on=2,area_on=2})
    f.me[8]=0
    assert(#draw(f)==0)
    f.me[8]=1
    f.trace=function(x,y,a,b)
        if a>=113 then return {1,113,64,112,64,0,-1,0} end
        return {0,a,b,a,b,0,1,0}
    end
    local g=draw(f)
    assert(#g>6 and g[1]==99 and math.abs(g[3]-28.35)<0.01)
    f.change("line_gun",2)
    assert(#draw(f)==0)
    f.me[8]=4
    local calls=0
    f.trace=function(x,y,a,b,kind)
        assert(kind==2)
        calls+=1
        return {26,113,64,112,64,5,-1,0}
    end
    assert(#draw(f)>0 and calls==1)
end

do
    local f = scenario("Arghena/duo-path")
    f.me[8]=0
    f.clock[5]=3
    local d = f.add(3,300,400)
    d[8],d[6]=3,math.pi
    local g=draw(f)
    assert(#g>60 and g[1]<279)
    f.change("scope",1)
    assert(#draw(f)==0)
    f.objects[2]={3,300,64,1,0,95,3,7,1,0,7,1000}
    assert(#draw(f)==0)
    f.change("fired",2)
    assert(#draw(f)>0)
end

do
    local f = scenario("Arghena/accessory",{shape=1,segments=10,glow=1})
    f.emit("frame",0.03)
    local g=draw(f,"world.before_players")
    assert(#g==11*6)
    -- 沿尾巴轴向平移时会被固定节长拉紧，垂直于尾巴方向时应有随动延迟。
    local endY=g[#g-4]
    f.me[3]+=8
    f.emit("frame",0.012)
    g=draw(f,"world.before_players")
    assert(g[#g-4]<endY+4, tostring(g[#g-4]-endY))
    f.me[2]+=800
    f.emit("frame",0.025)
    g=draw(f,"world.before_players")
    assert(math.abs(g[#g-5]-f.me[2])<115)
    f.change("shape",2)
    assert(#draw(f,"world.before_players")==22*6)
    f.me[16]=150
    g=draw(f,"world.before_players")
    assert(bit32.band(g[6],0xffffff00)==0x9ADDFF00)
end

do
    local f = scenario("Qm/focus",nil,{["sound.filter"]=true})
    f.emit("render.filters")
    assert(#f.actions==6)
    f.change("jump",2)
    f.emit("render.filters")
    assert(#f.actions==11)
    f.change("death_sound",1)
    f.emit("sound.filters")
    assert(not f.calls.mute)
    f = scenario("Qm/focus",{jump_sound=1},{["render.filter"]=true})
    f.emit("render.filters")
    f.emit("sound.filters")
    assert(#f.actions==1 and f.calls.mute[1]=="jump")
end

do
    local f = scenario("Best/optimizer",{mode=2,fps=120,delay=500})
    for _=1,25 do f.emit("frame",1/300) end
    f.emit("render.filters")
    assert(not f.calls.hide)
    for _=1,40 do f.emit("frame",1/40) end
    f.emit("render.filters")
    assert(#f.actions==2)
    table.clear(f.actions)
    for _=1,500 do f.emit("frame",1/400) end
    f.emit("render.filters")
    assert(#f.actions==0)
end

do
    local denied = {}
    local f = scenario("Qm/practice",nil,denied)
    local queried = 0
    f.weave.practice.active=function() queried+=1 return false end
    f.emit("game.binding","arghena.right",true)
    f.emit("game.binding","qm.practice",false)
    denied["game.practice"]=true
    f.emit("game.binding","qm.practice",true)
    assert(queried==0)
    denied["game.practice"]=false
    f.emit("game.binding","qm.practice",true)
    assert(queried==1 and f.calls.practice_begin[1]==false)
end

do
    local f=scenario("Qm/skins",{random=2,scope=3,source=2,delay=1000,second=0})
    f.clock[5]=1
    f.add(1,250,30)
    f.emit("options.text","main","default|bluekitty")
    f.emit("options.text","dummy","limekitty")
    f.tick(100)
    f.emit("render.players")
    local function skins()
        local chosen={}
        for _,a in ipairs(f.actions) do
            if a[1]=="local_skin" then chosen[a[2]]=a[3] end
        end
        return chosen
    end
    assert(skins()[5]=="default" and skins()[1]=="limekitty")
    table.clear(f.actions)
    f.emit("frame",1.01)
    f.tick(150)
    f.emit("render.players")
    assert(skins()[5]=="bluekitty" and skins()[1]=="limekitty")
    table.clear(f.actions)
    f.clock[5]=-1
    f.tick(151)
    f.emit("render.players")
    assert(skins()[1]==nil)
    local no=scenario("Qm/skins",{source=2},{["assets.skin"]=true})
    no.emit("options.text","main","bluekitty")
    no.tick(100)
    no.emit("render.players")
    assert(not no.calls.local_skin)
end

do
    local f=scenario("Qm/skin-transition",{mode=2})
    f.skins={[5]="kitty"}
    f.tick(100)
    f.emit("render.players")
    assert(not f.calls.set)
    f.skins[5]="default"
    f.tick(102)
    f.emit("render.players")
    assert(f.calls.set[2]=="opacity" and f.calls.set[3]<0.5)
    f.emit("frame",1)
    table.clear(f.calls)
    f.emit("render.players")
    assert(not f.calls.set)
end

-- 描边、渐变和表情来自各自的授权；未授权的脚本不会提交外观请求。
do
    local f=scenario("Qm/appearance")
    f.emit("render.players")
    assert(f.calls.outline[1]==5 and f.calls.outline[2]==f.calls.outline[3] and f.calls.outline[5]==2.5)
    f.change("edge_width",42)
    f.emit("render.players")
    assert(f.calls.outline[5]==4.2)
    local off=scenario("Qm/appearance",nil,{["render.style"]=true})
    off.emit("render.players")
    assert(not off.calls.outline)
end

do
    local f=scenario("Fusion/gradient")
    f.emit("render.players")
    assert(f.calls.gradient[2]~=f.calls.gradient[3] and f.calls.set[2]=="feet")
    table.clear(f.calls)
    f.change("strength",0)
    f.emit("render.players")
    assert(not next(f.calls))
end

do
    local f=scenario("Arghena/animation",{eyes_duration=200,eyes_close=40,eyes_stay=20})
    f.emit("render.players")
    assert(not f.calls.set)
    f.expression=2
    f.emit("render.players")
    f.emit("frame",0.09)
    f.emit("render.players")
    assert(f.calls.set[2]=="eyes" and f.calls.set[3]<0.1)
    f.emit("frame",0.08)
    f.emit("render.players")
    assert(f.calls.set[3]>0.59 and f.actions[#f.actions-1][4]==2)
    f.emit("game.death",5)
    table.clear(f.calls)
    f.expression=0
    f.emit("render.players")
    assert(not f.calls.set)
end

do
    local f=scenario("Fusion/tile-entry")
    f.zones[0]={[1]={[1]=1,[3]=9}}
    f.bounds={0,0,63,63}
    f.emit("world.after_background")
    f.emit("frame",0.15)
    f.emit("world.after_background")
    assert(#f.geometry>0 and f.geometry[1]==48)
    table.clear(f.geometry)
    f.emit("frame",1)
    f.emit("world.after_background")
    assert(#f.geometry==0)
    f.bounds={8,0,127,63}
    f.emit("world.after_background")
    table.clear(f.geometry)
    f.emit("frame",0.15)
    f.emit("world.after_background")
    assert(#f.geometry>0 and f.geometry[1]==112)
    table.clear(f.geometry)
    f.bounds={-10000,-10000,10000,10000}
    f.emit("world.after_background")
    assert(#f.geometry==0)
end

-- 同向连续加速格合并为一根逆向箭头。入口速度和方向会改变可穿越性。
do
    local f=scenario("Qm/reverse",{mark=2})
    f.zones[1]={[2]={[2]=29*16777216,[3]=29*16777216}}
    f.boost=function(x,y)
        if y==80 and (x==80 or x==112) then return {1,0,5,20,29} end
        return {}
    end
    f.me[2],f.me[3]=160,80
    local function arrow(t,vx)
        table.clear(f.geometry)
        f.me[4]=vx
        f.tick(t)
        f.emit("world.after_foreground")
        assert(#f.geometry==18 and f.geometry[3]>=56)
        return bit32.rshift(f.geometry[6],8)
    end
    assert(arrow(100,-2)==0xFF5269)
    assert(arrow(103,-36)==0x5AFFAB)
    assert(arrow(106,8)==0xCDDCE8)
    f.emit("session.reset")
    table.clear(f.geometry)
    f.emit("world.after_foreground")
    assert(#f.geometry==0)
end

do
    local f = scenario("Best/tilt",{strength=6,speed=10})
    local function update(v,spec)
        f.calls.roll = nil
        f.me[4] = v
        f.emit("camera.update",64,64,1,spec,0.1)
        return f.calls.roll and f.calls.roll[1] or 0
    end
    assert(update(0,false)==0)
    local right = update(30,false)
    assert(right>0 and right<=math.rad(6))
    assert(update(0,false)<right)
    assert(update(-30,false)<0)
    assert(update(30,true)==0)
    f.change("direction",2)
    assert(update(30,false)<0)
    f.emit("session.reset")
    assert(update(0,false)==0)
end
do
    local f=scenario("Best/shatter",{scope=3,limit=3,life=500})
    f.objects[4]={4,128,128,8}
    f.tick(101)
    f.emit("world.after_players")
    assert(not f.calls.skin_mesh)
    f.objects[4]={4,128,128,5}
    f.tick(102)
    f.tick(102)
    f.emit("world.after_players")
    assert(#f.actions==4 and f.actions[1][3]==2 and f.actions[3][3]==0)
    local vertices=f.actions[3][5]
    assert(#vertices==11*16 and #f.calls.skin_mesh[4]==2*16)
    assert(vertices[7]==0 and vertices[8]==0 and vertices[11]>0)
    f.emit("frame",0.02)
    f.emit("world.after_players")
    assert(f.actions[7][5][1]~=vertices[1])
    f.calls.skin_mesh=nil
    f.emit("frame",0.5)
    f.emit("world.after_players")
    assert(not f.calls.skin_mesh)
    f.tick(103)
    f.emit("session.reset")
    f.emit("world.after_players")
    assert(not f.calls.skin_mesh)
end
do
    for style=1,8 do
        local f=scenario("Qm/stylized-trail",{style=style,gap=6})
        local function render(x)
            table.clear(f.vertices)
            table.clear(f.geometry)
            f.me[2]=x
            f.emit("frame",0.021)
            f.emit("world.before_players")
            return #f.vertices+#f.geometry
        end
        assert(render(24)==0)
        assert(render(45)>0)
        if style==3 then
            assert(#f.geometry>0 and #f.vertices==0)
        else
            assert(#f.vertices>0)
        end
        assert(render(670)==0)
        assert(render(685)>0)
        f.emit("game.death",5,8,2)
        assert(render(690)==0)
        assert(render(708)>0)
        f.emit("session.reset")
        assert(render(722)==0)
    end
end

do
    for _,denied in ipairs({true,false}) do
        local f=scenario("Qm/pet",{skin=2},{["assets.skin"]=denied})
        f.emit("frame",0.016)
        f.emit("world.after_players")
        if denied then
            assert(f.calls.tee[1]==5 and f.calls.local_tee==nil)
        else
            assert(f.calls.local_tee[1]=="twinbop" and not f.calls.tee)
            f.emit("options.text","skin","bluekitty")
            f.missingSkin=true
            f.emit("world.after_players")
            assert(f.calls.local_tee[1]=="bluekitty" and f.calls.tee[1]==5)
        end
        table.clear(f.calls)
        f.emit("session.reset")
        f.emit("world.after_players")
        assert(not next(f.calls))
    end
end

do
    local f=scenario("Qm/pause-fade")
    f.paused={8,60,48}
    f.zones[1]={[1]={[2]=12+5*256}}
    f.emit("render.players")
    assert(f.calls.set[1]==8 and f.calls.set[2]=="paused_opacity" and f.calls.set[3]==0.4)
    f.calls.set=nil
    f.change("sample",2)
    f.emit("render.players")
    assert(not f.calls.set)
    f.zones[0]={[1]={[1]=2*256}}
    f.emit("render.players")
    assert(f.calls.set)
end
do
    local f=scenario("Qm/practice")
    f.emit("render.players")
    assert(not f.calls.set)
    f.practicing=true
    f.emit("render.players")
    assert(f.calls.set[2]=="opacity" and f.calls.set[3]==0.28)
    f.calls.set=nil
    f.practicing=false
    f.emit("render.players")
    assert(not f.calls.set)
end
do
    local f=scenario("Qm/guest-skins")
    f.add(4)
    f.add(7)
    f.add(8)
    f.clock[5]=4
    f.contacts={7,1,0,0,0, 8,0,0,0,0}
    f.emit("render.players")
    assert(#f.actions==1 and f.calls.local_skin[1]==8 and f.calls.local_skin[2]=="default")
end

do
    local f=scenario("Qm/moving",{edge=0})
    f.info={120,80,1,3}
    f.mapGroups={[0]={0,3,0,0,100,100,1,4,2,8,16}}
    f.mapLayers={[0]={3,0,1,0,0,-1},[1]={3,0,1,0,0,-1},[2]={3,0,1,0,0,0}}
    f.layerNames={[0]="QFr",[1]="QHook",[2]="Decor"}
    f.images={[0]="BlackWater"}
    local q={0,0,255,24,0,255,24,24,255,0,24,255,0,-1}
    f.quads={[0]=q,[1]=q,[2]=q}
    f.emit("game.map_ready")
    local function phase(evt)
        table.clear(f.vertices)
        f.emit(evt)
        return #f.vertices
    end
    assert(phase("world.after_background")==0)
    f.overlay=100
    assert(phase("world.after_background")==12)
    for i=1,12,3 do
        local x,y=f.vertices[i],f.vertices[i+1]
        assert(x>=4 and x<=12 and y>=2 and y<=18)
        assert(bit32.rshift(f.vertices[i+2],8)==0x2489FF)
    end
    assert(phase("world.after_foreground")==12 and bit32.rshift(f.vertices[3],8)==0xC9CDD9)
    f.change("water",3)
    assert(phase("world.after_background")==24)
    q[13]=-1
    f.change("only",2)
    assert(phase("world.after_background")==0 and phase("world.after_foreground")==0)
end

do
    local f=scenario("Arghena/animation")
    f.clock[5]=3
    f.add(3)[6]=math.pi
    f.add(8)[6]=math.pi
    f.emit("render.players")
    assert(#f.actions==1 and f.calls.set[1]==3 and f.calls.set[2]=="flip_body" and f.calls.set[3]==1)
    f.change("mirror_dummy",2)
    f.controls={0,0,0,0,-10,15}
    f.emit("render.players")
    assert(#f.actions==2 and f.calls.set[1]==5)
end
do
    local f=scenario("Arghena/instant-skin")
    f.previewSkin={[0]=true}
    f.emit("render.players")
    f.emit("world.after_players")
    local count=#f.geometry
    assert(count>0)
    table.clear(f.geometry)
    f.emit("render.players")
    f.emit("world.after_players")
    assert(#f.geometry==count)
    f.emit("frame",2)
    table.clear(f.geometry)
    f.emit("world.after_players")
    assert(#f.geometry==0)
end

do
    local f=scenario("Qm/aspect")
    f.emit("camera.update",0,0,1,false,0.01)
    assert(f.calls.aspect[1]==4/3 and not f.calls.aspect[2])
    f.change("mode",7)
    f.change("cursor",2)
    f.change("numerator",21)
    f.emit("camera.update",0,0,1,false,0.01)
    assert(f.calls.aspect[1]==21/9 and f.calls.aspect[2])
    table.clear(f.calls)
    f.change("spec",2)
    f.emit("camera.update",0,0,1,true,0.01)
    assert(not f.calls.aspect)
end

do
    local f = scenario("Best/quiet",{other_hammer=2,other_airjump=2})
    f.emit("sound.filters")
    assert(#f.actions == 1 and f.calls.mute[1] == "other_hook")
    local g = scenario("Rushie/gun-volume")
    g.emit("sound.filters")
    assert(#g.actions == 1 and g.calls.gain[1] == "gun" and g.calls.gain[2] == 0.5)
    g.change("gun",100)
    g.emit("sound.filters")
    assert(#g.actions == 1)
    local m = scenario("Qm/focus",{gun=2,map=1})
    m.emit("sound.filters")
    assert(#m.actions == 1 and m.calls.mute[1]=="map")
end

do
    local f = scenario("Qm/hook-guide",{when=4,highlight=3})
    f.emit("world.after_foreground")
    assert(#f.geometry==0)
    f.hookLine={[0]=true}
    f.emit("options.text","pressed","miss=1278FF|tip=000000")
    f.emit("world.after_foreground")
    assert(math.floor(f.geometry[6]/256)==0x1278FF)
    assert(math.floor(f.geometry[12]/256)==0)
    f.emit("options.text","pressed","miss=001122|bad=FFFFFF")
    table.clear(f.geometry)
    f.emit("world.after_foreground")
    assert(math.floor(f.geometry[6]/256)==0x1278FF)
    local blind = scenario("Qm/hook-guide",{}, {["game.input"]=true})
    blind.hookLine={[0]=true}
    blind.emit("world.after_foreground")
    assert(math.floor(blind.geometry[6]/256)==0xFF4968)
end

do
    local function draw(f,x)
        f.pointer={x,64}
        f.emit("frame",.02)
        f.emit("world.after_names")
    end
    local f = scenario("Best/cursor")
    draw(f,110)
    f.me[2]+=10
    draw(f,120)
    assert(not f.calls.icon)
    draw(f,150)
    assert(f.calls.icon[1]==2 and f.calls.icon[3]==120)
    f.emit("control.lost")
    table.clear(f.actions)
    draw(f,235)
    assert(#f.actions==0)

    f=scenario("Arghena/cursor-trail",{mode=2,distance=40,relative=2})
    draw(f,100)
    draw(f,175)
    assert(#f.vertices==12 and f.vertices[1]==175 and f.vertices[4]==135)
    f.emit("session.reset")
    table.clear(f.vertices)
    draw(f,205)
    assert(#f.vertices==0)
end

do
    local f=scenario("Best/fps-fog",{players=2,items=2,particles=2,tiles=1})
    f.emit("render.filters")
    assert(#f.actions==1 and f.calls.range[1]=="tiles" and f.calls.range[2]==1 and f.calls.range[3]==.7)
    f.change("mode",1)
    f.change("radius",12)
    f.change("outline",1)
    f.emit("render.filters")
    assert(f.calls.range[2]==0 and f.calls.range[3]==384)
    f.emit("world.after_foreground")
    assert(#f.geometry==24 and f.geometry[2]==0 and math.abs(f.geometry[3]-768)<1)
end

do
    local f = scenario("Tater/look", {cycle_on = 1, cycle_tee = 1, feet_on = 1, tiny_on = 1})
    f.me[8], f.me[16] = 3, 180
    f.emit("render.players")
    local fields = {}
    for _, call in ipairs(f.actions) do
        assert(not fields[call[3]], "每个角色的同一属性只能写入一次")
        fields[call[3]] = call[4]
    end
    assert(fields.sprite == 5 and fields.feet == 0xFFFFFFFF and fields.size < 64)
    f.change("blade_on", 2)
    table.clear(f.actions)
    f.emit("render.players")
    assert(f.actions[1][3] == "sprite" and f.actions[1][4] == 1)
end
do
    local f = scenario("Qm/weapon-motion", {flip_chance = 100})
    f.emit("render.players")
    f.me[8] = 3
    f.emit("render.players")
    table.clear(f.actions)
    f.me[9] = 101
    f.emit("frame", 0.02)
    f.emit("render.players")
    local written = {}
    for _, call in ipairs(f.actions) do
        assert(not written[call[3]])
        written[call[3]] = true
    end
    assert(written.weapon_x and written.weapon_y and written.rotation)
end

do
    local f = scenario("Qm/zones", {danger_death = 75, tune_form = 3})
    f.bounds = {0, 0, 400, 240}
    f.zones[0] = {[2]={[2]=2}}
    f.zones[3] = {[2]={[2]=1}}
    local tint = draw(f, "world.after_background")[6]
    assert(tint and draw(f)[6] ~= tint)
    f.change("danger_on", 2)
    assert(#draw(f) == 0 and draw(f, "world.after_background")[6] == tint)
    f.change("tune_on", 2)
    assert(next(f.cache) == nil)
end
