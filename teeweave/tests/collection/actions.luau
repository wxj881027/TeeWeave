local function pair(name, options)
    local f = scenario(name,options)
    f.clock[5] = 2
    f.other = f.add(2,160,64)
    f.status[2] = {1,0,0,0,160,64,112,0,0,0,-1,-1}
    f.status[5] = {1,0,0,0,64,64,140,140,0,0,-1,-1}
    f.me[16] = 140
    f.striker = f.add(6,192,64)
    f.striker[8],f.striker[9] = 0,100
    f.objects[4] = {1,171,64,-1}
    return f
end

do
    local f = pair("Qm/resume", {switch = 1})
    f.status[2][7] = 100
    f.tick(100) -- 倒计时恰好结束
    assert(not f.calls.swap)
    f.status[2][7] = 112
    f.objects[4] = {}
    f.tick(101) -- 无命中
    assert(not f.calls.swap)
    f.objects[4] = {1,171,64,-1}
    local second = f.add(8,180,64)
    second[8],second[9] = 0,101
    f.tick(102)
    assert(not f.calls.swap)
    f.actors[8] = nil
    f.tick(103)
    f.tick(104)
    assert(#f.actions == 1 and f.calls.swap)
end
do
    local f = pair("Qm/resume", {switch = 1})
    f.actors[6] = nil
    f.me[8],f.me[9],f.status[5][5] = 0,100,120
    f.tick(100)
    assert(not f.calls.swap) -- 自己的锤
    f.actors[6] = f.striker
    f.me[8],f.status[5][8] = 1,0
    f.tick(101)
    assert(not f.calls.swap) -- 两人同时解冻
end
do
    local f = pair("Qm/resume", {unspec = 1})
    f.status[5][2],f.status[2][3] = 1,1
    f.tick(100)
    assert(not f.calls.unspec)
    f.change("both",2)
    f.tick(101)
    assert(#f.actions == 2 and f.actions[1][2] == 0 and f.actions[2][2] == 1)
end
do
    local f = pair("Qm/duo-rescue")
    f.other[16],f.status[2][8] = 500,500
    f.me[16],f.status[5][8] = 500,500
    f.groups = {2,3,5,3}
    f.tick(100)
    f.tick(201)
    assert(not f.calls.rescue)
    f.status[2][4],f.status[5][4] = 1,1
    f.tick(202)
    f.groups = {2,3,5,3,21,3} -- 没有角色快照的队友也要计算在内
    f.tick(303)
    assert(not f.calls.rescue)
    f.groups = {2,3,5,3}
    f.tick(304)
    f.tick(404)
    assert(not f.calls.rescue)
    f.tick(405)
    f.tick(420)
    assert(#f.actions == 2 and f.actions[1][2] == 0 and f.actions[2][2] == 1)
end
do
    local f = pair("Qm/hammer-skin")
    f.me[8],f.me[9],f.status[5][5] = 0,100,120
    f.actors[6] = nil
    f.names[2] = "Sleet"
    f.tick(100)
    f.emit("render.players")
    assert(f.calls.set[1] == 5 and f.calls.set[2] == "skin" and f.calls.set[3] == 2)
    f.names[2] = "SomeoneElse"
    f.emit("render.players")
    assert(#f.actions == 1)
end
do
    local f = pair("Qm/hit-emote")
    f.clock[6] = 1
    f.tick(100)
    f.tick(101)
    assert(#f.actions == 1 and f.calls.emote[1] >= 0 and f.calls.emote[1] <= 15)
    f.change("mode",2)
    f.objects[4] = {2,170,70,-1}
    f.tick(310)
    assert(#f.actions == 1)
    f.objects[4] = {2,170,70,-1,6,161,68,40}
    f.tick(312)
    assert(#f.actions == 2)
end
do
    local f = scenario("Qm/repeat")
    local function press(t)
        f.tick(t)
        f.emit("game.binding","qm.repeat",true)
        f.emit("game.binding","qm.repeat",false)
    end
    f.emit("chat.message",7," /kill")
    press(101)
    press(115)
    assert(not f.calls.send)
    f.emit("chat.message",7,"first")
    press(120)
    f.emit("chat.message",7,"second")
    press(125)
    assert(not f.calls.send)
    press(140)
    assert(#f.actions == 1 and f.calls.send[1] == "second")
end
do
    local f = scenario("Entity/auto-dummy",{stay=2})
    f.tick(100)
    f.tick(159)
    assert(not f.calls.connect_dummy)
    f.tick(160)
    f.clock[5],f.clock[6] = 10,1
    f.tick(172)
    f.clock[5],f.clock[6] = -1,0
    f.tick(300)
    assert(f.calls.connect_dummy and f.calls.swap and #f.actions == 2)
end
do
    local f = scenario("Entity/freeze-kill")
    f.me[16] = 1000
    f.tiles[2] = {9,0,0,0}
    f.emit("world.before_players")
    f.tick(100)
    f.tick(180)
    assert(not f.calls.kill)
    f.race[1] = 120
    f.add(18)
    f.tick(181)
    f.tick(280)
    assert(not f.calls.kill)
    f.actors[18] = nil
    f.tick(281)
    f.tick(355)
    assert(not f.calls.kill)
    f.tick(356)
    f.tick(500)
    assert(f.calls.kill and #f.actions == 1)
end
do
    local f = scenario("Entity/follow-team")
    f.emit("options.text","target","Ana")
    f.groups = {5,0,2,5,3,2}
    f.names[2],f.names[3] = "Ana","Ana"
    f.tick(100)
    assert(not f.calls.join)
    f.names[3] = "Bea"
    f.tick(101)
    f.tick(102)
    assert(f.calls.join[1] == 0 and f.calls.join[2] == 5 and #f.actions == 1)
end
do
    local f = scenario("Entity/join-whisper")
    f.emit("options.text","target","Ana")
    f.groups = {5,0,2,0}
    f.names[2] = "Ana"
    f.tick(100)
    assert(not f.calls.direct)
    f.groups = {5,0}
    f.tick(101)
    f.groups = {5,0,2,0}
    f.tick(102)
    f.tick(108)
    assert(#f.actions == 1 and f.calls.direct[1] == 2)
end

-- 快速组队在服务器确认队伍后才锁。中途出现其他玩家则放弃锁队。
do
    local f=pair("Arghena/quick-team")
    f.groups={5,0,2,0,6,1}
    f.emit("game.binding","arghena.team",true)
    assert(#f.actions==2 and f.actions[1][2]==0 and f.actions[1][3]==2 and f.actions[2][2]==1 and f.actions[2][3]==2)
    f.tick(167)
    assert(not f.calls.lock)
    f.groups={5,2,2,2,6,1}
    f.tick(169)
    assert(#f.actions==3 and f.calls.lock[1]==0)
    f.tick(180)
    assert(#f.actions==3)
    local b=pair("Arghena/quick-team",{id=7})
    b.groups={5,0,2,0,6,1}
    b.emit("game.binding","arghena.team",true)
    b.groups={5,7,2,7,6,7}
    b.tick(169)
    assert(not b.calls.lock)
end

-- 相同地图上，默认不在普通队伍移动。找到安全格后只向已确认的练习队请求一次。
do
    local f=pair("Arghena/rescue",{wait=500})
    f.zones[0]={[2]={[2]=9},[3]={[1]=1,[2]=1,[3]=1}}
    f.tick(100)
    f.tick(125)
    assert(not f.calls.practice_move_server)
    f.me[16]=220
    f.status[5][4]=1
    f.tick(130)
    f.tick(154)
    assert(not f.calls.practice_move_server)
    f.tick(155)
    local move=f.calls.practice_move_server
    assert(move[1]==5 and move[2]==48 and move[3]==80)
    f.tick(210)
    assert(#f.actions==1)
end

-- 本地自救使用练习时钟。解冻或切换受控角色时，原计时不能继续。
do
    local f=scenario("Arghena/rescue",{wait=500},{["game.practice_move"]=true})
    f.zones[0]={[2]={[2]=9},[3]={[2]=1,[3]=1}}
    f.rescueTarget={5,64,64,220,1}
    f.tick(100)
    f.rescueTarget={5,64,64,236,0}
    f.tick(101)
    f.rescueTarget={5,64,64,244,1}
    f.tick(102)
    f.rescueTarget={2,64,64,270,1}
    f.tick(103)
    assert(not f.calls.practice_rescue)
    f.rescueTarget[4]=295
    f.tick(104)
    assert(f.calls.practice_rescue[1]==2 and f.calls.practice_rescue[2]==112)
    assert(not f.calls.practice_move_server)
end

do
    local f = pair("Qm/resume")
    f.clock[6]=1
    f.tick(100,true)
    assert(not f.calls.dismiss)
    f.tick(101)
    f.tick(101)
    assert(f.calls.dismiss and #f.actions==1)
    f.objects[4]={}
    f.tick(102)
    assert(#f.actions==1)
    f.change("trigger",2)
    f.tick(103)
    assert(#f.actions==2)
    f.status[2][7]=-2
    f.tick(104)
    assert(#f.actions==2)
end

do
    local f=scenario("Qm/ink")
    local function paint()
        table.clear(f.geometry)
        f.emit("world.after_background")
        return #f.geometry
    end
    local function action(key,held) f.emit("game.binding","qm."..key,held) end
    local first=string.rep("a",64)
    f.emit("game.map_ready",40,24)
    action("draw",true)
    assert(paint()==6)
    f.pointer={221,96}
    assert(paint()>6)
    action("draw",false)
    assert(f.storage[first] and #f.storage[first]>0)
    f.emit("session.reset")
    f.mapId=string.rep("b",64)
    f.emit("game.map_ready",40,24)
    assert(paint()==0)
    f.mapId=first
    f.emit("game.map_ready",40,24)
    assert(paint()>6)
    f.pointer={192,96}
    action("erase",true)
    action("erase",false)
    assert(paint()==0 and f.storage[first]=="")
    action("draw",true)
    action("draw",false)
    assert(paint()==6)
    action("undo",true)
    assert(paint()==0)
end

-- 主身、分身和暂停分段。练习取样只在获得观察权限、且练习所有者开通共享时可用。
do
    local f=scenario("Qm/recorder",{focus=4,mode=3})
    local function action(s) f.emit("game.binding","qm."..s,true) end
    f.clock[5]=6
    local function tick(take,t,x)
        f.track={take,t,0,5,x,75,3,0,3,5,x+26,74,0,1,6,155,57,0,0,2,0,0,0,1}
        f.emit("frame",0.02)
    end
    action("rec")
    tick(1,100,20)
    action("rec-stop")
    assert(not f.storage.last)
    action("rec")
    tick(1,105,25)
    action("rec-pause")
    tick(1,150,395)
    action("rec")
    for i=155,205,5 do tick(1,i,50+(i-155)) end
    tick(2,101,130)
    action("rec-stop")
    assert(f.storage.last)
    action("ghost")
    f.emit("frame",0.01)
    f.emit("camera.update")
    assert(f.calls.center[1]==87.5 and f.calls.center[2]==66)
    f.emit("world.after_foreground")
    assert(f.calls.tee[1]==6 and f.calls.tee[2]==155)
    f.emit("frame",0.15)
    f.emit("camera.update")
    assert(f.calls.center[1]==90,"恢复录制时不跨越暂停空档插值")
    f.emit("frame",0.2)
    f.emit("camera.update")
    local moved=f.calls.center[1]
    assert(moved>102 and moved<150)
    action("rec-pause")
    f.emit("frame",1)
    f.emit("camera.update")
    assert(f.calls.center[1]==moved)
    action("rewind")
    f.emit("frame",1.25)
    f.emit("camera.update")
    assert(f.calls.center[1]==127.5,"回点切段，上一段末尾不连接下一段")
    f.emit("session.reset")
    table.clear(f.calls)
    f.mapId=string.rep("b",64)
    action("ghost")
    f.emit("frame",0.1)
    f.emit("world.after_foreground")
    assert(not f.calls.tee)
    f.mapId=nil
    f.storage.last=string.sub(f.storage.last,1,-2)
    action("ghost")
    f.emit("frame",0.1)
    f.emit("world.after_foreground")
    assert(not f.calls.tee,"截断的私有记录不能被绘制")
end
do
    local f=scenario("Qm/recorder",{mode=2},{["practice.observe"]=true,["camera.control"]=true})
    local function cmd(s) f.emit("game.binding","qm."..s,true) end
    f.track={1,50}
    f.weave.practice.track=function() error("不得访问未授权的练习位置") end
    cmd("rec")
    f.change("source",2)
    cmd("rec")
    for i=101,115 do f.tick(i) f.emit("frame",0.02) end
    cmd("rec-stop")
    assert(not f.storage.last)
    cmd("rec")
    for i=116,175 do f.tick(i) f.emit("frame",0.02) end
    cmd("rec-stop")
    assert(f.storage.last)
    cmd("ghost")
    f.emit("frame",0.02)
    f.emit("frame",9)
    f.emit("world.after_foreground")
    assert(f.calls.tee[2]==f.me[2] and not f.events["camera.update"])
end

-- 按住、失焦和跨会话不能凑出双击。消息到达时已经按住也要先松开。
do
    local f = scenario("Qm/repeat")
    local function key(tick, down)
        f.tick(tick)
        f.emit("game.binding", "qm.repeat", down)
    end
    key(100, true)
    f.emit("chat.message", 7, "first")
    key(110, true)
    key(120, true)
    key(121, false)
    key(130, true)
    key(140, true)
    assert(not f.calls.send)
    f.emit("game.binding_lost")
    key(150, true)
    assert(not f.calls.send)
    key(151, false)
    key(160, true)
    assert(#f.actions == 1 and f.calls.send[1] == "first")
    f.emit("chat.message", 7, "second")
    f.emit("session.reset")
    key(170, true)
    key(171, false)
    key(180, true)
    assert(#f.actions == 1)
end
do
    local denied = scenario("Qm/repeat", nil, {["game.bind"] = true})
    assert(not denied.events["game.binding"])
    local f = scenario("Qm/repeat", {timeout = 2}, {["game.input"] = true})
    f.emit("chat.message", 7, "expired")
    for tick = 201, 208 do
        f.tick(tick)
        f.emit("game.binding", "qm.repeat", true)
        f.emit("game.binding", "qm.repeat", false)
    end
    assert(f.events["game.binding"] and not f.calls.send)
end

-- 对其他插件公开状态和手动存点需要单独开启。失败、关闭、订阅者异常均不改变存点行为。
do
    local f = scenario("Qm/practice", {slot = 2})
    local status = f.services["qm.practice.status"]
    assert(status.signature == "->number" and status.call() == -1)
    assert(f.publicEvents["qm.practice.saved"] == "number")
    f.practicing = true
    f.emit("game.binding", "qm.save", true)
    assert(f.calls.practice_save[1] == 2 and #f.messages == 0 and status.call() == -1)
    f.change("notify", 2)
    assert(status.call() == 1)
    f.weave.on("qm.practice.saved", function() error("订阅者出错") end)
    f.emit("game.binding", "qm.save", true)
    assert(#f.messages == 1 and f.messages[1][1] == "qm.practice.saved" and f.messages[1][2] == 2)
    assert(#f.messages[1] == 2)
    f.weave.practice.save = function() return false end
    f.emit("game.binding", "qm.save", true)
    assert(#f.messages == 1)
    f.practicing = false
    f.emit("frame", 0.016)
    assert(status.call() == 0)
    f.change("notify", 1)
    assert(status.call() == -1)
end

-- 同一个解冻同时满足聊天和旁观条件时只采一次快照，重复 Tick 不再次响应。
do
    local f = pair("Qm/resume", {unspec = 1, both = 2})
    f.clock[6] = 1
    f.status[5][2], f.status[2][3] = 1, 1
    local actors, objects = f.weave.world.actors, f.weave.world.objects
    local reads = 0
    f.weave.world.actors = function() reads += 1 return actors() end
    f.weave.world.objects = function(kind) reads += 1 return objects(kind) end
    f.tick(100)
    f.tick(100)
    assert(reads == 2 and #f.actions == 3 and f.calls.dismiss and f.calls.unspec)
    f.change("dismiss", 2)
    f.change("unspec", 2)
    f.tick(101)
    assert(reads == 2 and #f.actions == 3)
end
do
    local f = pair("Qm/resume", {switch = 1, unspec = 1, both = 2})
    f.status[5][2] = 1
    f.weave.allowed = function(p) return p == "game.spectate" end
    f.tick(100)
    assert(#f.actions == 1 and f.calls.unspec and not f.calls.swap)
end
