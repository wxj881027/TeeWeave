-- id=tw.replacements
-- default=0
-- replaces=hud,scoreboard

local hud, scores = false, false
weave.on("hud.replace", function(width, height)
    assert(width > 0 and height == 300)
    weave.draw.rect(6, 6, 70, 15, 0x173151FB, 3)
    weave.draw.text(10, 8, 9, "Custom HUD", 0xFFFFFFFF)
    if not hud then print("TW_REPLACE_HUD") hud = true end
    return true
end)
weave.on("scoreboard.replace", function(width, height)
    local players = weave.game.players()
    assert(#players > 0 and width > 0 and height == 300)
    weave.draw.rect(width / 2 - 70, 70, 140, 35 + #players * 12, 0x10233AEF, 4)
    weave.draw.text(width / 2 - 60, 76, 10, "TeeWeave", 0x67F0C8FF)
    for index, id in players do
        weave.draw.text(width / 2 - 60, 82 + index * 12, 9, weave.game.name(id), 0xFFFFFFFF)
    end
    if not scores then print("TW_REPLACE_SCORES") scores = true end
    return true
end)
