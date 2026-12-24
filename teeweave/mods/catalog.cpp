#include "catalog.h"
#include "files.h"

#include <algorithm>
#include <functional>

namespace tw
{
namespace
{
using TTable = std::map<std::string, std::string, std::less<>>;
using TPath = std::filesystem::path;

constexpr size_t MAX_SOURCE = 1024 * 1024;
constexpr size_t MAX_STORAGE = 64 * 1024;
constexpr size_t MAX_KEYS = 128;
constexpr size_t MAX_POLICY = 4 * 1024 * 1024;
constexpr size_t MAX_MODS = 512;

bool Contains(const std::vector<std::string> &vItems, std::string_view Item)
{
	return std::find(vItems.begin(), vItems.end(), Item) != vItems.end();
}

std::string_view Trim(std::string_view Text)
{
	const auto First = Text.find_first_not_of(" \t\r");
	if(First == Text.npos)
		return {};
	return Text.substr(First, Text.find_last_not_of(" \t\r") - First + 1);
}

bool Token(std::string_view Text, size_t Max = 64)
{
	return !Text.empty() && Text.size() <= Max && Text.front() != '.' && Text.back() != '.' &&
		Text.find("..") == Text.npos && Text.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_.-") == Text.npos;
}

bool KeyValid(std::string_view Text)
{
	return !Text.empty() && Text.size() <= 64 && Text.front() != '.' && Text.find("..") == Text.npos &&
		Text.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-") == Text.npos;
}

bool List(std::string_view Text, std::vector<std::string> &vOut, size_t Max = 64)
{
	while(!Text.empty())
	{
		const auto Comma = Text.find(',');
		const auto Item = Trim(Text.substr(0, Comma));
		if(!Token(Item, Max) || vOut.size() >= 64 || Contains(vOut, Item))
			return false;
		vOut.emplace_back(Item);
		if(Comma == Text.npos)
			break;
		Text.remove_prefix(Comma + 1);
	}
	return true;
}

std::string_view NextLine(std::string_view &Text)
{
	const auto Newline = Text.find('\n');
	const auto Line = Text.substr(0, Newline);
	Text.remove_prefix(Newline == Text.npos ? Text.size() : Newline + 1);
	return Trim(Line);
}

bool Utf8Text(std::string_view Text)
{
	return Text.find('\0') == Text.npos && (Text.empty() ||
		MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, Text.data(), static_cast<int>(Text.size()), nullptr, 0) > 0);
}

void StripBom(std::string &Text)
{
	if(Text.starts_with("\xef\xbb\xbf"))
		Text.erase(0, 3);
}

// 无清单时只识别开头的单行注释，不能用注释把源文件改成 DLL 入口。
bool ParseMetadata(std::string_view Text, bool ScriptHeader, TTable &Out)
{
	while(!Text.empty())
	{
		auto Line = NextLine(Text);
		if(Line.empty())
			continue;
		if(ScriptHeader)
		{
			if(!Line.starts_with("--"))
				break;
			Line = Trim(Line.substr(2));
		}
		else if(Line == "[mod]" || Line.front() == '#' || Line.front() == ';')
			continue;
		const auto Equal = Line.find('=');
		const auto Key = Trim(Line.substr(0, Equal));
		const bool Common = Key == "id" || Key == "name" || Key == "version" || Key == "requires" ||
			Key == "permissions" || Key == "replaces" || Key == "default" || Key == "build";
		if(ScriptHeader && (!Common || Equal == Line.npos))
			continue;
		if(Equal == Line.npos || (!Common && Key != "library" && Key != "script" && Key != "runtime"))
			return false;
		const auto Value = Trim(Line.substr(Equal + 1));
		if(Value.empty() || Value.size() > 4096 || !Out.emplace(Key, Value).second)
			return false;
	}
	return true;
}

std::string Metadata(SMod &Mod, const TPath &Entry, bool Package)
{
	TTable Fields;
	if(Package)
	{
		std::string Ini;
		if(!files::Directory(Entry) || !files::Read(Entry / "manifest.ini", 16 * 1024, Ini) || !Utf8Text(Ini))
			return "cannot read manifest.ini";
		StripBom(Ini);
		if(!ParseMetadata(Ini, false, Fields) || !Fields.contains("id") || Fields.contains("library") == Fields.contains("script"))
			return "manifest needs id and exactly one library or script";
		Mod.m_Native = Fields.contains("library");
		const auto &EntryName = Fields[Mod.m_Native ? "library" : "script"];
		if(!KeyValid(EntryName) || EntryName.back() == '.' || (Mod.m_Native && !EntryName.ends_with(".dll")))
			return "invalid entry file name";
		Mod.m_Path = Entry / EntryName;
		if(Fields.contains("runtime"))
			Mod.m_Runtime = Fields["runtime"];
	}
	else
		Mod.m_Path = Entry;

	if(Mod.m_Native)
	{
		if(Fields.contains("runtime"))
			return "native library cannot request a script runtime";
		Mod.m_Runtime.clear();
		auto File = files::Open(Mod.m_Path);
		if(!File)
			return "cannot open native library";
		Mod.m_Digest = files::Sha256({}, File.get());
	}
	else
	{
		if(!files::Read(Mod.m_Path, MAX_SOURCE, Mod.m_Source) || !Utf8Text(Mod.m_Source))
			return "expected UTF-8 script source up to 1 MiB";
		StripBom(Mod.m_Source);
		if(!Package && !ParseMetadata(Mod.m_Source, true, Fields))
			return "invalid script header";
		if(!Token(Mod.m_Runtime))
			return "invalid runtime";
		Mod.m_Digest = files::Sha256(Mod.m_Source);
	}
	if(Mod.m_Digest.empty())
		return "cannot hash entry";

	if(!Fields.contains("id"))
	{
		const auto Name = Entry.stem().u8string();
		std::string Id(Name.begin(), Name.end());
		for(char &C : Id)
			if(C >= 'A' && C <= 'Z')
				C = static_cast<char>(C - 'A' + 'a');
		if(!Token(Id))
		{
			// 中文文件名也可以直接作为单文件 Mod 使用。
			const auto Digest = files::Sha256(Id);
			if(Digest.empty())
				return "cannot hash filename";
			Id = "local." + Digest.substr(0, 24);
		}
		Fields["id"] = Id;
		if(!Fields.contains("name"))
			Fields["name"].assign(Name.begin(), Name.end());
	}
	if(!Token(Fields["id"]))
		return "invalid mod id";
	if(Fields["id"] == "luau" || Fields["id"] == "teeweave")
		return "reserved mod id";
	Mod.m_Id = Fields["id"];
	Mod.m_Name = Fields.contains("name") ? Fields["name"] : Mod.m_Id;
	Mod.m_Version = Fields["version"];
	Mod.m_Build = Fields["build"];
	for(const auto *pText : {&Mod.m_Name, &Mod.m_Version, &Mod.m_Build})
		if(pText->size() > 160 || std::any_of(pText->begin(), pText->end(), [](unsigned char C) { return C < 32 || C == 127; }))
		{
			Mod.m_Name = Mod.m_Id;
			Mod.m_Version.clear();
			Mod.m_Build.clear();
			return "invalid mod metadata";
		}
	if(Fields.contains("default") && Fields["default"] != "0" && Fields["default"] != "1")
		return "default must be 0 or 1";
	Mod.m_Enabled = Fields["default"] != "0";
	if(!List(Fields["requires"], Mod.m_vRequires) || !List(Fields["permissions"], Mod.m_vPermissions, 96) ||
		!List(Fields["replaces"], Mod.m_vReplaces))
		return "invalid requires, permissions or replaces list";
	if(!Mod.m_Native && Mod.m_Runtime != "luau")
	{
		if(!Contains(Mod.m_vRequires, Mod.m_Runtime))
			return "runtime must be a declared dependency";
		const std::string Permission = "runtime." + Mod.m_Runtime;
		if(!Contains(Mod.m_vPermissions, Permission))
			Mod.m_vPermissions.push_back(Permission);
	}
	return {};
}

std::string Get(const TTable &Table, const std::string &Key)
{
	const auto Found = Table.find(Key);
	return Found == Table.end() ? std::string{} : Found->second;
}

// 策略与存储使用不同的根目录，存储值编码后不能注入其他记录。
bool LoadTable(const TPath &Path, TTable &Table, size_t Limit)
{
	std::string Data;
	if(GetFileAttributesW(Path.c_str()) == INVALID_FILE_ATTRIBUTES)
		return GetLastError() == ERROR_FILE_NOT_FOUND;
	if(!files::Read(Path, Limit, Data))
		return false;
	std::string_view Remaining = Data;
	while(!Remaining.empty())
	{
		const auto Line = NextLine(Remaining);
		const auto Equal = Line.find('=');
		if(Equal == Line.npos || Equal == 0 || !Table.emplace(Line.substr(0, Equal), Line.substr(Equal + 1)).second)
			return false;
	}
	return true;
}

bool StoreTable(const TPath &Path, const TTable &Table, size_t Limit)
{
	std::string Data;
	for(const auto &[Key, Value] : Table)
	{
		Data.append(Key).append("=").append(Value).append("\n");
		if(Data.size() > Limit)
			return false;
	}
	return files::Replace(Path, Data);
}
} // namespace

