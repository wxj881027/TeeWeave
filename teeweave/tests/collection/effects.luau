-- 脚本的输入来自快照和地图查询。只检查实际交给宿主的、能在世界里看到的几何。
local function draw(f,event,dt)
    table.clear(f.geometry)
    table.clear(f.vertices)
    if dt then f.emit("frame",dt) end
    f.emit("world."..event)
    return #f.geometry+#f.vertices
end
local front,back,top="after_players","before_players","after_foreground"
do
    local cape=scenario("Exora/cloth")
    assert(draw(cape,back,1/120)>0)
    local left=cape.vertices[5]
    cape.me[4],cape.me[5],cape.me[11]=-7,5,5
    for _=1,35 do draw(cape,back,1/90) end
    assert(cape.vertices[5]~=left,"披风要响应角色运动")
    cape.me[2]=920
    draw(cape,back,1/500)
    for j=1,#cape.vertices,3 do assert(math.abs(cape.vertices[j]-920)<100,"传送两端不能连成一片") end
    assert(draw(cape,front)==0)
    cape.change("cape_shape",4)
    assert(draw(cape,front)>0,"王室毛领")
    cape.change("cape_scope",4)
    assert(draw(cape,front)==0 and draw(cape,back)==0,"只选其他玩家时不画自己")
end
do
    local scarf=scenario("Exora/cloth",{cape_on=2,wrap_on=1,wrap_tails=1})
    local single=draw(scarf,back,1/60)
    scarf.change("wrap_tails",2)
    assert(single>0 and draw(scarf,back,1/60)>single)
    assert(draw(scarf,front)>0)
    scarf.emit("session.reset")
    scarf.change("wrap_scope",2)
    scarf.clock[5]=4
    scarf.add(4,230,200)
    assert(draw(scarf,back,1/100)>single*2)
end
do
    local f=scenario("Exora/ambience",{fog=0,rays=0,mist=0})
    assert(draw(f,top,1/60)==0)
    f.change("fog",20)
    assert(draw(f,top,1/60)>0)
    local start=f.vertices[2]
    f.change("height",70)
    draw(f,top,1/60)
    assert(f.vertices[2]<start)
end
do
    local f=scenario("Exora/arrivals",{portal_on=2,check_on=2,death_on=2})
    f.objects[4]={3,500,120,-1}
    f.tick(101)
    assert(draw(f,front)==0)
    f.objects[4]={3,64,64,-1}
    f.tick(102)
    assert(draw(f,front)>0)
    assert(draw(f,front,3)==0)
end
do
    local f=scenario("Exora/arrivals",{spawn_on=2,check_on=2,death_on=2})
    f.zones[0]={[2]={[2]=26*65536+4*16777216,[9]=27*65536+4*16777216}}
    f.tick(101)
    f.me[2]=304
    f.tick(102)
    assert(draw(f,front)>0,"同号入口和出口发光")
    f.emit("session.reset")
    assert(draw(f,front)==0)
    f.me[2]=68
    f.tick(103)
    f.me[2]=304
    f.objects[4]={3,304,64,-1}
    f.tick(104)
    assert(draw(f,front)==0,"重生不算传送")
    f.objects[4]={}
    f.me[2]=68
    f.tick(105)
    f.zones[0][2][2]=26*65536+1*16777216
    f.me[2]=304
    f.tick(106)
    assert(draw(f,front)==0,"传送编号不匹配")
end
do
    local f=scenario("Exora/arrivals",{spawn_on=2,portal_on=2,death_on=2})
    f.tick(100)
    f.cp=1
    f.tick(101)
    assert(draw(f,front)==0,"传送检查点和计时点独立")
    f.tiles[2]={0,0,35,0}
    f.tick(102)
    assert(draw(f,front)>0)
    f.tick(103)
    assert(draw(f,front,1)==0)
    f.change("check_kind",2)
    f.tick(104)
    f.cp=3
    f.tick(105)
    assert(draw(f,front)>0)
end
do
    local f=scenario("Exora/death-marker")
    f.clock[5]=4
    f.objects[4]={4,98,115,4}
    f.tick(101)
    assert(draw(f,top)==0)
    f.clock[6]=1
    assert(draw(f,top)>0)
    f.clock[5]=-1
    assert(draw(f,top)==0)
