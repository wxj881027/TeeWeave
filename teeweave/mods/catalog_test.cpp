#include "catalog.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace
{
namespace fs = std::filesystem;

void Check(bool Result, int Line)
{
	if(!Result)
		throw std::runtime_error("catalog check failed at line " + std::to_string(Line));
}
#define VERIFY_RESULT(Expr) Check((Expr), __LINE__)

class CFixture
{
	const fs::path m_Base = fs::current_path() / "tmp" / "tests";

public:
	const fs::path m_Root;
	tw::CCatalog m_Catalog;

	explicit CFixture(const char *pName) :
		m_Root(m_Base / ("catalog-" + std::to_string(GetCurrentProcessId()) + "-" + pName)),
		m_Catalog(m_Root)
	{
		fs::create_directories(m_Base);
		VERIFY_RESULT(fs::create_directory(m_Root));
		VERIFY_RESULT(m_Catalog.Refresh());
	}
	~CFixture()
	{
		std::error_code Error;
		if(m_Root.is_absolute() && m_Root.parent_path() == m_Base && m_Root.filename().wstring().starts_with(L"catalog-"))
			fs::remove_all(m_Root, Error);
	}
	void Install(const fs::path &File, std::string_view Text)
	{
		const auto Path = m_Root / "mods" / File;
		fs::create_directories(Path.parent_path());
		std::ofstream Out(Path, std::ios::binary);
		Out.write(Text.data(), static_cast<std::streamsize>(Text.size()));
		Out.close();
		VERIFY_RESULT(Out.good());
	}
	const tw::SMod &Mod(std::string_view Id) const
	{
		const auto *pMod = m_Catalog.Find(Id);
		VERIFY_RESULT(pMod != nullptr);
		return *pMod;
	}
};

void SingleFileDiscovery()
{
	CFixture F("single");
	auto &C = F.m_Catalog;
	F.Install("Speed.luau", "return 1");
	F.Install(L"\u62d6\u5c3e.luau", "return 2");
	F.Install("a.luau", "\xef\xbb\xbf--!strict\r\n-- id=author.stats\r\n-- name=Stats\r\nreturn 3");
	F.Install("unlisted.dll", "not a library");
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(C.Mods().size() == 3 && C.Order().size() == 3);
	VERIFY_RESULT(F.Mod("speed").m_Source == "return 1");
	VERIFY_RESULT(F.Mod("author.stats").m_Name == "Stats");
	VERIFY_RESULT(F.Mod("author.stats").m_Runtime == "luau");
	VERIFY_RESULT(!F.Mod("author.stats").m_Trusted);
	VERIFY_RESULT(C.SetEnabled("speed", false));
	tw::CCatalog Next(F.m_Root);
	VERIFY_RESULT(Next.Refresh());
	VERIFY_RESULT(!Next.Find("speed")->m_Enabled && Next.Order().size() == 2);
}

void MetadataAndRequiredPermissions()
{
	CFixture F("metadata");
	auto &C = F.m_Catalog;
	F.Install("repeat.luau", R"(--!strict
-- name=双击复读
-- description=双击按键，复读上一条公开消息。
-- parameters=双击间隔、显示时长
-- usage=先绑定按键，再在游戏内双击。
-- author=示例作者
-- tags=复读,公聊
-- category=聊天
-- actions=repeat.send|发送消息, repeat.clear|清空
-- texts=greeting|招呼
-- needs=timeout|chat.send
-- groups=timeout|发送规则
-- permissions=game.bind,chat.send
-- required=game.bind
-- conflicts=older.repeat
return 1
-- author=开头之后的注释无效)");
	F.Install("legacy.luau", "-- permissions=chat.send\nreturn 2");
	F.Install("listener.luau", "-- requires=repeat\nreturn");
	F.Install("bad.luau", "-- permissions=game.bind\n-- required=chat.send");
	F.Install("bad-action.luau", "-- actions=same|第一个,same|第二个");
	F.Install("bad-text.luau", "-- texts=../outside|路径");
	F.Install("bad-needs.luau", "-- needs=timeout|chat.send");
	F.Install("bad-group.luau", "-- groups=size|展示,");
	F.Install("bad-desc.luau", "-- description=" + std::string(1025, 'x'));
	VERIFY_RESULT(C.Refresh());
	const auto &Mod = F.Mod("repeat");
	VERIFY_RESULT(Mod.m_Valid && Mod.m_Description == "双击按键，复读上一条公开消息。");
	VERIFY_RESULT(Mod.m_Parameters == "双击间隔、显示时长");
	VERIFY_RESULT(Mod.m_Category == "聊天" && Mod.m_Tags == "复读,公聊" && Mod.m_Author == "示例作者");
	VERIFY_RESULT(Mod.m_Usage == "先绑定按键，再在游戏内双击。");
	VERIFY_RESULT(Mod.m_vActions.size() == 2 && Mod.m_vActions[1].first == "repeat.clear" && Mod.m_vActions[1].second == "清空");
	VERIFY_RESULT(Mod.m_vTexts.size() == 1 && Mod.m_vTexts[0].first == "greeting");
	VERIFY_RESULT(Mod.m_vNeeds.size() == 1 && Mod.m_vNeeds[0].second == "chat.send");
	VERIFY_RESULT(Mod.m_vGroups.size() == 1 && Mod.m_vGroups[0].second == "发送规则");
	VERIFY_RESULT(Mod.m_vConflicts.size() == 1 && Mod.m_vConflicts[0] == "older.repeat");
	VERIFY_RESULT(Mod.Required("game.bind") && !Mod.Required("chat.send") && Mod.MissingRequired());
	VERIFY_RESULT(!F.Mod("listener").m_Error.empty() && !F.Mod("legacy").MissingRequired());
	VERIFY_RESULT(C.Order().size() == 1 && C.Mods()[C.Order().front()].m_Id == "legacy");
	for(const char *pName : {"bad", "bad-action", "bad-text", "bad-needs", "bad-group", "bad-desc"})
		VERIFY_RESULT(!F.Mod(pName).m_Valid && !C.SetEnabled(pName, true));
	VERIFY_RESULT(!C.SetEnabled("repeat", true));
	VERIFY_RESULT(C.Review("repeat", Mod.m_Digest, {"game.bind"}, true) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 3 && !F.Mod("repeat").MissingRequired());
	VERIFY_RESULT(!F.Mod("repeat").Allows("chat.send") && F.Mod("listener").m_Error.empty());
}

void OptionImportMetadata()
{
	CFixture F("imports");
	F.Install("merged.luau", "-- imports=old.a|scale|a_scale, old.b|scale|b_scale, old.b|speed|a_scale\n");
	F.Install("package/manifest.ini", "id=package\nscript=init.luau\nimports=old.pet|skin|pet_skin\n");
	F.Install("package/init.luau", "return 1");
	F.Install("self.luau", "-- imports=self|clock|time");
	F.Install("path.luau", "-- imports=../secret|key|mode");
	F.Install("private.luau", "-- imports=old|tw.bindings|key");
	F.Install("repeat.luau", "-- imports=old|larger|scale,old|width|scale");
	F.Install("reuse.luau", "-- imports=old|width|x,old|width|y");
	F.Install("partial.luau", "-- imports=old|size|");
	F.Install("extra.luau", "-- imports=old|a|b|c");
	F.Install("trailing.luau", "-- imports=old|a|b,");
	F.Install("long.luau", "-- imports=old|" + std::string(49, 'k') + "|size");
	std::string Owners;
	for(int i = 0; i < 33; ++i)
		Owners += (i ? ",old." : "-- imports=old.") + std::to_string(i) + "|key|key";
	F.Install("owners.luau", Owners);
	std::string Mappings;
	for(int i = 0; i < 128; ++i)
	{
		const auto Key = "option_" + std::to_string(i);
		Mappings += (i ? "," : "-- imports=") + std::string("example.legacy.client|") + Key + "|" + Key;
	}
	F.Install("maximum.luau", Mappings);
	F.Install("overflow.luau", Mappings + ",example.legacy.client|last|last");
	VERIFY_RESULT(F.m_Catalog.Refresh() && F.m_Catalog.Order().size() == 3);
	VERIFY_RESULT(F.Mod("merged").m_Imports.at("old.b").at("a_scale") == "speed");
	VERIFY_RESULT(F.Mod("package").m_Imports.at("old.pet").at("pet_skin") == "skin");
	VERIFY_RESULT(F.Mod("maximum").m_Imports.at("example.legacy.client").size() == 128);
	for(const auto *pName : {"self", "path", "private", "repeat", "reuse", "partial", "extra", "trailing", "long", "owners", "overflow"})
		VERIFY_RESULT(!F.Mod(pName).m_Valid && !F.m_Catalog.SetEnabled(pName, true));
}

void AtomicPermissionReview()
{
	CFixture F("review");
	auto &C = F.m_Catalog;
	const std::string Script = "-- default=0\n-- permissions=input.read,chat.send,chat.team\n-- required=input.read,chat.send\n";
	F.Install("review.luau", Script);
	VERIFY_RESULT(C.Refresh());
	const auto Digest = F.Mod("review").m_Digest;
	const std::vector<std::string> vBoth{"input.read", "chat.send"};
	VERIFY_RESULT(!C.Review("review", Digest, {"chat.send"}, true));
	VERIFY_RESULT(!C.Review("review", Digest, {"input.read", "input.read"}, false));
	VERIFY_RESULT(!C.Review("review", Digest, {"input.read", "chat.send", "bad"}, true));
	VERIFY_RESULT(!C.Review("review", Digest.substr(0, 8), vBoth, true));
	VERIFY_RESULT(!C.ReviewNative("review", Digest, true));
	const HANDLE Lock = CreateFileW((F.m_Root / "policy/write.lock").c_str(), GENERIC_WRITE, 0, nullptr, OPEN_ALWAYS, 0, nullptr);
	VERIFY_RESULT(Lock != INVALID_HANDLE_VALUE);
	const bool BusySaved = C.Review("review", Digest, vBoth, true);
	CloseHandle(Lock);
	VERIFY_RESULT(!BusySaved && C.Refresh() && !F.Mod("review").m_Enabled && !F.Mod("review").Allows("input.read"));
	VERIFY_RESULT(C.Review("review", Digest, vBoth, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("review").m_Enabled && !F.Mod("review").MissingRequired() && !F.Mod("review").Allows("chat.team"));
	tw::CCatalog Other(F.m_Root);
	VERIFY_RESULT(Other.Refresh() && Other.Grant("review", "chat.send", false));
	// 旧弹窗不能把另一管理器刚撤销的权限重新授予。
	VERIFY_RESULT(!C.Review("review", Digest, vBoth, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("review").MissingRequired() && C.Order().empty());
	VERIFY_RESULT(C.Review("review", Digest, {"chat.team"}, false) && C.Refresh());
	VERIFY_RESULT(F.Mod("review").m_Enabled && !F.Mod("review").Allows("input.read") && F.Mod("review").Allows("chat.team"));
	F.Install("review.luau", Script + "return 2");
	VERIFY_RESULT(!C.Review("review", Digest, vBoth, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("review").MissingRequired() && !F.Mod("review").Allows("chat.team"));
}

void PackageReviewAndBinaryRuntime()
{
	CFixture F("package");
	auto &C = F.m_Catalog;
	const std::string Ini = "id=sample\nscript=main.luau\npermissions=game.bind\nrequired=game.bind\ndescription=按键演示\n";
	F.Install("plain/manifest.ini", Ini);
	F.Install("plain/main.luau", "return 1");
	const std::string Bytes("\x00\x61\x73\x6d\x01\x00\x00\x00", 8);
	F.Install("binary/manifest.ini", "id=binary\nscript=program.wasm\nruntime=example.runtime\nrequires=example.runtime");
	F.Install("binary/program.wasm", Bytes);
	F.Install("bad/manifest.ini", "id=blocked\nscript=program.wasm");
	F.Install("bad/program.wasm", Bytes);
	F.Install("loose.luau", Bytes);
	F.Install("loose.wasm", Bytes);
	F.Install("missing/manifest.ini", "id=missing\nscript=entry.wasm\nruntime=example.runtime");
	F.Install("missing/entry.wasm", Bytes);
	VERIFY_RESULT(C.Refresh() && C.Mods().size() == 5 && C.Order().empty());
	VERIFY_RESULT(F.Mod("binary").m_Source == Bytes && F.Mod("binary").m_Valid);
	VERIFY_RESULT(F.Mod("binary").Required("runtime.example.runtime") && F.Mod("binary").MissingRequired());
	VERIFY_RESULT(!F.Mod("missing").m_Valid && F.Mod("sample").m_Description == "按键演示");
	const auto Digest = F.Mod("sample").m_Digest;
	VERIFY_RESULT(C.Review("sample", Digest, {"game.bind"}, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("sample").Allows("game.bind"));
	F.Install("plain/manifest.ini", Ini + "author=另一来源\n");
	VERIFY_RESULT(!C.Review("sample", Digest, {"game.bind"}, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("sample").m_Digest != Digest && F.Mod("sample").MissingRequired());
}

void ReviewedLibraryRequiresMatchingManifest()
{
	CFixture F("dll-review");
	auto &C = F.m_Catalog;
	const std::string Ini = "id=native\nlibrary=plugin.dll\ndefault=0\npermissions=input.read\n";
	F.Install("native/manifest.ini", Ini);
	F.Install("native/plugin.dll", "library");
	VERIFY_RESULT(C.Refresh());
	const auto Digest = F.Mod("native").m_Digest;
	VERIFY_RESULT(!C.Review("native", Digest, {"input.read"}, true));
	VERIFY_RESULT(!C.ReviewNative("native", Digest.substr(0, 10), true));
	F.Install("native/manifest.ini", Ini + "replaces=map\n");
	VERIFY_RESULT(!C.ReviewNative("native", Digest, true) && C.Refresh());
	VERIFY_RESULT(!F.Mod("native").m_Enabled && !F.Mod("native").m_Trusted);
	VERIFY_RESULT(C.ReviewNative("native", Digest, true) && C.Refresh());
	VERIFY_RESULT(F.Mod("native").m_Enabled && F.Mod("native").m_Trusted && F.Mod("native").Allows("input.read"));
	VERIFY_RESULT(C.Selected("map") == "native");
	F.Install("native/manifest.ini", Ini);
	VERIFY_RESULT(C.Refresh() && !F.Mod("native").m_Trusted && !F.Mod("native").Allows("input.read"));
	VERIFY_RESULT(C.ReviewNative("native", Digest, true) && C.Refresh());
	VERIFY_RESULT(C.ReviewNative("native", Digest, false) && C.Refresh());
	VERIFY_RESULT(!F.Mod("native").m_Trusted && !F.Mod("native").m_Enabled && !F.Mod("native").Allows("input.read"));
}

void DependencyOrderingAndFailures()
{
	CFixture F("deps");
	auto &C = F.m_Catalog;
	F.Install("a.luau", "-- requires=z");
	F.Install("z.luau", "-- requires=q");
	F.Install("q.luau", "return");
	F.Install("cycle1.luau", "-- requires=cycle2");
	F.Install("cycle2.luau", "-- requires=cycle1");
	F.Install("missing.luau", "-- requires=unavailable");
	F.Install("duplicate.luau", "-- id=dupe");
	F.Install("dupe.luau", "return");
	F.Install("blocked.luau", "-- requires=dupe");
	VERIFY_RESULT(C.Refresh() && C.Order().size() == 3);
	VERIFY_RESULT(C.Mods()[C.Order()[0]].m_Id == "q");
	VERIFY_RESULT(C.Mods()[C.Order()[1]].m_Id == "z");
	VERIFY_RESULT(C.Mods()[C.Order()[2]].m_Id == "a");
	VERIFY_RESULT(!C.Find("dupe") && !C.SetEnabled("dupe", true));
	VERIFY_RESULT(!F.Mod("missing").m_Error.empty());
	VERIFY_RESULT(!F.Mod("cycle2").m_Error.empty());
	VERIFY_RESULT(!F.Mod("blocked").m_Error.empty());
	VERIFY_RESULT(C.SetEnabled("q", false) && C.Refresh() && C.Order().empty());
}

void ReplacementSelection()
{
	CFixture F("replace");
	auto &C = F.m_Catalog;
	F.Install("one.luau", "-- replaces=hud,scoreboard");
	F.Install("two.luau", "-- replaces=scoreboard");
	VERIFY_RESULT(C.Refresh() && C.Order().size() == 2);
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Selected("hud") == "one");
	VERIFY_RESULT(!C.Select("hud", "two"));
	VERIFY_RESULT(C.Select("scoreboard", "two") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "two");
	VERIFY_RESULT(C.SetEnabled("two", false) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Selected("hud") == "one");
	VERIFY_RESULT(C.SetEnabled("two", true) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "two");
	VERIFY_RESULT(C.Select("scoreboard", "") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty() && C.Order().size() == 2);
	VERIFY_RESULT(C.SetEnabled("two", false) && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard").empty());
	VERIFY_RESULT(C.ResetSelection("scoreboard") && C.Refresh());
	VERIFY_RESULT(C.Selected("scoreboard") == "one");
}

void ConcurrentManagersKeepIndependentChanges()
{
	CFixture F("managers");
	auto &C = F.m_Catalog;
	F.Install("keys.luau", "-- permissions=input.action");
	F.Install("draw.luau", "return 1");
	tw::CCatalog Other(F.m_Root);
	VERIFY_RESULT(C.Refresh() && Other.Refresh());
	VERIFY_RESULT(C.Grant("keys", "input.action", true));
	VERIFY_RESULT(Other.SetEnabled("draw", false));
	VERIFY_RESULT(C.Refresh() && F.Mod("keys").Allows("input.action") && !F.Mod("draw").m_Enabled);
}

void PermissionRevocationAndUpdates()
{
	CFixture F("grant");
	auto &C = F.m_Catalog;
	const std::string Source = "-- permissions=chat.private, input.action\nreturn 1";
	F.Install("clock.luau", Source);
	F.Install("other.luau", Source);
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(!F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(!C.Grant("clock", "network", true));
	VERIFY_RESULT(C.Grant("clock", "input.action", true) && C.Refresh());
	VERIFY_RESULT(F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(!F.Mod("clock").Allows("chat.private"));
	VERIFY_RESULT(!F.Mod("other").Allows("input.action"));
	VERIFY_RESULT(C.Grant("clock", "input.action", false) && C.Refresh());
	VERIFY_RESULT(!F.Mod("clock").Allows("input.action"));
	VERIFY_RESULT(C.Grant("clock", "input.action", true));
	F.Install("clock.luau", Source + "0");
	VERIFY_RESULT(C.Refresh() && !F.Mod("clock").Allows("input.action"));
}

void NativeTrustIsContentBound()
{
	CFixture F("native");
	auto &C = F.m_Catalog;
	F.Install("demo/manifest.ini", "[mod]\nid=test.native\nlibrary=sample.dll\nbuild=dev-1\n");
	F.Install("demo/sample.dll", "abc");
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	const auto Digest = F.Mod("test.native").m_Digest;
	VERIFY_RESULT(Digest == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
	VERIFY_RESULT(!C.Trust("test.native", Digest.substr(0, 8)));
	VERIFY_RESULT(C.Trust("test.native", Digest) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 1 && F.Mod("test.native").m_Trusted);
	VERIFY_RESULT(F.Mod("test.native").m_Build == "dev-1");
	F.Install("demo/sample.dll", "changed");
	VERIFY_RESULT(C.LoadNative(F.Mod("test.native")) == nullptr);
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	VERIFY_RESULT(!F.Mod("test.native").m_Trusted);
	VERIFY_RESULT(!C.Trust("test.native", Digest));
}

void ThirdPartyRuntimeGrant()
{
	CFixture F("runtime");
	auto &C = F.m_Catalog;
	F.Install("lang/manifest.ini", "id=lang\nlibrary=lang.dll");
	F.Install("lang/lang.dll", "placeholder");
	F.Install("widget/manifest.ini", "id=widget\nscript=init.js\nruntime=lang\nrequires=lang");
	F.Install("widget/init.js", "const x = 1");
	VERIFY_RESULT(C.Refresh() && C.Order().empty());
	VERIFY_RESULT(C.Trust("lang", F.Mod("lang").m_Digest) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 1 && !F.Mod("widget").m_Error.empty());
	VERIFY_RESULT(C.Grant("widget", "runtime.lang", true) && C.Refresh());
	VERIFY_RESULT(C.Order().size() == 2 && C.Mods()[C.Order()[1]].m_Id == "widget");
	VERIFY_RESULT(C.Trust("lang", "") && C.Refresh() && C.Order().empty());
}

void StorageIsolationAndQuota()
{
	CFixture F("storage");
	auto &C = F.m_Catalog;
	F.Install("one.luau", "return");
	F.Install("two.luau", "return");
	VERIFY_RESULT(C.Refresh());
	const std::string Value("a\0b\n=42", 7);
	std::string Out;
	VERIFY_RESULT(C.Write("one", "score", Value));
	VERIFY_RESULT(C.Read("one", "score", Out) && Out == Value);
	VERIFY_RESULT(!C.Read("two", "score", Out) && Out.empty());
	VERIFY_RESULT(!C.Write("one", "../policy/mods.ini", "overwritten"));
	VERIFY_RESULT(!C.Write("one", "too-big", std::string(65537, 'x')));
	VERIFY_RESULT(C.Write("one", "other", std::string(40000, 'x')));
	VERIFY_RESULT(!C.Write("one", "more", std::string(40000, 'y')));
	VERIFY_RESULT(C.Refresh() && C.Read("one", "score", Out) && Out == Value);
	F.Install("one.luau", "return 2");
	VERIFY_RESULT(C.Refresh() && !C.Read("one", "score", Out));
}

void RejectUntrustedPathsAndBytecode()
{
	CFixture F("invalid");
	auto &C = F.m_Catalog;
	F.Install("escape/manifest.ini", "id=escape\nlibrary=../demo.dll");
	F.Install("demo.dll", "not trusted");
	F.Install("double/manifest.ini", "id=double\nscript=a.luau\nlibrary=demo.dll");
	F.Install("bad.luau", "-- id=../bad\n");
	F.Install("binary.luau", std::string_view("a\0b", 3));
	F.Install("clean.luau", "return");
	VERIFY_RESULT(C.Refresh());
	VERIFY_RESULT(C.Mods().size() == 5 && C.Order().size() == 1);
	VERIFY_RESULT(C.Mods()[C.Order()[0]].m_Id == "clean");
}

void LoadTrustedFixture(const fs::path &Dll)
{
	CFixture F("load");
	auto &C = F.m_Catalog;
	F.Install("demo/manifest.ini", "id=demo\nlibrary=sample.dll");
	fs::copy_file(Dll, F.m_Root / "mods/demo/sample.dll");
	VERIFY_RESULT(C.Refresh() && !C.LoadNative(F.Mod("demo")));
	VERIFY_RESULT(C.Trust("demo", F.Mod("demo").m_Digest) && C.Refresh());
	auto *pModule = static_cast<HMODULE>(C.LoadNative(F.Mod("demo")));
	VERIFY_RESULT(pModule);
	VERIFY_RESULT(FreeLibrary(pModule) != 0);
	VERIFY_RESULT(C.Trust("demo", "") && !C.LoadNative(F.Mod("demo")));
}
}

int main(int argc, char **argv)
{
	try
	{
		SingleFileDiscovery();
		MetadataAndRequiredPermissions();
		OptionImportMetadata();
		AtomicPermissionReview();
		PackageReviewAndBinaryRuntime();
		ReviewedLibraryRequiresMatchingManifest();
		DependencyOrderingAndFailures();
		ReplacementSelection();
		ConcurrentManagersKeepIndependentChanges();
		PermissionRevocationAndUpdates();
		NativeTrustIsContentBound();
		ThirdPartyRuntimeGrant();
		StorageIsolationAndQuota();
		RejectUntrustedPathsAndBytecode();
		if(argc == 2)
			LoadTrustedFixture(argv[1]);
		std::cout << "catalog checks passed (" << (argc == 2 ? 15 : 14) << ")\n";
	}
	catch(const std::exception &Error)
	{
		std::cerr << Error.what() << '\n';
		return 1;
	}
	return 0;
}