bool SMod::Allows(std::string_view Permission) const
{
	return Permission.empty() || Contains(m_vGranted, Permission);
}

TPath CCatalog::DefaultRoot()
{
	std::wstring Path(32768, L'\0');
	const DWORD Size = GetModuleFileNameW(nullptr, Path.data(), static_cast<DWORD>(Path.size()));
	if(!Size || Size >= Path.size())
		return {};
	Path.resize(Size);
	return TPath(Path).parent_path() / "TeeWeave";
}

CCatalog::CCatalog(const TPath &Root) :
	m_Root(Root.empty() ? TPath{} : std::filesystem::absolute(Root).lexically_normal())
{
}

bool CCatalog::Refresh()
{
	m_Error.clear();
	m_vMods.clear();
	m_vOrder.clear();
	m_Policy.clear();
	m_Selections.clear();
	if(m_Root.empty())
	{
		m_Error = "missing mod root";
		return false;
	}
	try
	{
		for(const auto &Dir : {m_Root, m_Root / "mods", m_Root / "policy", m_Root / "storage"})
		{
			std::filesystem::create_directories(Dir);
			if(!files::Directory(Dir))
			{
				m_Error = "unsafe mod directory";
				return false;
			}
		}
		if(!LoadTable(m_Root / "policy" / "mods.ini", m_Policy, MAX_POLICY))
		{
			m_Error = "cannot read mod policy";
			return false;
		}
		size_t TotalSource = 0;
		for(const auto &Entry : std::filesystem::directory_iterator(m_Root / "mods"))
		{
			const auto &Path = Entry.path();
			const bool Package = files::Directory(Path);
			if(Package ? GetFileAttributesW((Path / "manifest.ini").c_str()) == INVALID_FILE_ATTRIBUTES : Path.extension() != ".luau")
				continue;
			if(m_vMods.size() >= MAX_MODS)
			{
				m_Error = "mod count exceeds 512";
				return false;
			}
			auto &Mod = m_vMods.emplace_back();
			Mod.m_Path = Path;
			Mod.m_Error = Metadata(Mod, Path, Package);
			TotalSource += Mod.m_Source.size();
			if(TotalSource > 32 * MAX_SOURCE)
			{
				m_Error = "total script source exceeds 32 MiB";
				return false;
			}
		}
		Resolve();
		return true;
	}
	catch(const std::filesystem::filesystem_error &)
	{
		m_Error = "cannot scan mod directories";
		return false;
	}
}

