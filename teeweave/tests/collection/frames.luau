-- 所有成品脚本在相同的可控事件下切换武器、冻结、钩挂和断线。单个功能另有专项断言。
local count = 0
for name in pairs(plugins) do
    local f = scenario(name)
    f.clock[5]=4
    local dummy=f.add(4,220,120)
    local other=f.add(8,392,148)
    f.groups={4,1,5,1,8,2}
    f.names={[4]="Echo",[5]="Willow",[8]="Other"}
    f.zones[0]={[0]={[0]=1,[4]=3,[5]=2,[7]=9,[12]=12,[15]=1,[20]=33,[21]=34},[2]={[4]=26*65536+2*16777216,[6]=27*65536+2*16777216}}
    f.zones[1]={[3]={[2]=24+256,[4]=240+256}}
    f.zones[3]={[0]={[10]=1}}
    f.emit("game.map_ready",160,96)
    for i=1,9 do
        local a=f.me
        a[2],a[3],a[4],a[5],a[6],a[7]=64+i*7,64+i*2,7,2,i*0.9,1
        a[8],a[9],a[10]=(i-1)%6,98+i,if i==2 then 3 else 0
        a[11],a[12],a[13],a[14]=if i<=3 then 5 else -1,dummy[2],dummy[3],if i<=3 then 4 else -1
        a[16],a[18]=if i>=4 and i<=6 then 160 else 0,if i>=4 then 104 else 0
        f.status[5]={1,0,0,0,a[2]-5,a[3],if i==7 then 160 else 0,a[16],0,0,2,100}
        dummy[8],other[8]=3,4
        f.objects[1]={1,64,64,220,120,98+i,0,5}
        f.objects[2]={3,300,64,1,0,95,3,5,1,0,7,1000}
        f.objects[3]={1,90,64,0,0}
        f.objects[4]=if i==2 then {1,90,64,-1,2,220,120,-1,3,64,64,-1,4,392,148,8,5,60,60,-1,6,64,64,2,7,300,120,-1} else {}
        f.tick(100+i)
        f.input({left=1,hook=if i<=3 then 1 else 0})
        f.emit("frame",1/60)
        f.emit("control.pointer",0)
        f.emit("render.filters")
        f.emit("sound.filters")
        f.emit("camera.update",64,64,1,false,1/60)
        f.emit("render.players")
        table.clear(f.geometry)
        table.clear(f.vertices)
        f.emit("world.after_background")
        f.emit("world.before_players")
        f.emit("world.after_players")
        f.emit("world.after_foreground")
        f.emit("world.after_names")
    end
    f.emit("control.lost")
    f.emit("game.binding_lost")
    f.emit("session.reset")
    assert(not next(f.cache),name.." 未释放地图缓存")
    count += 1
end
print("模拟世界事件",count)
