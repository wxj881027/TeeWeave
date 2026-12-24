-- id=test.roll
-- permissions=camera.control,game.input
-- 实机检查世界投影、HUD 隔离与撤销后的下一帧。
local on = true
local printed = false
local aspect = false
weave.on("game.action",function(key,down)
    if not down then return end
    if key == "test.straight" then on = false aspect = false printed = false end
    if key == "test.aspect" then on = false aspect = true printed = false end
end)
weave.on("camera.update",function()
    if aspect then
        assert(not weave.camera.aspect(0.99,false) and not weave.camera.aspect(10.1,true))
        assert(weave.camera.aspect(4/3,false))
    end
    if not on then return end
    assert(not weave.camera.roll(0.53))
    assert(weave.camera.roll(0.1))
end)
weave.on("world.after_names",function()
    assert(not weave.camera.roll(0.1))
    assert(not weave.camera.aspect(4/3,true))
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
        local ratio=if aspect then 4/3 else 16/9
        assert(math.abs(w/h-ratio)<0.002,"世界宽高比")
        print(if aspect then "TW_ASPECT" elseif on then "TW_ROLLED" else "TW_UNROLLED")
    end
end)
weave.on("hud.draw",function(w,h)
    assert(math.abs(w/h-16/9)<0.002,"HUD 宽高比")
    weave.draw.rect(w*0.8-4,h*0.8-4,8,8,0xEF32FEFF,0)
end)
