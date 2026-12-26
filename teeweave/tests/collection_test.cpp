#include <game/button.h>
#include <game/filters.h>
#include <game/mask.h>
#include <game/request.h>

#include <lua.h>
#include <luacode.h>
#include <lualib.h>

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string_view>

namespace
{
namespace fs = std::filesystem;

void Check(bool Condition, const char *pMessage)
{
	if(!Condition)
		throw std::runtime_error(pMessage);
}

void LocalSounds()
{
	tw::SLocalSounds Local;
	Check(!Local.NearHammer(0, 0), "no hammer swing");
	Local.m_aHits[1] = {true, 200.f, 300.f};
	Check(Local.NearHammer(200.f, 396.f), "near dummy");
	Check(!Local.NearHammer(200.f, 397.f), "unrelated hammer");
	Local.m_aHits[0] = {true, 205.f, 495.f};
	Check(Local.NearHammer(210.f, 435.f) && Local.NearHammer(190.f, 280.f), "two simultaneous swings");
}

void Fire()
{
	// 两条连接保持各自的按键计数器。只测试服务器可见的边沿和手动按键交叠。
	tw::CButtonOverlay First, Second;
	const auto Next = [](tw::CButtonOverlay &Button, int Raw, bool Request) {
		Button.Apply(Raw, Request, 63);
		return Raw;
	};
	Check(Next(First, 62, false) == 62, "no request");
	Check(Next(First, 62, true) == 63 && Next(First, 62, true) == 63, "one press");
	Check(Next(Second, 12, false) == 12, "other connection unchanged");
	Check(Next(First, 62, false) == 0 && Next(First, 62, false) == 0, "disable at wrap");
	Check(Next(First, 63, false) == 1 && Next(First, 0, false) == 2, "physical press and release");
	Check(Next(First, 0, true) == 3 && Next(First, 1, true) == 3, "overlap");
	Check(Next(First, 1, false) == 3 && Next(First, 2, false) == 4, "do not release manual press");
	Check(Next(Second, 12, true) == 13 && Next(Second, 13, false) == 13, "change owner of held press");
	Check(Next(Second, 14, false) == 14, "manual release after swap");
	for(int n = 1; n <= 32; n++)
	{
		Check(Next(Second, 14, true) == ((13 + 2 * n) & 63), "loop press");
		Check(Next(Second, 14, false) == ((14 + 2 * n) & 63), "loop release");
	}
	Check(Second.Empty(), "counter returns to original phase");
}

void Requests()
{
	struct SFixture
	{
		bool Active(std::string_view Id) const { return Id != "failed"; }
	} Host;
	tw::CFilterRequests Requests;
	const auto Jump = tw::FilterBit(tw::EFilter::JUMP);
	const auto Death = tw::FilterBit(tw::EFilter::DEATH);
	Check(!Requests.Add(nullptr, Jump) && !Requests.Add("first", 0), "reject missing requester or category");
	Requests.Add("first", Jump);
	Requests.Add("first", Death);
	Requests.Add("second", Death);
	Requests.Add("failed", tw::FilterBit(tw::EFilter::SOUND_FLAG));
	Check(Requests.Resolve(Host) == (Jump | Death), "only active filters contribute");
	Requests.Clear();
	Requests.Add("second", Death);
	Check(Requests.Resolve(Host) == Death, "one overlapping filter remains");
	Requests.Clear();
	Check(Requests.Resolve(Host) == 0, "restored");
	std::string Masked;
	tw::CChatMask Mask("A锤中B");
	Check(!Mask.Add("first", 2, 4, 0) && !Mask.Add("first", 0, 6, 1), "partial UTF-8");
	Check(!Mask.Add("first", 3, 99, 0), "outside text");
	Check(Mask.Add("first", 1, 7, 0) && Mask.Add("failed", 0, 8, 2), "mask range");
	Mask.Render(Host, Masked);
	Check(Masked == "A*B", "failed filter ignored");
	Check(Mask.Add("second", 1, 7, 1), "whole characters");
	Mask.Render(Host, Masked);
	Check(Masked == "A**B", "per code point");
	Check(Mask.Add("third", 4, 7, 2), "bytes");
	Mask.Render(Host, Masked);
	Check(Masked == "A****B", "overlap");
	tw::CRequest<int> Request;
	Check(Request.Resolve(Host, 9) == 9, "unused");
	Check(!Request.Set(nullptr, 1), "no owner");
	Check(Request.Set("first", 1) && Request.Set("first", 2), "same owner");
	Check(Request.Resolve(Host, 9) == 2, "update");
	Check(Request.Set("second", 2) && !Request.Set("third", 1), "conflict");
	Check(!Request.Set("first", 3) && Request.Resolve(Host, 9) == 9, "conflict keeps original");
	Request.Clear();
	Check(Request.Set("failed", 1) && Request.Resolve(Host, 9) == 9, "callback failed");
	Request.Clear();
	Check(Request.Set("new", -1) && Request.Resolve(Host, 0) == -1, "next sample");
	Request.Clear();
	Check(Request.Set("failed", 7) && Request.Set("second", 7), "same proposal");
	Check(Request.Resolve(Host, 9) == 7, "surviving owner of identical value");
	std::string Notified;
	Request.ForEachActive(Host, [&](const std::string &Owner) { Notified += Owner; });
	Check(Notified == "second", "only the active requester is notified");
	Request.Clear();
	Check(Request.Set("first", 3) && !Request.Set("failed", 4), "tentative conflict");
	Check(Request.Resolve(Host, 9) == 3, "failed owner cannot veto");
	Request.Clear();
	Check(Request.Set("first", 3) && Request.Set("second", 3), "identical votes");
	Check(!Request.Set("first", 1) && Request.Resolve(Host, 9) == 9, "second vote still exists");
	Check(Request.Set("second", 1) && Request.Resolve(Host, 9) == 1, "last proposal per owner");
	Request.Clear();
	Check(Request.Set("first", 1) && Request.Set("second", 1) && Request.Set("third", 1), "three votes");
	Check(!Request.Set("second", 5) && Request.Resolve(Host, 9) == 9, "middle owner changes vote");
	Request.Clear();
	Check(Request.Resolve(Host, 9) == 9, "no carry into next sample");
}

// 测试脚本在独立的 Luau VM 中接收固定时钟、快照和输入，真实宿主与权限另走进程测试。
void Load(lua_State *pLua, const fs::path &File, bool Plugin)
{
	std::ifstream In(File, std::ios::binary);
	Check(In.good(), "scenario file unavailable");
	std::ostringstream Code;
	if(Plugin)
		Code << "return function(weave)\n";
	Code << In.rdbuf();
	if(Plugin)
		Code << "\nend\n";
	const std::string Source = Code.str();
	size_t Size;
	std::unique_ptr<char, decltype(&std::free)> Bytes(luau_compile(Source.data(), Source.size(), nullptr, &Size), std::free);
	Check(Bytes != nullptr, "Luau allocation");
	const std::string Name = "@" + File.parent_path().filename().string() + "/" + File.filename().string();
	if(luau_load(pLua, Name.c_str(), Bytes.get(), Size, 0) != 0 || lua_pcall(pLua, 0, Plugin ? 1 : 0, 0) != 0)
		throw std::runtime_error(lua_tostring(pLua, -1));
}

void Scenarios(const fs::path &Folder, const fs::path &Suite)
{
	std::unique_ptr<lua_State, decltype(&lua_close)> Lua(luaL_newstate(), lua_close);
	lua_State *pLua = Lua.get();
	Check(pLua != nullptr, "VM");
	luaL_openlibs(pLua);
	luaL_sandbox(pLua);
	luaL_sandboxthread(pLua);
	lua_newtable(pLua);
	int Loaded = 0;
	for(const auto &Entry : fs::recursive_directory_iterator(Folder))
	{
		const auto &File = Entry.path();
		if(!Entry.is_regular_file() || File.extension() != ".luau")
			continue;
		Load(pLua, File, true);
		const auto Key = File.parent_path().filename().string() + "/" + File.stem().string();
		lua_setfield(pLua, -2, Key.c_str());
		++Loaded;
	}
	Check(Loaded > 0, "empty plugin collection");
	lua_setglobal(pLua, "plugins");
	Load(pLua, Suite.parent_path() / "fixture.luau", false);
	Load(pLua, Suite, false);
	std::cout << "Passed " << Suite.filename().string() << "\n";
}
}

int main(int argc, char **ppArgv)
{
	try
	{
		Check(argc >= 3, "collection and suites required");
		Fire();
		LocalSounds();
		Requests();
		for(int i = 2; i < argc; ++i)
			Scenarios(ppArgv[1], ppArgv[i]);
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::cerr << Error.what() << "\n";
		return 1;
	}
}
