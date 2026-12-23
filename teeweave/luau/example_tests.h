#ifndef TEEWEAVE_LUAU_EXAMPLE_TESTS_H
#define TEEWEAVE_LUAU_EXAMPLE_TESTS_H

#include "runtime_fixture.h"

namespace
{
// 以实际分发的四个单文件脚本驱动 VM。游戏输入为合成快照，绘制端只记录参数。
struct SExample : SHost
{
	double m_aPlayer[13] = {100, 200, 0, 0, 0, 0, 0, 1, 0, 0, 100, 200, 1};
	int m_Connection = 0;
	size_t m_ProbeCount = 0;
	size_t m_SpriteCount = 0;
	std::string m_LastText;
	std::map<std::string, std::string> m_Storage;
	SHandler m_Stats;

	SExample(const std::filesystem::path &Path, const char *pId)
	{
		m_Api.id = pId;
		m_Api.describe = [](void *, size_t Index) -> const TwDescriptor * {
			static constexpr TwDescriptor s_aEntries[] = {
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
		if(Name == "storage.read" && Count == 1 && pArgs[0].type == TW_STRING)
		{
			const auto It = m_Storage.find(std::string(static_cast<const char *>(pArgs[0].data), pArgs[0].size));
			return It == m_Storage.end() ? TwNil() : TwString(It->second.c_str());
		}
		if(Name == "storage.write" && Count == 2 && pArgs[0].type == TW_STRING && pArgs[1].type == TW_STRING)
		{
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
			static constexpr double s_aSize[] = {30, 10};
			return TwNumbers(s_aSize, 2);
		}
		if(Name == "draw.text" && Count == 5 && pArgs[3].type == TW_STRING)
		{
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

void TestExamples(const std::filesystem::path &Root)
{
	SExample Comet(Root / "comet.luau", "example.comet");
	Comet.Send("frame", {TwNumber(0.01)});
	Comet.Send("world.before_players");
	Check(Comet.m_SpriteCount == 500 && Comet.m_ProbeCount > 0, "particle batch");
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
	Bubbles.Send("settings.draw", {TwNumber(640), TwNumber(400), TwNumber(200), TwNumber(179), TwBool(true), TwBool(true)});
	Check(Bubbles.m_Storage["duration"] == "2", "click duration choice");
	Bubbles.Send("chat.message", {TwNumber(1), TwString("test")});
	Bubbles.Send("frame", {TwNumber(2.5)});
	Bubbles.m_LastText.clear();
	Bubbles.Send("world.after_names");
	Check(Bubbles.m_LastText.empty(), "new duration applies to the live script");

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
	std::puts("Four example scripts passed with synthetic game events");
}
}
#endif
