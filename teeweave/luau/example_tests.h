#ifndef TEEWEAVE_LUAU_EXAMPLE_TESTS_H
#define TEEWEAVE_LUAU_EXAMPLE_TESTS_H

#include "runtime_fixture.h"

namespace
{
// 以实际分发的五个单文件脚本驱动 VM。游戏输入为合成快照，绘制端只记录参数。
struct SExample : SHost
{
	double m_aPlayer[13] = {100, 200, 0, 0, 0, 0, 0, 1, 0, 0, 100, 200, 1};
	int m_Connection = 0;
	size_t m_ProbeCount = 0;
	size_t m_Measures = 0;
	bool m_FailWrite = false;
	size_t m_SpriteCount = 0;
	std::string m_LastText;
	std::vector<double> m_vScene;
	double m_TextX = 0;
	double m_FontSize = 0;
	std::map<std::string, std::string> m_Storage;
	SHandler m_Stats;

	SExample(const std::filesystem::path &Path, const char *pId)
	{
		m_Api.id = pId;
		m_Api.describe = [](void *, size_t Index) -> const TwDescriptor * {
			static constexpr TwDescriptor s_aEntries[] = {
				{sizeof(TwDescriptor), "options.slider", "string,string,number,number,number->number", "", "", 0},
				{sizeof(TwDescriptor), "options.choice", "string,string,number,string->number", "", "", 0},
				{sizeof(TwDescriptor), "draw.scene", "number,number,number,number,number,number,number,number,number->bool", "", "", 0},
				{sizeof(TwDescriptor), "storage.read", "string->string", "", "", 0},
				{sizeof(TwDescriptor), "storage.write", "string,string->bool", "", "", 0},
				{sizeof(TwDescriptor), "game.local_id", "->number", "", "", 0},
				{sizeof(TwDescriptor), "game.connection", "->number", "", "", 0},
				{sizeof(TwDescriptor), "game.player", "number->numbers", "", "", 0},
				{sizeof(TwDescriptor), "game.name", "number->string", "", "", 0},
				{sizeof(TwDescriptor), "game.anchor", "number->numbers", "", "", 0},
				{sizeof(TwDescriptor), "map.solids", "numbers->numbers", "", "", 0},
				{sizeof(TwDescriptor), "draw.sprites", "numbers->nil", "", "", 0},
				{sizeof(TwDescriptor), "draw.rect", "number,number,number,number,number,number->nil", "", "", 0},
				{sizeof(TwDescriptor), "draw.measure", "number,string->numbers", "", "", 0},
				{sizeof(TwDescriptor), "draw.text", "number,number,number,string,number->nil", "", "", 0},
				{sizeof(TwDescriptor), "freeze.stats.current", "->numbers", "", "", 0}};
			return Index < std::size(s_aEntries) ? &s_aEntries[Index] : nullptr;
		};
		m_Api.call = [](void *pCtx, const char *pName, const TwValue *pArgs, size_t Count) {
			return static_cast<SExample *>(static_cast<SHost *>(pCtx))->Call(pName, pArgs, Count);
		};
		std::ifstream Input(Path, std::ios::binary);
		Check(Input.good(), "missing example");
		const std::string Source(std::istreambuf_iterator<char>{Input}, {});
		Check(Load(Source), "cannot load example");
	}

