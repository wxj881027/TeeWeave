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
    local cape=scenario("Exora/cape")
    assert(draw(cape,back,1/120)>0)
    local left=cape.vertices[5]
    cape.me[4],cape.me[5],cape.me[11]=-7,5,5
    for _=1,35 do draw(cape,back,1/90) end
    assert(cape.vertices[5]~=left,"披风要响应角色运动")
    cape.me[2]=920
    draw(cape,back,1/500)
    for j=1,#cape.vertices,3 do assert(math.abs(cape.vertices[j]-920)<100,"传送两端不能连成一片") end
    assert(draw(cape,front)==0)
    cape.change("shape",4)
    assert(draw(cape,front)>0,"王室毛领")
    cape.change("scope",4)
    assert(draw(cape,front)==0 and draw(cape,back)==0,"只选其他玩家时不画自己")
end
do
    local scarf=scenario("Exora/scarf",{tails=1})
    local single=draw(scarf,back,1/60)
    scarf.change("tails",2)
    assert(single>0 and draw(scarf,back,1/60)>single)
    assert(draw(scarf,front)>0)
    scarf.emit("session.reset")
    scarf.change("scope",2)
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
    local f=scenario("Exora/spawn")
    f.objects[4]={3,500,120,-1}
    f.tick(101)
    assert(draw(f,front)==0)
    f.objects[4]={3,64,64,-1}
    f.tick(102)
    assert(draw(f,front)>0)
    assert(draw(f,front,3)==0)
end
do
    local f=scenario("Exora/teleport")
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
    local f=scenario("Exora/checkpoint")
    f.tick(100)
    f.cp=1
    f.tick(101)
    assert(draw(f,front)==0,"传送检查点和计时点独立")
    f.tiles[2]={0,0,35,0}
    f.tick(102)
    assert(draw(f,front)>0)
    f.tick(103)
    assert(draw(f,front,1)==0)
    f.change("kind",2)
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
    local f=scenario("Exora/comet",{scope=1,radius=0})
    f.objects[2]={3,0,64,1,0,95,1,8,0,0,1,1000}
    assert(draw(f,back)==0)
    f.objects[2][8]=5
    assert(draw(f,back)>0 and f.vertices[1]>f.vertices[#f.vertices-5])
    f.change("gun",2)
    assert(draw(f,back)==0)
end
do
    local f=scenario("Exora/impacts",{muzzle=2,flash=0,sparks=0})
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
    local jump=scenario("Exora/jump")
    local land=scenario("Exora/landing")
    local dust=scenario("Exora/run-dust")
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
    local f=scenario("Exora/departure")
    f.objects[4]={4,70,90,4}
    f.tick(101)
    assert(draw(f,front)==0)
    f.objects[4]={4,70,90,5}
    f.tick(102)
    for style=1,4 do
        f.change("style",style)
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
