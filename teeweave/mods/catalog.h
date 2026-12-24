#ifndef TEEWEAVE_MODS_CATALOG_H
#define TEEWEAVE_MODS_CATALOG_H

#include <filesystem>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace tw
{
struct SMod
{
	std::string m_Id, m_Name, m_Version;
	std::string m_Runtime = "luau";
	std::string m_Digest, m_Build, m_Source, m_Error;
	std::filesystem::path m_Path;
	std::vector<std::string> m_vRequires, m_vPermissions, m_vReplaces;
	bool m_Native = false;
	bool m_Enabled = true;
	bool m_Trusted = false;

	// 清单只能声明需求，实际授权由玩家对特定内容作出。
	bool Allows(std::string_view Permission) const;
	bool operator==(const SMod &) const = default;

private:
	friend class CCatalog;
	std::vector<std::string> m_vGranted;
};

// 主线程使用。Refresh 之前必须停止旧实例，刷新后所有借用的引用失效。
class CCatalog
{
public:
	static constexpr size_t MAX_MODS = 512;
	static std::filesystem::path DefaultRoot();
	explicit CCatalog(const std::filesystem::path &Root);
	bool Refresh();
	const std::vector<SMod> &Mods() const { return m_vMods; }
	const std::vector<size_t> &Order() const { return m_vOrder; }
	const SMod *Find(std::string_view Id) const;
	std::string_view Selected(std::string_view Slot) const;
	const std::string &Error() const { return m_Error; }

	// 仅供宿主受信管理入口调用。策略修改在下一次 Refresh 时生效。
	bool SetEnabled(std::string_view Id, bool Enabled);
	bool Trust(std::string_view Id, std::string_view Digest);
	bool Grant(std::string_view Id, std::string_view Permission, bool Granted);
	bool Select(std::string_view Slot, std::string_view Id);
	bool ResetSelection(std::string_view Slot);

	// 宿主从执行上下文取得 Id，不能把它作为可由脚本指定的参数。
	bool Read(std::string_view Id, std::string_view Key, std::string &Value);
	bool Write(std::string_view Id, std::string_view Key, std::string_view Value);

	// 调用方负责在停止注册与回调后用 FreeLibrary 释放返回的模块。
	void *LoadNative(const SMod &Mod);

private:
	using TTable = std::map<std::string, std::string, std::less<>>;
	std::filesystem::path m_Root;
	std::string m_Error;
	std::vector<SMod> m_vMods;
	std::vector<size_t> m_vOrder;
	TTable m_Policy;
	TTable m_Selections;

	void Resolve();
	bool Save(std::string Key, std::string Value);
	std::filesystem::path StorageFile(std::string_view Id);
};
}
#endif
