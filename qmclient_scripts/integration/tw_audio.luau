-- id=tw.audio
-- permissions=audio.samples,audio.output

-- 独立授权采样，不提供其他音频入口。
assert(weave.allowed("audio.samples") and not weave.allowed("audio.output"))
assert(not pcall(weave.audio.levels))
local sequence, received = 0, false
weave.on("frame", function()
    if received then return end
    local window = weave.audio.samples()
    if #window == 0 then return end
    assert(#window >= 4 and #window <= 1026 and #window % 2 == 0)
    assert(window[1] == 48000 and window[2] >= sequence)
    sequence = window[2]
    local peak = 0
    for i = 3, #window do
        peak = math.max(peak, math.abs(window[i]))
    end
    assert(peak <= 1)
    if sequence >= 2 and peak > 0 then
        received = true
        print("TW_AUDIO_WINDOW_OK", sequence, peak)
    end
end)