	TwValue Call(std::string_view Name, const TwValue *pArgs, size_t Count)
	{
		if((Name == "options.slider" && Count == 5) || (Name == "options.choice" && Count == 4))
			return pArgs[2];
		if(Name == "draw.scene" && Count == 9)
		{
			m_vScene.clear();
			for(size_t i = 0; i < Count; ++i)
				m_vScene.push_back(pArgs[i].number);
			return TwBool(false);
		}
		if(Name == "storage.read" && Count == 1 && pArgs[0].type == TW_STRING)
		{
			const auto It = m_Storage.find(std::string(static_cast<const char *>(pArgs[0].data), pArgs[0].size));
			return It == m_Storage.end() ? TwNil() : TwString(It->second.c_str());
		}
		if(Name == "storage.write" && Count == 2 && pArgs[0].type == TW_STRING && pArgs[1].type == TW_STRING)
		{
			if(m_FailWrite)
				return TwBool(false);
			m_Storage[std::string(static_cast<const char *>(pArgs[0].data), pArgs[0].size)] =
				std::string(static_cast<const char *>(pArgs[1].data), pArgs[1].size);
			return TwBool(true);
		}
		if(Name == "game.local_id") return TwNumber(1);
		if(Name == "game.connection") return TwNumber(m_Connection);
		if(Name == "game.player") return TwNumbers(m_aPlayer, std::size(m_aPlayer));
		if(Name == "game.anchor") return TwNumbers(m_aPlayer, 2);
		if(Name == "game.name") return TwString("player");
		if(Name == "freeze.stats.current") return m_Stats.Fire();
		if(Name == "map.solids" && Count == 1 && pArgs[0].type == TW_NUMBERS && pArgs[0].size <= 4096)
		{
			static constexpr double s_aEmpty[2048] = {};
			m_ProbeCount = pArgs[0].size / 2;
			return TwNumbers(s_aEmpty, m_ProbeCount);
		}
		if(Name == "draw.sprites" && Count == 1 && pArgs[0].type == TW_NUMBERS)
		{
			m_SpriteCount = pArgs[0].size / 6;
			return TwNil();
		}
		if(Name == "draw.measure" && Count == 2)
		{
			++m_Measures;
			static constexpr double s_aSize[] = {30, 10};
			return TwNumbers(s_aSize, 2);
		}
		if(Name == "draw.text" && Count == 5 && pArgs[3].type == TW_STRING)
		{
			m_TextX = pArgs[0].number;
			m_FontSize = pArgs[2].number;
			m_LastText.assign(static_cast<const char *>(pArgs[3].data), pArgs[3].size);
			return TwNil();
		}
		if(Name == "draw.rect" && Count == 6)
			return TwNil();
		return TwError("invalid game call");
	}

