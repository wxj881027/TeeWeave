-- id=test.projection
-- permissions=render.style,assets.skin,practice.assist,game.practice,game.practice_move,chat.dismiss
-- 对同一个出生点做两个互斥的输入推演。查询前后，游戏中的核心都应该留在出生点。
local changed
weave.on("frame", function()
    local id = weave.game.local_id()
    if id < 0 then return end
    local name = weave.game.name(id)
    if name == "Willow临时" and not changed then
        print("TW_ALIAS_SET")
        changed = true
    elseif name == "Willow" and changed then
        print("TW_ALIAS_RESTORED")
        changed = false
    end
end)
local done
weave.on("tick",function()
    local c = weave.world.clock()
    if done or not c[5] or c[4] < 0 or c[5] >= 0 then return end
    local id = c[4]
    local a = weave.world.status(id)
    if a[1] ~= 1 then return end
    local right = weave.world.project(id,18,1,true,false,100,0)
    if #right < 18*9 then return end
    local idle = weave.world.project(id,18,0,false,false,100,0)
    if #idle ~= #right then return end
    if right[#right-8] <= idle[#idle-8] or right[#right-7] >= idle[#idle-7] then return end
    local again = weave.world.project(id,18,1,true,false,100,0)
    assert(#again == #right)
    for i = 1,#right do assert(again[i] == right[i]) end
    assert(#weave.world.project(id,97,0,true,false,100,0) == 0)
    assert(#weave.world.project(id,8,2,true,false,100,0) == 0)
    local b = weave.world.status(id)
    assert(a[5] == b[5] and a[6] == b[6])
    print("TW_PREVIEW_PATH",a[5],a[6],right[#right-8],right[#right-7],idle[#idle-8],idle[#idle-7])
    done = true
end)

if weave.allowed("render.style") and weave.allowed("assets.skin") then
    local applied,localDrawn
    weave.on("world.after_players",function()
        if localDrawn then return end
        assert(not weave.draw.local_tee("bad/name",10,10,64,1,0,0,1))
        assert(not weave.draw.local_tee("missing_asset_tw",10,10,64,1,0,0,1))
        if weave.draw.local_tee("twinbop",10,10,64,1,0,0,1) then
            localDrawn=true
            print("TW_LOCAL_PET")
        end
    end)
    weave.on("render.players",function()
        if applied then return end
        local id = weave.game.local_id()
        if id < 0 or not weave.world.actor(id)[1] then return end
        assert(weave.world.expression(id)>=0 and weave.world.expression(-1)==-1)
        assert(not weave.render.gradient(id,0,4294967296,0))
        assert(not weave.render.outline(id,0,0,0,13))
        assert(not weave.render.set(id,"eyes",0))
        local skin = weave.game.skin(id)
        assert(skin~="")
        assert(not weave.render.local_skin(id,"bad/name"))
        assert(not weave.render.local_skin(id,"bad\000name"))
        assert(not weave.render.local_skin(id,string.rep("z",64)))
        assert(weave.render.local_skin(id,"bluekitty"))
        assert(weave.game.skin(id)==skin)
        applied = true
        print("TW_SKIN_LOCAL")
    end)
end

if weave.allowed("practice.assist") then
    local sharing
    weave.on("frame",function()
        local t=weave.practice.rescue_target()
        if not t[1] then
            if sharing then print("TW_SHARED_GONE") sharing=false end
            return
        end
        if sharing then return end
        assert(#t==5 and t[5]==0 and not weave.practice.active())
        assert(not weave.practice.share_rescue(false))
        assert(#weave.practice.player(0)==0 and not weave.practice.stop())
        assert(not weave.practice.rescue(t[1],t[2]+48,t[3]))
        assert(not weave.game.practice_move(t[1],t[2]+48,t[3]))
        print("TW_SHARED_TEE",t[1],t[2],t[3])
        sharing=true
    end)
end

if weave.allowed("chat.dismiss") then
    weave.on("frame",function() assert(not weave.chat.dismiss()) end)
    weave.on("tick",function() assert(weave.chat.dismiss()) end)
end
weave.on("chat.message",function(id,text)
    if id==weave.game.local_id() and text=="TW_PUBLIC_DRAFT" then print("TW_DRAFT_SENT") end
    if id==weave.game.local_id() and text=="TW_LOCAL_ARCHIVE" then print("TW_ACCEPTED_CHAT") end
end)
