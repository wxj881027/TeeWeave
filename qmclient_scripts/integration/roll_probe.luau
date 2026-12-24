-- id=test.roll
-- permissions=camera.control,game.input
-- 实机检查世界投影、HUD 隔离与撤销后的下一帧。
local on = true
local printed = false
weave.on("game.action",function(key,down)
    if key == "test.straight" and down then on = false printed = false end
end)
weave.on("camera.update",function()
    if not on then return end
    assert(not weave.camera.roll(0.53))
    assert(weave.camera.roll(0.1))
end)
weave.on("world.after_names",function()
    assert(not weave.camera.roll(0.1))
    local r = weave.world.bounds()
    local w, h = r[3]-r[1], r[4]-r[2]
    local function marker(x,y,c)
        weave.draw.rect(r[1]+x*w-10, r[2]+y*h-10, 20, 20, c, 0)
    end
    marker(0.24,0.22,0xFD0808FF)
    marker(0.74,0.42,0x1DFA28FF)
    marker(0.50,0.50,0x193BEFFF)
    if not printed then
        printed=true
        print(if on then "TW_ROLLED" else "TW_UNROLLED")
    end
end)
weave.on("hud.draw",function(w,h)
    weave.draw.rect(w*0.8-4,h*0.8-4,8,8,0xEF32FEFF,0)
end)
