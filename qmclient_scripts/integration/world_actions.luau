-- id=tw.actions
-- permissions=game.weapon,chat.send,game.input,config.overlay

-- 测试只在隔离目录的本机回环服运行。
assert(weave.allowed("game.weapon") and weave.allowed("chat.send"))
assert(weave.allowed("game.input") and weave.allowed("config.overlay"))
assert(weave.config.overlay("cl_showhud_score", 0))
assert(weave.config.release("cl_showhud_score"))
assert(not weave.config.release("cl_showhud_score"))

local sent, dummy, anchor = false, false, false
local switched, stable = false, 0
weave.on("chat.message", function(_, message)
    if message == "Hello, TeeWeave!" then print("TW_ACTION_MESSAGE") end
end)
weave.on("game.action", function(action, pressed)
    if action == "sample" and pressed then print("TW_ACTION_BINDING") end
end)
weave.on("tick", function()
    if sent and weave.game.connection() == 0 and not switched then
        stable += 1
        if stable >= 10 then
            switched = true
            print("TW_ACTION_SWITCH")
        end
    end
    local main = weave.game.snapshot(0)
    local other = weave.game.snapshot(1)
    if not dummy and #main > 2 and #other > 2 and main[2] >= 0 and other[2] >= 0 and main[2] ~= other[2] then
        dummy = true
        print("TW_ACTION_DUMMY", main[2], other[2])
    end
    if not sent and dummy and #weave.game.controls() > 0 then
        assert(not weave.game.weapon(6))
        if not weave.game.weapon(1) then return end
        assert(not weave.chat.send(" /test"))
        assert(not weave.chat.send("first\nsecond"))
        assert(weave.chat.send("Hello, TeeWeave!"))
        assert(not weave.chat.send("rate limit"))
        sent = true
        print("TW_ACTION_SENT")
    end
end)
weave.on("world.after_names", function()
    if not sent or anchor then return end
    local id = weave.game.local_id()
    if #weave.game.anchor(id) == 2 and #weave.game.prediction(id) == 5 then
        anchor = true
        print("TW_ACTION_POSITION")
    end
end)
