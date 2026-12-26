#ifndef TEEWEAVE_CORE_PLATFORM_H
#define TEEWEAVE_CORE_PLATFORM_H
#include "options.h"
#include <teeweave/sdk.h>
#include <cstdint>
#include <span>
#include <filesystem>
#include <initializer_list>
#include <memory>
#include <functional>
#include <string>
#include <string_view>
#include <vector>
class IConsole;

namespace tw
{
class CCatalog;
struct SModMetrics;
struct SMigration
{
	std::string m_Digest;
	size_t m_Options = 0;
	size_t m_Private = 0;
	bool m_Bindings = false;
	std::string m_FromId;
};
class CPlatform
{
	struct SImpl;
	std::unique_ptr<SImpl> m_pImpl;
	bool ApplyOptions(std::string_view Id, std::string_view Key, int Value);
public:
	explicit CPlatform(std::filesystem::path Root = {});
	~CPlatform();
	void ConsoleInit(IConsole *pConsole);
	void SetLogger(std::function<void(const char *)> Logger);
	void Command(std::string_view Command, std::string_view Id = {});
	void Start();
	void Pump();
	void Shutdown();
	void SetBeforeReload(void (*pfnBefore)(void *, bool ResetMap), void *pUser);
	bool Register(const char *pName, const char *pSignature, const char *pPermission, const char *pDoc, TwFn Fn, void *pUser);
	void Event(const char *pName, const char *pSignature = "", const char *pPermission = "", const char *pDoc = "");
	bool Emit(const char *pName, std::initializer_list<TwValue> Args = {}, void *pInternal = nullptr);
	bool Replace(const char *pSlot, const char *pEvent, std::initializer_list<TwValue> Args = {}, void *pInternal = nullptr);
	bool Selected(const char *pSlot, const char *pEvent = nullptr) const;
	bool Listening(const char *pEvent, std::string_view Id = {}) const;
	void EmitTo(std::string_view Id, const char *pEvent, std::initializer_list<TwValue> Args = {}, void *pInternal = nullptr);
	bool Active(const char *pId) const;
	std::span<const SOption> Options(std::string_view Id) const;
	bool SetOption(std::string_view Id, std::string_view Key, int Value);
	bool ResetOptions(std::string_view Id);
	bool ReadSetting(std::string_view Id, std::string_view Key, std::string &Value) const;
	bool WriteBindings(std::string_view Id, std::string_view Value);
	void Profile(bool Enabled);
	void DrawBudget(unsigned Microseconds);
	SModMetrics Metrics(std::string_view Id) const;
	bool ExportApi();
	void Reload();
	const CCatalog &Catalog() const;
	uint64_t Generation() const;
	std::string_view Error(std::string_view Id) const;
	bool Select(std::string_view Slot, std::string_view Id);
	bool Permission(std::string_view Id, std::string_view Digest, std::string_view Name, bool Grant);
	bool Review(std::string_view Id, std::string_view Digest, const std::vector<std::string> &vGranted, bool Enable);
	bool ReviewNative(std::string_view Id, std::string_view Digest, bool Trust);
	std::vector<SMigration> Migrations(std::string_view Id) const;
	bool Migrate(std::string_view Id, std::string_view Digest, std::string_view FromDigest, bool Options, bool Private, bool Bindings = false,
		std::string_view FromId = {});
	bool RefreshingPermissions(std::string_view Id) const;
	bool Retained(std::string_view Id) const;
	void EmitNew(const char *pName, std::initializer_list<TwValue> Args, void *pInternal);
};
}
#endif
