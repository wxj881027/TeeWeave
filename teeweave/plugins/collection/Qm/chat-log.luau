-- id=qm.chat-log
-- name=Qm 聊天记录归档
-- version=1.1.0
-- default=0
-- category=游戏工具
-- description=按本地日期保存已显示的玩家消息。默认只存公开聊天，队聊和私聊需要独立授权并打开开关。
-- usage=在 TeeWeave/chat-logs/mod-qm.chat-log-内容摘要/ 查看每日明文日志。同一脚本每日至多 4 MiB，当天首次成功写入时清理本版本过期记录。关闭后保留已有文件。系统消息、回放、未展示或被屏蔽的消息不会保存。编号模式只隐藏发言人栏的名字。
-- parameters=公开聊天、队伍聊天、私聊 (收发)、玩家标识、保留天数 (0 不清理)
-- tags=qm_chat_log_auto_save
-- permissions=files.chat,chat.team,chat.whisper
-- required=files.chat
-- groups=public|记录范围,name|保存方式
-- needs=team|chat.team,whisper|chat.whisper

local o = weave.options
local cfg = {
    public = o.choice("public", "公开聊天", 1, "记录|跳过"),
    team = o.choice("team", "队伍聊天", 2, "记录|跳过"),
    whisper = o.choice("whisper", "私聊 (收发)", 2, "记录|跳过"),
    name = o.choice("name", "玩家标识", 1, "显示名|仅编号"),
    keep = o.slider("keep", "保留天数 (0 不清理)", 30, 0, 3650),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("files.chat") then print("等待授权 files.chat") return end

local function record(scope)
    if cfg[scope]==1 then weave.chat.archive(cfg.name==1,cfg.keep) end
end
weave.on("chat.message",function() record("public") end)
if weave.allowed("chat.team") then
    weave.on("chat.team",function() record("team") end)
end
if weave.allowed("chat.whisper") then
    weave.on("chat.whisper",function() record("whisper") end)
end
