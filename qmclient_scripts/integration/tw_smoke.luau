-- id=tw.smoke
-- name=TeeWeave 客户端集成验证

-- 在工作区开发客户端的 TeeWeave/mods/ 中单独安装，不申请额外权限。
assert(not weave.allowed("game.input") and not weave.allowed("audio.output"))
assert(not pcall(function() weave.game.key_down("a") end))
assert(not pcall(function() weave.audio.levels() end))
assert(not pcall(function() weave.audio.samples() end))
assert(not pcall(function() weave.draw.view() end))
assert(not pcall(function() weave.on("chat.whisper", function() end) end))
assert(not pcall(function() weave.config.overlay("cl_showhud", 0) end))
assert(not pcall(function() weave.chat.send("") end))
assert(not pcall(function() weave.game.weapon(0) end))

local overlay, world, hud, tick, ready = false, false, false, false, false

weave.on("overlay.draw", function(width, height)
    if overlay then return end
    local view = weave.draw.view()
    assert(height == 300 and math.abs(width - view[3]) < 0.01)
    assert(not pcall(function() weave.draw.sprites({0, 1, 2}) end))
    weave.draw.sprites({12, 12, 8, 8, 0, 0x34D4C8FF})
    weave.draw.line(10, 12, 14, 12, 0xFFFFFFFF)
    weave.draw.rect(16, 6, 80, 12, 0x122335EE, 2)
    weave.draw.text(20, 7, 8, "TeeWeave", 0xFFFFFFFF)
    assert(weave.draw.measure(8, "TeeWeave")[1] > 0)
    overlay = true
    print("TW_SMOKE_OVERLAY")
end)

weave.on("game.map_ready", function(width, height)
    local info = weave.map.info()
    assert(info[1] == width and info[2] == height and info[3] > 0 and info[4] > 0)
    assert(#weave.map.layer(info[4]) == 0 and #weave.map.group(-1) == 0)
    local found = false
    for i = 0, info[4] - 1 do
        local layer = weave.map.layer(i)
        if layer[1] == 2 and layer[5] == 1 then
            assert(layer[3] == width and layer[4] == height)
            local last = width * height - 1
            local cells = weave.map.tiles(i, last, 3)
            assert(#cells == 2)
            assert(cells[1] == weave.map.tile(width * 32 - 16, height * 32 - 16)[1])
            assert(#weave.map.tiles(i, last + 1, 1) == 0)
            found = true
            break
        end
    end
    assert(found)
    local hits = weave.map.solids({16, 16, 48, 16})
    assert(#hits == 2 and (hits[1] == 1) == weave.map.solid(16, 16))
    assert(#weave.map.intersect(0, 0, 32, 32) == 5)
    assert(not pcall(function() weave.map.solids({1}) end))
    ready = true
    print("TW_SMOKE_MAP", width, height)
end)

weave.on("tick", function(number, swapped)
    if tick then return end
    assert(ready and type(number) == "number" and type(swapped) == "boolean")
    tick = true
    print("TW_SMOKE_TICK", number)
end)

weave.on("world.after_names", function()
    if world then return end
    assert(ready and weave.draw.view()[3] > 0)
    local id = weave.game.local_id()
    if id >= 0 then
        local player = weave.game.player(id)
        assert(#player == 13 and type(weave.game.name(id)) == "string")
        if player[8] == 1 then assert(#weave.game.anchor(id) == 2) end
    end
    local sprite = {0,0,8,8,0,0x25252588}
    assert(not weave.draw.cached(1))
    assert(not pcall(weave.draw.cache, 1, {0,1,2}))
    assert(weave.draw.cache(1, sprite))
    assert(not weave.draw.cache(1, sprite))
    assert(weave.draw.cached(1))
    assert(weave.draw.release(1) and not weave.draw.release(1))
    assert(not weave.draw.cached(1))
    assert(weave.draw.cache(1, sprite))
    world = true
    print("TW_SMOKE_WORLD", id, #weave.game.players())
end)

weave.on("hud.draw", function(width, height)
    if hud then return end
    assert(ready and width > 0 and height == 300)
    hud = true
    print("TW_SMOKE_HUD")
end)

weave.on("session.reset", function()
    if not ready then return end
    assert(#weave.map.info() == 0 and #weave.game.players() == 0)
    assert(not weave.draw.release(1))
    world, hud, tick, ready = false, false, false, false
    print("TW_SMOKE_RESET")
end)

print("TW_SMOKE_INIT")
