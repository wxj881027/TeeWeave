do
    local f = scenario("Best/snap-tap", {delay = 35})
    assert(not f.input({left=1, right=1}).move)
    assert(not f.input({left=1}).move)
    assert(f.input({left=1, right=1, ms=100}).move[1] == -1)
    assert(f.input({left=1, right=1, ms=134}).move[1] == -1)
    assert(f.input({left=1, right=1, ms=135}).move[1] == 1)
    assert(not f.input({right=1}).move)
    f.change("delay", 0)
    assert(f.input({left=1, right=1}).move[1] == -1)
    f.clock[6] = 1
    assert(not f.input({left=1, right=1}).move)
    f.emit("control.lost")
    assert(not f.input({left=1, right=1}).move)
    local g = scenario("Best/snap-tap", nil, {["game.control"]=true})
    assert(not g.events["control.sample"])
end

do
    local f = scenario("Rushie/angles")
    f.emit("game.binding", "rushie.angle", true)
    local v = f.input({x=4, y=-3}).aim
    assert(math.abs(v[1] - 3.53553) < 0.001 and math.abs(v[2] + 3.53553) < 0.001)
    f.emit("control.lost")
    assert(not f.input().aim)
    f.change("mode", 2)
    f.emit("game.binding", "rushie.angle", true)
    f.emit("game.binding", "rushie.angle", false)
    assert(f.input().aim)
    f.emit("session.reset")
    assert(not f.input().aim)
end

do
    local f = scenario("Qm/deepfly")
    assert(f.input({fire=1}).hammer and not f.input().hammer)
    f.change("mode", 2)
    assert(not f.input({fire=1}).hammer)
    f.emit("game.binding", "qm.hammer", true)
    assert(f.input().hammer)
    f.emit("control.lost")
    assert(not f.input().hammer)
    local g = scenario("Rushie/hook-fly")
    assert(g.input({hook=1}).hammer and not g.input({fire=1}).hammer)
end

do
    local f = scenario("Qm/spawn-weapon")
    f.tick(30)
    assert(f.input().weapon[1] == 1)
    assert(not f.input({weapon=2}).weapon)
    assert(not f.input().weapon)
    f.emit("game.death", 5, 5, -2)
    f.tick(31)
    assert(not f.input().weapon)
    f.actors[5] = nil
    f.tick(32)
    f.add(5)
    f.tick(38)
    assert(f.input().weapon[1] == 1)
    f.tick(51)
    assert(not f.input().weapon)
    f.emit("session.reset")
    f.change("weapon", 4)
    f.tick(100)
    assert(not f.input().weapon)
    f.emit("session.reset")
    f.weapons[5] = 11
    f.tick(102)
    assert(f.input().weapon[1] == 4)
    f.tick(103, true)
    assert(not f.input().weapon)
end

do
    local f = scenario("Qm/gores")
    f.tick(90)
    assert(not f.input({fire=1}).weapon)
    f.mode = "Gores"
    f.tick(91)
    f.weapons[5] = 3
    assert(f.input({fire=1}).weapon[1] == 1)
    f.me[8] = 0
    assert(f.input().weapon[1] == 2)
    f.me[8] = 1
    assert(not f.input().weapon)
    f.weapons[5] = 7
    assert(not f.input({fire=1}).weapon)
    f.change("extra", 2)
    f.me[8] = 2
    assert(f.input({fire=1}).weapon[1] == 1)
    f.me[8] = 0
    assert(f.input().weapon[1] == 3)
end

do
    local f = scenario("Qm/kill-guard")
    local function blocked(ms)
        f.calls.cancel_kill = nil
        f.emit("control.kill", 0, false, ms)
        return f.calls.cancel_kill
    end
    f.tick(100)
    assert(not blocked(1000))
    f.tiles[3] = {0, 0, 33, 0}
    f.me[2] = 150
    f.tick(105)
    assert(blocked(1200) and blocked(1201) and not blocked(1390))
    assert(blocked(1400) and blocked(2100))
    f.change("mode", 2)
    assert(blocked(2220))
    f.emit("game.death", 5)
    assert(not blocked(2400))
    f.emit("session.reset")
    assert(not blocked(2500))
