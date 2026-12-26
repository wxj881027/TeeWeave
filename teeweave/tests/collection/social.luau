do
    local f = scenario("Qm/auto-lock", {delay=2})
    f.clock[5], f.groups = 6, {5, 2, 6, 2}
    f.tick(50)
    f.tick(120)
    assert(#f.actions == 0)
    f.tick(150)
    f.tick(210)
    assert(#f.actions == 1 and f.calls.lock[1] == 0)
    f.groups = {5,3,6,0}
    f.tick(240)
    f.groups = {5,0,6,0}
    f.tick(260)
    f.tick(350)
    assert(#f.actions == 1)
    f.groups = {5,0,6,3}
    f.tick(400)
    f.tick(500)
    assert(#f.actions == 2 and f.calls.lock[1] == 1)
    f.emit("session.reset")
    f.change("alone", 2)
    f.groups = {5,2,6,2,8,2}
    f.tick(2)
    f.tick(111)
    assert(#f.actions == 2)
end

do
    local f = scenario("Qm/accept-invite")
    f.groups = {5,0}
    f.emit("team.invited", 9)
    f.emit("team.invited", 7)
    assert(#f.actions == 1 and f.calls.join[1] == 0 and f.calls.join[2] == 9)
    f.groups = {5,9}
    f.tick(999)
    f.emit("team.invited", 7)
    assert(#f.actions == 1)
end

do
    local f = scenario("Qm/split")
    f.clock[5], f.groups = 2, {5,0,2,0,3,1}
    f.emit("game.binding", "qm.split", true)
    assert(f.actions[1][3] ~= f.actions[2][3] and f.actions[1][3] > 1)
    local main = f.actions[1][3]
    f.groups = {5, main, 2, 9, 3, 1}
    f.tick(170)
    assert(#f.actions == 3 and f.calls.lock[1] == 0)
    f.emit("game.binding", "qm.split", true)
    assert(#f.actions == 4 and f.calls.join[1] == 0 and f.calls.join[2] == 0)
    f.limit, f.groups = 3, {5,0,2,0,3,1}
    f.emit("game.binding", "qm.split", true)
    assert(#f.actions == 4)
end

do
    local f = scenario("Qm/map-vote")
    f.groups = {5,4,6,4,7,0,8,0}
    f.contacts = {7,1,0,0,0}
    local function vote(text, caller) f.emit("vote.start", text, caller) end
    vote("Map: Test", 8)
    f.race[2] = 300
    for _, blocked in ipairs({"Kick 'Map: Test'", "Pause Map: Test", "Funvote ★", "Change map", "categories ☒ ★"}) do
        vote(blocked, 8)
    end
    for who = 5, 7 do vote("Map: Test", who) end
    assert(not f.calls.cast)
    vote("Map: Test", 8)
    vote("Random", -1)
    assert(#f.actions == 2 and f.calls.cast[1] == -1)
    f.change("unknown", 2)
    f.change("vote", 2)
    vote("Map: Test", -1)
    vote("Basic ★", 8)
    assert(#f.actions == 3 and f.calls.cast[1] == 1)
end

do
    local f = scenario("Qm/auto-reply")
    f.emit("options.text", "away", "我在忙")
    f.emit("chat.mention", 6, false, false)
    assert(#f.actions == 0)
    f.emit("chat.mention", 6, false, true)
    assert(#f.actions == 1 and f.calls.reply[1] == "我在忙" and f.storage.away == "我在忙")
    f.emit("chat.mention", 7, true, false)
    f.tick(350)
    f.emit("chat.mention", 6, false, true)
    assert(#f.actions == 1)
    f.emit("chat.mention", 6, true, false)
    assert(#f.actions == 2 and f.calls.reply[1] ~= "我在忙")
end

do
    local f = scenario("Qm/greet", nil, {["chat.send"]=true})
    f.contacts = {7,1,0,0,0}
    f.names[7], f.names[8], f.names[9] = "First", "%x", "Last"
    f.tick(30)
    assert(#f.actions == 0)
    f.contacts = {7,1,0,0,0,8,1,0,0,0}
    f.tick(50)
    assert(f.calls.direct[1] == 8 and f.calls.direct[2] == "Hi, %x!")
    f.change("where", 2)
    f.contacts = {9,1,0,0,0}
    f.tick(400)
    assert(#f.actions == 1)
end

do
    local f = scenario("Qm/word-filter")
    f.emit("options.text", "words", "待屏蔽|+.*Test")
    f.emit("chat.review", 6, "Test")
    assert(not f.calls.hide)
    f.emit("chat.review", 6, "a待屏蔽b")
    f.emit("chat.review", 6, "+.*test")
    assert(#f.actions == 2)
    f.change("action",3)
    f.emit("chat.review",6,"a待屏蔽b待屏蔽")
    assert(#f.actions == 4 and f.actions[3][2] == 2 and f.actions[3][3] == 10)
    assert(f.calls.mask[1] == 12 and f.calls.mask[2] == 20 and f.calls.mask[3] == 1)
    table.clear(f.actions)
    f.emit("options.text", "words", "-")
    f.emit("chat.review", 6, "a待屏蔽b")
    assert(#f.actions == 0)
end

do
    local f = scenario("Qm/gores-rescue")
    f.mode, f.clock[5] = "Gores", 6
    f.me[16], f.me[15] = -1, 2
    f.add(6, 64)[15] = 2
    f.add(7, 65)[15] = 0
    local frozen = f.add(8, 66)
    frozen[15], frozen[16] = 2, 500
    f.add(9, 100)[15] = 2
    f.add(10, 86)[15] = 2
    f.tick(50)
    f.tick(199)
    assert(#f.actions == 0)
    f.tick(200)
    f.tick(211)
    assert(#f.actions == 1 and f.calls.direct[1] == 10)
    f.me[16] = 0
    f.tick(220)
    f.me[16] = -1
    f.tick(230)
    f.tick(390)
    assert(#f.actions == 1)
end

local function progressMap(width,tiles)
    local f=scenario("Best/progress-vote")
    f.info={width,1,1,1}
    f.zones[0]={[0]=tiles}
    f.race={0,170,0,0,50}
    f.me[2],f.me[3]=16,16
    function f.at(x,caller)
        table.clear(f.calls)
        f.me[2]=x*32+16
        f.emit("vote.start","Map: Random novice",caller or 6)
        return f.calls.cast and f.calls.cast[1]
    end
    return f
end

do
    local f=progressMap(11,{[0]=33,[10]=34})
    assert(not f.at(8))
    for _=1,5 do f.emit("frame",0.01) end
    assert(not f.at(4) and f.at(5)==-1)
    assert(not f.at(8,-1))
    f.change("unknown",1)
    f.change("answer",2)
    assert(f.at(8,-1)==1)
    f.contacts={6,1,0,0,0}
    assert(not f.at(8))
    f.contacts={}
    f.groups={5,3,6,3}
    assert(not f.at(8))
    f.groups={}
    f.emit("session.reset")
    assert(not f.at(8))
end

do
    local f=progressMap(12,{[0]=33,[2]=26*65536+16777216,[3]=1,[7]=27*65536+16777216,[11]=34})
    for _=1,6 do f.emit("frame",0.01) end
    assert(not f.at(7)) -- 起点、两格、一次传送，前方仍有四格
    assert(f.at(8)==-1)
    assert(not f.at(5)) -- 入口之后的断路起点不可达
    local lost=progressMap(12,{[0]=33,[3]=1,[11]=34})
    for _=1,6 do lost.emit("frame",0.01) end
    assert(not lost.at(10))
end

do
    local f=progressMap(1200,{[0]=33,[1199]=34})
    f.emit("frame",0.01)
    assert(not f.at(1190))
    for _=1,9 do f.emit("frame",0.01) end
    assert(f.at(800)==-1)
    local huge=progressMap(800001,{[0]=33,[800000]=34})
    huge.emit("frame",0.02)
    assert(not huge.at(800000))
end

-- 只记录用户选择且单独授权的频道。没有写入权限时不订阅聊天。
do
    local disabled=scenario("Qm/chat-log",nil,{["files.chat"]=true})
    disabled.emit("chat.message",3,"public")
    assert(not disabled.calls.archive)
    local f=scenario("Qm/chat-log")
    f.emit("chat.team",3,"in team")
    f.emit("chat.whisper",3,"private")
    assert(not f.calls.archive)
    f.emit("chat.message",3,"public")
    assert(f.calls.archive[1] and f.calls.archive[2]==30)
    f.change("whisper",1)
    f.change("name",2)
    f.change("keep",0)
    f.emit("chat.whisper",3,"local")
    assert(not f.calls.archive[1] and f.calls.archive[2]==0)
    local denied=scenario("Qm/chat-log",{whisper=1,team=1},{["chat.whisper"]=true,["chat.team"]=true})
    denied.emit("chat.team",3,"private")
    denied.emit("chat.whisper",3,"private")
    assert(not denied.calls.archive)
end

do
    local f=scenario("Qm/rivals",{source=3})
    f.clock[5]=4
    f.names={[5]="Willow",[4]="Cedar",[7]="Sky",[8]="Sky1"}
    f.contacts={9,0,0,1,0}
    f.emit("options.text","names","Willow|Cedar|Sky")
    for _,i in ipairs({4,5,8,7,9}) do
        f.calls.hide=nil
        f.emit("chat.review",i,"言论")
        assert((f.calls.hide~=nil)==(i==7 or i==9))
    end
end

do
    local f=scenario("Qm/drafts")
    f.tick(101)
    assert(f.calls.drafts[1] and f.calls.drafts[2])
    f.change("mode",2)
    f.tick(102)
    assert(f.calls.drafts[1] and not f.calls.drafts[2])
    local blocked=scenario("Qm/drafts",nil,{["chat.drafts"]=true})
    blocked.tick(101)
    assert(not blocked.calls.drafts)
end

do
    local f=scenario("Qm/mentions")
    f.names[5]="栗子"
    f.emit("chat.review",2,"@栗子，来玩吗")
    f.emit("chat.review",2,"栗子!")
    assert(not f.calls.hide)
    f.emit("chat.review",2,"小栗子")
    assert(f.calls.hide)
    table.clear(f.calls)
    f.emit("options.text","aliases","火花|Will")
    f.emit("chat.review",2,"WILL: wait")
    f.change("friends",1)
    f.contacts={6,1,0,0,0}
    f.emit("chat.review",6,"其他聊天")
    assert(not f.calls.hide)
    f.change("at",2)
    f.emit("chat.review",2,"@栗子")
    assert(f.calls.hide)
end

do
    local f=scenario("Qm/word-filter", {regex_on=1,literal_on=2})
    local function rule(pattern) f.emit("options.text","pattern",pattern) end
    local function hidden(line)
        table.clear(f.calls)
        f.emit("chat.review",7,line)
        return f.calls.hide~=nil
    end
    assert(not hidden("广告"))
    rule("^(广告|推广)[0-9]+$")
    assert(hidden("广告3") and hidden("推广000") and not hidden("广告") and not hidden("推广9x"))
    rule("[")
    assert(hidden("广告3") and f.storage.pattern=="^(广告|推广)[0-9]+$")
    rule("a(b|cd)?e")
    assert(hidden("no: Ae") and hidden("abe!") and hidden("acDE") and not hidden("abcde"))
    f.change("regex_case",2)
    assert(not hidden("AbE"))
    rule("\\w+\\s+[^a-z]\\d+\\.")
    assert(hidden("hello  茶4.") and not hidden("hi  a3."))
    rule("^(a+|aa+)*b$")
    assert(not hidden(string.rep("a",240)) and hidden(string.rep("a",240).."b"))
    rule("^(猫?)*犬$")
    assert(hidden("猫猫犬") and hidden("犬") and not hidden("猫"))
    rule("^.好$")
    assert(hidden("你好") and not hidden("你们好"))
    f.change("regex_action",2)
    assert(not hidden("你好") and hidden("你们好"))
    rule("-")
    assert(not hidden("保留"))
end

do
    for _,denied in ipairs({true,false}) do
        local f=scenario("Qm/map-vote",{minutes=0},{["chat.send"]=denied})
        f.emit("options.text","message","正在跑图")
        f.emit("vote.start","Map: Test",8)
        assert(f.calls.cast and not f.calls.send)
        f.emit("vote.submitted",-1)
        assert(denied and not f.calls.send or not denied and f.calls.send[1]=="正在跑图")
    end
end

do
    local f = scenario("Qm/follow")
    f.emit("options.text", "other", "ignored")
    assert(#f.actions == 0)
    f.emit("options.text", "player", "7")
    assert(f.calls.watch)
    f.race = {20, 12, 0, 1, 50}
    f.clock[5], f.clock[6] = 6, 1
    for state = 0, 4 do f.emit("follow.update", state, 300) end
    assert(not f.calls.connect)
    f.emit("follow.update", 5, 0)
    assert(f.calls.connect)
    f.emit("session.reset")
    f.change("delay", 3)
    f.emit("follow.update", 5, 2.99)
    assert(#f.actions == 2)
    f.emit("follow.update", 5, 3)
    assert(#f.actions == 3)
    f.emit("options.text", "follow", "-")
    assert(f.calls.stop)

    local denied = scenario("Qm/follow", nil, {["network.follow"] = true})
    denied.emit("options.text", "follow", "Some Player")
    denied.emit("follow.update", 5, 30)
    assert(#denied.actions == 0)
end

do
    local f = scenario("Qm/word-filter", {action = 3})
    f.emit("options.text", "words", "广告")
    f.emit("options.text", "pattern", "^广告[0-9]+$")
    local function check(line, operation)
        table.clear(f.actions)
        f.emit("chat.review", 7, line)
        if operation then
            assert(#f.actions == 1 and f.actions[1][1] == operation)
        else
            assert(#f.actions == 0)
        end
    end
    check("广告123", "mask")
    f.change("regex_on", 1)
    check("广告123", "hide")
    check("广告正文", "mask")
    f.change("literal_on", 2)
    check("广告正文")
    check("广告123", "hide")
    f.change("regex_action", 2)
    check("广告123")
    check("广告正文", "hide")
    f.emit("options.text", "pattern", "-")
    assert(f.storage.pattern == "" and f.storage.words == "广告")
    check("广告正文")
end
