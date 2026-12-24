-- id=fog.lantern
-- name=Fog 随身灯光
-- version=1.0.0
-- default=0

-- 在角色周围留出柔和的圆形光区，外侧的游戏世界逐渐变暗。
-- 操作 只覆盖地图和角色，保留聊天与 HUD。没有可用角色时不加暗幕。
local o = weave.options
local cfg = {
    radius = o.slider("radius", "照亮半径", 218, 80, 650),
    fade = o.slider("fade", "过渡宽度", 110, 20, 380),
    shade = o.slider("shade", "外围暗度 (%)", 67, 5, 90),
    tone = o.choice("tone", "夜色", 1, "靛蓝|深黑|墨绿|褐暖"),
    focus = o.choice("focus", "光心", 1, "跟随角色|向瞄准方向"),
    quality = o.choice("quality", "过渡精度", 2, "低|中|高"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)

local vertices={}
local function paint()
    if #vertices>0 then weave.draw.mesh(vertices) table.clear(vertices) end
end
local function surface(x1,y1,c1,x2,y2,c2,x3,y3,c3,x4,y4,c4)
    local n=#vertices
    if n==6144 then paint() n=0 end
    vertices[n+1],vertices[n+2],vertices[n+3]=x1,y1,c1
    vertices[n+4],vertices[n+5],vertices[n+6]=x2,y2,c2
    vertices[n+7],vertices[n+8],vertices[n+9]=x3,y3,c3
    vertices[n+10],vertices[n+11],vertices[n+12]=x4,y4,c4
end
local function aim(angle)
    local s = weave.game.controls()
    if #s >= 6 then
        local l = math.sqrt(s[5]^2 + s[6]^2)
        if l >= 0.01 then return s[5]/l, s[6]/l end
    end
    return math.cos(angle), math.sin(angle)
end

local night={0x0A122500,0,0x041C1B00,0x24130B00}
weave.on("world.after_foreground",function()
    local a,r=weave.world.actor(weave.game.local_id()),weave.world.bounds()
    if not a[1] or not r[1] then return end
    local x,y=a[2],a[3]
    if cfg.focus==2 then
        local dx,dy=aim(a[6])
        x+=dx*cfg.radius*0.55
        y+=dy*cfg.radius*0.55
    end
    local radius,border=cfg.radius,cfg.fade
    local extent=radius+border
    local color=night[cfg.tone]
    local dark=math.floor(cfg.shade*2.55)
    -- 最外圈包住相机画面。圆周上的每个顶点负责从亮区向外平滑过渡。
    local w=math.max(math.abs(x-r[1]),math.abs(x-r[3]))
    local h=math.max(math.abs(y-r[2]),math.abs(y-r[4]))
    local outside=math.max(extent+1,math.sqrt(w*w+h*h)*1.02)
    local steps=16+16*cfg.quality
    local bands=2+cfg.quality
    local lastX,lastY=1,0
    for i=1,steps do
        local t=i*6.283185307/steps
        local dx,dy=math.cos(t),math.sin(t)
        local inner,low=radius,color
        for j=1,bands+1 do
            local u=math.min(1,j/bands)
            local outer=if j>bands then outside else radius+border*u
            local high=color+math.floor(dark*u*u*(3-2*u))
            surface(x+inner*lastX,y+inner*lastY,low,
                x+outer*lastX,y+outer*lastY,high,
                x+outer*dx,y+outer*dy,high,
                x+inner*dx,y+inner*dy,low)
            inner,low=outer,high
        end
        lastX,lastY=dx,dy
    end
    paint()
end)