	void Send(const char *pName, std::initializer_list<TwValue> Args = {})
	{
		if(m_Events.at(pName).Fire(Args.begin(), Args.size()).type == TW_ERROR)
		{
			if(!m_vLog.empty())
				std::fprintf(stderr, "%s\n", m_vLog.back().c_str());
			throw std::runtime_error(pName);
		}
	}
};

void TestMiniView(const std::filesystem::path &Root)
{
	SExample View(Root / "mini_view.luau", "mini.view");
	const auto Draw = [&] {
		View.m_vScene.clear();
		View.Send("hud.draw", {TwNumber(533), TwNumber(300)});
	};
	const auto &v = View.m_vScene;
	View.m_Connection = -1;
	Draw();
	Check(v.empty(), "no offline preview");
	View.m_Connection = 0;
	Draw();
	Check(v.size() == 9 && v[0] == 1 && v[1] == -1 && v[2] > 394 && v[3] == 10 && v[5] == 68, "top right follows dummy");
	Check(View.m_LastText.empty(), "no title or fallback when scene unavailable");
	View.m_Connection = 1;
	View.Send("options.changed", {TwString("corner"), TwNumber(4)});
	View.Send("options.changed", {TwString("size"), TwNumber(150)});
	View.Send("options.changed", {TwString("zoom"), TwNumber(220)});
	Draw();
	Check(v[0] == 0 && v[2] == 16 && v[3] == 188 && v[5] == 102 && v[6] == 2.2, "switched view keeps live player settings");
	View.Send("options.changed", {TwString("gap_x"), TwNumber(300)});
	View.Send("options.changed", {TwString("gap_y"), TwNumber(260)});
	View.Send("hud.draw", {TwNumber(375), TwNumber(300)});
	Check(v[2] >= 0 && v[2] + v[4] <= 375.001 && v[3] >= 0 && v[3] + v[5] <= 300, "bounds at 5:4");
}

void TestExamples(const std::filesystem::path &Root)
{
	SExample Comet(Root / "comet.luau", "example.comet");
	Comet.Send("frame", {TwNumber(0.01)});
	Comet.Send("world.before_players");
	Check(Comet.m_SpriteCount == 500 && Comet.m_ProbeCount > 0, "particle batch");
	Comet.Send("options.changed", {TwString("count"), TwNumber(682)});
	Comet.Send("frame", {TwNumber(0.01)});
	Comet.Send("world.before_players");
	Check(Comet.m_SpriteCount == 682 && Comet.m_ProbeCount == 2046, "resized particle buffers");
	Comet.Send("options.changed", {TwString("count"), TwNumber(1)});
	Comet.Send("world.before_players");
	Check(Comet.m_SpriteCount == 1, "shrinking drops old particles");
	Comet.m_aPlayer[7] = 0;
	Comet.m_SpriteCount = 0;
	Comet.Send("world.before_players");
	Check(Comet.m_SpriteCount == 0, "absent character");

	SExample Bubbles(Root / "bubbles.luau", "example.bubbles");
	Check(!Bubbles.m_Events.contains("chat.team") && !Bubbles.m_Events.contains("chat.whisper"), "private chat excluded");
	Bubbles.Send("chat.message", {TwNumber(1), TwString("你好")});
	Bubbles.Send("frame", {TwNumber(0.5)});
	Bubbles.Send("world.after_names");
	Check(Bubbles.m_LastText == "你好", "public chat display");
	Bubbles.m_LastText.clear();
	Bubbles.Send("session.reset");
	Bubbles.Send("world.after_names");
	Check(Bubbles.m_LastText.empty(), "chat reset");
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(-1), TwNumber(-1), TwBool(false), TwBool(false)});
	Check(Bubbles.m_Storage.empty(), "viewing options must not write");
	Bubbles.m_Measures = 0;
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(-1), TwNumber(-1), TwBool(false), TwBool(false)});
	Check(Bubbles.m_Measures == 1, "unchanged panel only measures the live preview");
	Bubbles.m_Measures = 0;
	Bubbles.Send("settings.draw", {TwNumber(680), TwNumber(400), TwNumber(-1), TwNumber(-1), TwBool(false), TwBool(false)});
	Check(Bubbles.m_Measures > 1, "layout changes invalidate button widths");
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(200), TwNumber(179), TwBool(true), TwBool(true)});
	Check(Bubbles.m_Storage["duration"] == "2", "click duration choice");
	Bubbles.Send("chat.message", {TwNumber(1), TwString("test")});
	Bubbles.Send("frame", {TwNumber(2.5)});
	Bubbles.m_LastText.clear();
	Bubbles.Send("world.after_names");
	Check(Bubbles.m_LastText.empty(), "new duration applies to the live script");

	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(200), TwNumber(225), TwBool(true), TwBool(true)});
	Check(Bubbles.m_Storage["font"] == "11", "bubble font change");
	Bubbles.m_FailWrite = true;
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(520), TwNumber(325), TwBool(true), TwBool(true)});
	Check(Bubbles.m_LastText == "写入失败，请重试。" && Bubbles.m_Storage["duration"] == "2", "show a failed write");
	Bubbles.m_FailWrite = false;
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(520), TwNumber(325), TwBool(true), TwBool(true)});
	Check(Bubbles.m_Storage["duration"] == "8" && Bubbles.m_Storage["font"] == "14", "reset bubble choices");

	SExample Stats(Root / "freeze_stats.luau", "freeze.stats");
	SExample Hud(Root / "freeze_hud.luau", "freeze.hud");
	Hud.m_Stats = Stats.m_Service;
	const auto Draw = [&] {
		Hud.m_LastText.clear();
		Hud.Send("hud.draw", {TwNumber(600), TwNumber(300)});
		return Hud.m_LastText;
	};
	Stats.Send("tick", {TwNumber(8), TwBool(0)});
	Stats.m_aPlayer[8] = 30;
	Stats.Send("tick", {TwNumber(9), TwBool(0)});
	Stats.Send("tick", {TwNumber(10), TwBool(0)});
	Check(Draw() == "掉水 1 次", "one freeze entry");
	Hud.Send("options.changed", {TwString("size"), TwNumber(19)});
	Hud.Send("options.changed", {TwString("left"), TwNumber(85)});
	Check(Draw() == "掉水 1 次" && Hud.m_FontSize == 19 && Hud.m_TextX == 85, "HUD styling retains count");
	Stats.m_Connection = 1;
	Stats.Send("tick", {TwNumber(11), TwBool(1)});
	Check(Draw() == "掉水 0 次", "dummy baseline");
	Stats.m_Connection = 0;
	Stats.Send("tick", {TwNumber(12), TwBool(1)});
	Check(Draw() == "掉水 1 次", "main count retained");
	Stats.m_aPlayer[12] = 0;
	Stats.Send("tick", {TwNumber(13), TwBool(0)});
	Check(Draw().empty(), "no fake count without data");
	Stats.Send("session.reset");
	Check(Draw().empty(), "stats reset");
	TestMiniView(Root);
	std::puts("Five example scripts passed with synthetic game events");
}
}
#endif