end
do
    local f=scenario("Exora/pickups",{health=2})
    f.objects[3]={10,50,50,0,0,11,2000,100,1,0}
    assert(draw(f,back)==0)
    f.change("health",1)
    assert(draw(f,back)>0 and #f.vertices>0)
    f.change("radius",0)
    assert(draw(f,back)>0 and #f.vertices==0)
end
do
    local f=scenario("Exora/ammo",{trail_scope=1,trail_radius=0})
    f.objects[2]={3,0,64,1,0,95,1,8,0,0,1,1000}
    assert(draw(f,back)==0)
    f.objects[2][8]=5
    assert(draw(f,back)>0 and f.vertices[1]>f.vertices[#f.vertices-5])
    f.change("trail_gun",2)
    assert(draw(f,back)==0)
end
do
    local f=scenario("Exora/ammo",{impact_muzzle=2,impact_flash=0,impact_sparks=0})
    f.objects[2]={3,0,64,1,0,96,1,5,0,0,1,1000}
    f.tick(101)
    f.objects[2]={}
    f.tick(102)
    assert(draw(f,top)==0,"弹丸离开视野不算撞墙")
    f.trace=function() return {1,200,45,199,45,0,-1,0} end
    f.objects[1]={1,80,45,199,45,103,0,5}
    f.tick(103)
    local count=draw(f,top)
    assert(count>0 and f.geometry[1]==199)
    f.tick(104)
    assert(draw(f,top)==count,"激光重复出现不应留下第二个弹孔")
    f.emit("session.reset")
    assert(draw(f,top)==0)
    f.trace=function() return {14,200,45,199,45,1,-1,0} end
    f.tick(105)
    assert(draw(f,top)==0,"武器传送不画弹孔")
end

do
    local jump=scenario("Exora/motion",{land_on=2,run_on=2})
    local land=scenario("Exora/motion",{jump_on=2,run_on=2})
    local dust=scenario("Exora/motion",{jump_on=2,land_on=2})
    for _,f in ipairs({jump,land,dust}) do
        f.tiles[2]={1,0,0,0}
        f.tick(101)
        assert(draw(f,front)==0)
        f.me[2],f.me[4]=86,11
        f.tick(103)
        assert((draw(f,front)>0)==(f==dust))
        f.tiles[2]=nil
        f.me[3],f.me[5]=43,-11
        f.tick(105)
        assert((draw(f,front,0.01)>0)==(f~=land))
        f.me[5]=8
        f.tick(107)
        f.tiles[2]={1,0,0,0}
        f.me[3],f.me[5]=64,0
        f.tick(109)
        assert(draw(f,front)>0)
        f.emit("session.reset")
        assert(draw(f,front)==0)
    end
end
do
    local f=scenario("Exora/arrivals",{spawn_on=2,portal_on=2,check_on=2})
    f.objects[4]={4,70,90,4}
    f.tick(101)
    assert(draw(f,front)==0)
    f.objects[4]={4,70,90,5}
    f.tick(102)
    for style=1,4 do
        f.change("death_style",style)
        assert(draw(f,front,0.08)>0)
    end
    assert(draw(f,front,1)==0)
end

do
    local f=scenario("Qm/surfaces",{round=0,fill=0})
    f.bounds={0,0,360,160}
    f.zones[0]={[1]={[0]=9,[1]=9}}
    assert(draw(f,top,0.01)==0)
    f.overlay=100
    draw(f,top,0.01)
    -- 两个水平相邻的冻结格，内部共边没有辉光。
    assert(#f.geometry==6*6 and #f.vertices==6*12)
    f.emit("options.text","edge","ice=04070B")
    draw(f,top,0.01)
    assert(math.floor(f.geometry[6]/256)==0x04070B)
    f.change("ice",1)
    assert(draw(f,top,0.01)==0)
    f.change("ice",2)
    f.change("round",5)
    draw(f,top,0.01)
    assert(#f.geometry>6*6 and #f.vertices==0)
    f.change("fill",12)
    draw(f,top,0.01)
    assert(next(f.cache))
    f.emit("session.reset")
    assert(not next(f.cache))
end
do
    local f=scenario("Qm/surfaces",{where=3,round=0,fill=0,extend=2})
    f.bounds={-440,0,-60,360}
    f.zones[0]={[2]={[0]=2}}
    draw(f,top,0.01)
    assert(#f.geometry==28*6,"向地图左侧延伸，只有上下边")
    f.change("extend",1)
    assert(draw(f,top,0.01)==0)
end

do
    local f = scenario("Exora/motion")
    local reads, actor = 0, f.weave.world.actor
    f.weave.world.actor = function(id) reads += 1 return actor(id) end
    f.tiles[2] = {1,0,0,0}
    f.tick(100)
    f.me[2], f.me[4] = 86, 11
    f.tick(101)
    assert(reads == 2 and draw(f, front) > 0)
    f.change("run_on", 2)
    assert(draw(f, front) == 0)
    f.tiles[2] = nil
    f.me[3], f.me[5] = 43, -11
    f.tick(102)
    assert(draw(f, front, 0.01) > 0)
    f.change("jump_on", 2)
    f.change("land_on", 2)
    f.tick(103)
    assert(reads == 3 and draw(f, front) == 0)
end

do
    local f = scenario("Fog/lighting", {sun_on = 2, lamp_on = 1}, {["clock.local"] = true})
    assert(draw(f, top, 0.02) > 0)
    f.change("lamp_on", 2)
    assert(draw(f, top) == 0)
    f.change("sun_on", 1)
    f.change("sun_drive", 3)
    f.change("sun_hour", 0)
    assert(draw(f, top, 0.02) > 0)
    f.change("sun_amount", 0)
    assert(draw(f, top) == 0)
end
do
    local f = scenario("Fog/movement", {wind_on = 2})
    f.tiles[2] = {1,0,0,0}
    f.me[4] = 14
    f.tick(101)
    assert(draw(f, top) > 0 and draw(f, back) == 0)
    f.me[4] = 0
    f.tick(102)
    assert(draw(f, back) > 0)
    f.change("dust_on", 2)
    f.change("steps_on", 2)
    assert(draw(f, top) == 0 and draw(f, back) == 0)
    f.change("wind_on", 1)
    f.me[4] = 50
    assert(draw(f, back, 0.02) > 0)
end

do
    local f = scenario("Fog/particles")
    local reads, objects = 0, f.weave.world.objects
    f.weave.world.objects = function(k) reads += 1 return objects(k) end
    f.objects[4] = {4, 70, 90, 5, 5, 60, 80, -1}
    f.tick(101)
    local both = draw(f, front)
    f.change("ash_on", 2)
    local one = draw(f, front)
    assert(reads == 1 and both > one and one > 0)
    f.change("party_on", 2)
    f.tick(102)
    assert(draw(f, front) == 0 and reads == 1)
    f.me[11] = 5
    f.tick(103)
    assert(draw(f, front) > 0)
    f.change("spark_on", 2)
    f.me[16] = 120
    assert(draw(f, front, 0.02) > 0)
    f.change("frost_on", 2)
    assert(draw(f, front) == 0)
end

do
    local f = scenario("Best/hook", {chain_on = 2})
    f.me[11], f.me[12], f.me[13], f.me[14] = 5, 180, 60, 3
    assert(draw(f, front) > 0)
    f.change("charge_on", 2)
    assert(draw(f, front) == 0)
    f.change("chain_on", 1)
    assert(draw(f, front, 0.1) > 0)
end
do
    local f = scenario("Arghena/hook")
    local reads, actors = 0, f.weave.world.actors
    f.weave.world.actors = function() reads += 1 return actors() end
    f.me[11], f.me[12], f.me[13] = 5, 240, 80
    draw(f, back, 0.1)
    assert(draw(f, front) > 0 and reads == 1)
    f.change("flow_on", 2)
    f.change("trail_on", 2)
    assert(draw(f, back, 0.1) == 0 and draw(f, front) == 0 and reads == 1)
end

do
    local f = scenario("Just/impact", {shake_on = 1, wave_explosion = 1, shake_explosion = 1})
    f.objects[4] = {2, 65, 64, -1}
    f.tick(101)
    f.emit("camera.update", 64, 64, 1, false, 0.01)
    assert(f.calls.pan and draw(f, top) > 0)
    f.change("wave_on", 2)
    assert(draw(f, top) == 0)
    local blind = scenario("Just/impact", {shake_on = 1, wave_explosion = 1}, {["camera.control"] = true})
    blind.objects[4] = f.objects[4]
    blind.tick(101)
    assert(not blind.events["camera.update"] and draw(blind, top) > 0)
end