void CCatalog::Resolve()
{
	std::sort(m_vMods.begin(), m_vMods.end(), [](const SMod &A, const SMod &B) {
		return A.m_Id == B.m_Id ? A.m_Path < B.m_Path : A.m_Id < B.m_Id;
	});
	std::map<std::string, size_t, std::less<>> Index;
	for(size_t i = 0; i < m_vMods.size(); ++i)
	{
		auto &Mod = m_vMods[i];
		if(Mod.m_Id.empty())
			continue;
		const auto [Found, Unique] = Index.emplace(Mod.m_Id, i);
		if(!Unique)
		{
			Mod.m_Error = "duplicate mod id";
			m_vMods[Found->second].m_Error = Mod.m_Error;
			continue;
		}
		if(!Mod.m_Error.empty())
			continue;
		const auto Enabled = Get(m_Policy, "enabled:" + Mod.m_Id);
		if(!Enabled.empty())
			Mod.m_Enabled = Enabled == "1";
		Mod.m_Trusted = Mod.m_Native && Get(m_Policy, "trust:" + Mod.m_Id) == Mod.m_Digest;
		for(const auto &Permission : Mod.m_vPermissions)
			if(Get(m_Policy, "grant:" + Mod.m_Id + ":" + Permission) == Mod.m_Digest)
				Mod.m_vGranted.push_back(Permission);
		if(!Mod.m_Enabled)
			Mod.m_Error = "disabled";
		else if(Mod.m_Native && !Mod.m_Trusted)
			Mod.m_Error = "native library requires explicit trust";
		else if(!Mod.m_Native && Mod.m_Runtime != "luau" && !Mod.Allows("runtime." + Mod.m_Runtime))
			Mod.m_Error = "third-party runtime requires permission";
	}

	// 按稳定 ID 遍历，每个依赖都先于使用者启动。循环或缺失只阻断相关子图。
	enum class EVisit
	{
		NEW,
		ACTIVE,
		DONE,
	};
	std::vector<EVisit> vVisit(m_vMods.size(), EVisit::NEW);
	std::function<bool(size_t)> Visit = [&](size_t i) {
		auto &Mod = m_vMods[i];
		if(!Mod.m_Error.empty())
			return false;
		if(vVisit[i] == EVisit::DONE)
			return true;
		if(vVisit[i] == EVisit::ACTIVE)
		{
			Mod.m_Error = "dependency cycle";
			return false;
		}
		vVisit[i] = EVisit::ACTIVE;
		for(const auto &Id : Mod.m_vRequires)
		{
			const auto Found = Index.find(Id);
			if(Found == Index.end() || !Visit(Found->second))
			{
				if(Mod.m_Error.empty())
					Mod.m_Error = "missing or unavailable dependency: " + Id;
				return false;
			}
			if(Mod.m_Runtime != "luau" && Mod.m_Runtime == Id && !m_vMods[Found->second].m_Native)
			{
				Mod.m_Error = "runtime provider must be native";
				return false;
			}
		}
		vVisit[i] = EVisit::DONE;
		m_vOrder.push_back(i);
		return true;
	};
	for(size_t i = 0; i < m_vMods.size(); ++i)
		Visit(i);

	// 只有一个候选时自动选中；多个候选时必须有仍然有效的显式选择。
	for(const auto i : m_vOrder)
	{
		const auto &Mod = m_vMods[i];
		for(const auto &Slot : Mod.m_vReplaces)
		{
			const auto Preference = m_Policy.find("slot:" + Slot);
			if(Preference != m_Policy.end())
			{
				if(Preference->second == Mod.m_Id)
					m_Selections[Slot] = Mod.m_Id;
			}
			else
			{
				const auto [It, Unique] = m_Selections.emplace(Slot, Mod.m_Id);
				if(!Unique)
					It->second.clear();
			}
		}
	}
}