end

do
    local f=scenario("Best/debounce")
    f.emit("control.presses",{0,109,112,130,137,1})
    local a=f.input({ms=140})
    assert(a.jump[1] and a.hook[1] and a.move[1]==1)
    assert(next(f.input({ms=160}))==nil)
    f.emit("control.presses",{0,180,-1,180,180,-1})
    assert(next(f.input({ms=190,right=1,jump=1,hook=1}))==nil)
    f.emit("control.presses",{0,210,-1,210,210,-1})
    assert(next(f.input({ms=350}))==nil)
    f.emit("control.presses",{0,-1,355,355,355,1})
    f.emit("control.lost")
    assert(next(f.input({ms=360}))==nil)
    f.clock[6]=1
    f.emit("control.presses",{0,-1,362,362,362,1})
    assert(next(f.input({ms=364}))==nil)
end

do
    local f=scenario("Best/snap-tap")
    f.emit("control.presses",{0,210,210,-1,-1,-1})
    assert(f.input({left=1,right=1,ms=214}).move[1]==-1)
    f.emit("control.presses",{0,-1,220,-1,-1,1})
    assert(f.input({left=1,right=1,ms=225}).move[1]==1)
    assert(f.input({left=1,right=1,ms=235}).move[1]==1)
    assert(not f.input({left=1,ms=240}).move)
end

do
    local f=scenario("Rushie/precision")
    f.emit("game.binding","rushie.precision",true)
    f.emit("control.pointer",0)
    assert(f.calls.sensitivity[1]==0.25 and f.calls.sensitivity[2]==0.25)
    f.emit("game.binding_lost")
    table.clear(f.calls)
    f.emit("control.pointer",0)
    assert(not f.calls.sensitivity)
    f.change("mode",2)
    f.change("scope",3)
    f.emit("game.binding","rushie.precision",true)
    f.emit("game.binding","rushie.precision",false)
    f.emit("control.pointer",0)
    assert(not f.calls.sensitivity)
    f.emit("control.pointer",1)
    assert(f.calls.sensitivity[1]==0.25)
end

do
    local f=scenario("Entity/sensitivity",{separate=1,dx=125,dy=110})
    f.emit("control.pointer",1)
    assert(f.calls.sensitivity[1]==1.25 and f.calls.sensitivity[2]==1.1)
    f.emit("control.pointer",0)
    assert(f.calls.sensitivity[1]==1 and f.calls.sensitivity[2]==0.75)
end

do
    local f=scenario("Arghena/blink")
    local function action(down) f.emit("game.binding","arghena.blink",down) end
    action(true)
    action(false)
    assert(not f.calls.practice_move_server)
    f.status[5]={1,0,0,1,64,64,0,0,0,0,-1,-1}
    action(true)
    f.emit("control.lost")
    action(false)
    assert(not f.calls.practice_move_server)
    f.tiles[5]={9,0,0,0}
    action(true)
    action(false)
    assert(not f.calls.practice_move_server)
    f.tiles[5]=nil
    action(true)
    action(false)
    local cmd=f.calls.practice_move_server
    assert(cmd[1]==5 and cmd[2]==176 and cmd[3]==112)
end

do
    local f = scenario("Best/camera", {move_smooth = 0})
    f.controls = {}
    f.emit("game.binding", "best.right", true)
    f.emit("game.binding", "best.in", true)
    f.emit("camera.update", 0, 0, 1, true, 0.04)
    assert(f.calls.pan[1] > 0 and f.calls.zoom[1] < 1)
    f.emit("game.binding_lost")
    f.change("zoom_on", 2)
    table.clear(f.calls)
    f.emit("camera.update", 0, 0, 1, true, 0.04)
    assert(not f.calls.pan and not f.calls.zoom)
end
do
    local f = scenario("Qm/camera")
    f.me[4] = 50
    f.emit("camera.update", 0, 0, 1, false, 0.04)
    assert(f.calls.zoom and f.calls.pan and not f.calls.center)
    table.clear(f.calls)
    f.emit("camera.update", 0, 0, 1, true, 0.04)
    assert(f.calls.center and not f.calls.zoom and not f.calls.pan)
end
