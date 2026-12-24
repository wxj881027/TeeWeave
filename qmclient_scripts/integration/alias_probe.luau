-- id=test.alias
-- permissions=game.input,profile.alias
weave.on("game.action",function(key,down)
    if key ~= "test.alias" or not down then return end
    assert(not weave.profile.alias(0,"/command"))
    assert(not weave.profile.alias(0,"bad\nname"))
    assert(not weave.profile.alias(0,"name-too-long-for-ddnet"))
    assert(weave.profile.alias(0,"Willow临时"))
    print("TW_ALIAS_REQUEST")
end)