const SMod *CCatalog::Find(std::string_view Id) const
{
	const auto It = std::lower_bound(m_vMods.begin(), m_vMods.end(), Id, [](const SMod &Mod, std::string_view Key) {
		return Mod.m_Id < Key;
	});
	if(Id.empty() || It == m_vMods.end() || It->m_Id != Id || (It + 1 != m_vMods.end() && (It + 1)->m_Id == Id))
		return nullptr;
	return &*It;
}

std::string_view CCatalog::Selected(std::string_view Slot) const
{
	const auto It = m_Selections.find(Slot);
	return It == m_Selections.end() ? std::string_view{} : std::string_view(It->second);
}

bool CCatalog::Save(std::string Key, std::string Value)
{
	const auto Path = m_Root / "policy" / "mods.ini";
	if(!files::Directory(m_Root) || !files::Directory(Path.parent_path()))
	{
		m_Error = "unsafe policy directory";
		return false;
	}
	// 管理程序和客户端可能并行写入，持有互斥句柄后重新读取当前策略。
	const HANDLE Lock = CreateFileW((Path.parent_path() / "write.lock").c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr,
		OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
	if(Lock == INVALID_HANDLE_VALUE)
	{
		m_Error = "mod policy locked, try again";
		return false;
	}
	files::THandle Guard(Lock);
	TTable Policy;
	if(!LoadTable(Path, Policy, MAX_POLICY))
	{
		m_Error = "cannot read mod policy";
		return false;
	}
	if(Value.empty())
		Policy.erase(Key);
	else
		Policy[Key] = std::move(Value);
	if(!StoreTable(Path, Policy, MAX_POLICY))
	{
		m_Error = "cannot save mod policy";
		return false;
	}
	m_Policy = std::move(Policy);
	m_Error.clear();
	return true;
}

bool CCatalog::SetEnabled(std::string_view Id, bool Enabled)
{
	if(!Find(Id))
	{
		m_Error = "unknown or ambiguous mod";
		return false;
	}
	return Save("enabled:" + std::string(Id), Enabled ? "1" : "0");
}

bool CCatalog::Trust(std::string_view Id, std::string_view Digest)
{
	const auto *pMod = Find(Id);
	if(!pMod || !pMod->m_Native || (!Digest.empty() && Digest != pMod->m_Digest))
	{
		m_Error = "expected native mod id and exact SHA-256";
		return false;
	}
	return Save("trust:" + pMod->m_Id, std::string(Digest));
}

bool CCatalog::Grant(std::string_view Id, std::string_view Permission, bool Granted)
{
	const auto *pMod = Find(Id);
	if(!pMod || !Contains(pMod->m_vPermissions, Permission))
	{
		m_Error = "mod did not declare this permission";
		return false;
	}
	return Save("grant:" + pMod->m_Id + ":" + std::string(Permission), Granted ? pMod->m_Digest : "");
}

bool CCatalog::Select(std::string_view Slot, std::string_view Id)
{
	const auto *pMod = Find(Id);
	if(!Token(Slot) || (!Id.empty() && (!pMod || !Contains(pMod->m_vReplaces, Slot))))
	{
		m_Error = "invalid replacement slot or provider";
		return false;
	}
	return Save("slot:" + std::string(Slot), Id.empty() ? "@original" : std::string(Id));
}

bool CCatalog::ResetSelection(std::string_view Slot)
{
	if(!Token(Slot))
	{
		m_Error = "invalid replacement slot";
		return false;
	}
	return Save("slot:" + std::string(Slot), {});
}

void *CCatalog::LoadNative(const SMod &Mod)
{
	const auto *pMod = Find(Mod.m_Id);
	TTable Policy;
	if(!pMod || !pMod->m_Native || !pMod->m_Trusted || !pMod->m_Error.empty() || pMod->m_Digest != Mod.m_Digest ||
		!files::Directory(m_Root / "policy") || !LoadTable(m_Root / "policy" / "mods.ini", Policy, MAX_POLICY) ||
		Get(Policy, "trust:" + Mod.m_Id) != Mod.m_Digest || Get(Policy, "enabled:" + Mod.m_Id) == "0")
	{
		m_Error = "native mod not ready or trust revoked";
		return nullptr;
	}
	const auto &Path = pMod->m_Path;
	const auto File = files::Open(Path);
	if(!File || !files::Directory(m_Root) || !files::Directory(m_Root / "mods") || !files::Directory(Path.parent_path()) ||
		files::Sha256({}, File.get()) != Mod.m_Digest)
	{
		m_Error = "native mod changed, refresh before trusting it";
		return nullptr;
	}
	// 不搜索当前目录、Mod 目录或 PATH 中未获信任的依赖。
	HMODULE Module = LoadLibraryExW(Path.c_str(), nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
	if(!Module)
		m_Error = "cannot load native mod (Windows " + std::to_string(GetLastError()) + ")";
	else
		m_Error.clear();
	return Module;
}

TPath CCatalog::StorageFile(std::string_view Id)
{
	const auto *pMod = Find(Id);
	if(!pMod || !pMod->m_Error.empty() || !files::Directory(m_Root) || !files::Directory(m_Root / "storage"))
		return {};
	// ID 是声明值。新来源即使声明同一 ID，也不能继承旧脚本的数据。
	return m_Root / "storage" / ("mod-" + pMod->m_Id + "-" + pMod->m_Digest + ".dat");
}

bool CCatalog::Read(std::string_view Id, std::string_view Key, std::string &Value)
{
	Value.clear();
	const auto File = StorageFile(Id);
	TTable Stored;
	if(File.empty() || !KeyValid(Key) || !LoadTable(File, Stored, 2 * MAX_STORAGE))
		return false;
	const auto It = Stored.find(Key);
	if(It == Stored.end() || It->second.size() % 2 != 0)
		return false;
	const auto &Hex = It->second;
	constexpr std::string_view Digits = "0123456789abcdef";
	if(Hex.find_first_not_of(Digits) != Hex.npos)
		return false;
	Value.reserve(Hex.size() / 2);
	for(size_t i = 0; i < Hex.size(); i += 2)
		Value.push_back(static_cast<char>(Digits.find(Hex[i]) * 16 + Digits.find(Hex[i + 1])));
	return true;
}

bool CCatalog::Write(std::string_view Id, std::string_view Key, std::string_view Value)
{
	const auto File = StorageFile(Id);
	TTable Stored;
	if(File.empty() || !KeyValid(Key) || Value.size() > MAX_STORAGE || !LoadTable(File, Stored, 2 * MAX_STORAGE))
		return false;
	auto Hex = files::Hex(Value);
	const auto Existing = Stored.find(Key);
	if(Existing != Stored.end() && Existing->second == Hex)
		return true;
	Stored[std::string(Key)] = std::move(Hex);
	return Stored.size() <= MAX_KEYS && StoreTable(File, Stored, 2 * MAX_STORAGE);
}
}
