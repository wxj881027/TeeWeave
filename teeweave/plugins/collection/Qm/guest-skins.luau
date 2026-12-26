-- id=qm.guest-skins
-- name=Qm 访客统一外观
-- version=1.1.0
-- default=0
-- category=外观
-- description=仅在当前主世界中把非好友换为同一个本地皮肤。可选择保留好友或同队玩家的外观。
-- usage=填写已安装的 0.6 皮肤名，例如 default，再点「应用」。保留好友需授权联系人。不想授予时，将「保留原样」改为「仅本体和分身」才能生效。只更换贴图，颜色、名字和聊天仍可见。
-- parameters=保留原样
-- tags=qm_streamer_hide_skins
-- permissions=render.style,assets.skin,game.contacts
-- required=render.style,assets.skin
-- texts=skin|访客皮肤名

local o = weave.options
local cfg = {
    exempt = o.choice("exempt", "保留原样", 1, "好友|好友和同队|仅本体和分身"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("render.style") then print("等待授权 render.style") return end
if not weave.allowed("assets.skin") then print("等待授权 assets.skin") return end

local defaults = {skin = "default"}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 23 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
local function friends()
    local out, a = {}, weave.game.contacts()
    for i = 1, #a, 5 do
        if a[i + 1] == 1 then out[a[i]] = true end
    end
    return out
end
weave.on("render.players",function()
    local c=weave.world.clock()
    if not c[6] then return end
    local me=weave.world.actor(c[4+c[6]])
    if cfg.exempt~=3 and not weave.allowed("game.contacts") then return end
    local skip=if cfg.exempt==3 then {} else friends()
    local a=weave.world.actors()
    for i=1,#a,18 do
        local id=a[i]
        if id==c[4] or id==c[5] or skip[id] then continue end
        if cfg.exempt==2 and me[15] and me[15]~=0 and me[15]==a[i+14] then continue end
        weave.render.local_skin(id,text.skin)
    end
end)
