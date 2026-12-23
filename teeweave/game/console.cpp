#include <core/platform.h>
#include <engine/console.h>
#include <engine/shared/config.h>

namespace tw
{
void CPlatform::ConsoleInit(IConsole *pConsole)
{
	SetLogger([pConsole](const char *pText) {
		pConsole->Print(IConsole::OUTPUT_LEVEL_STANDARD, "teeweave", pText);
	});
	pConsole->Register("tw_list", "", CFGFLAG_CLIENT, [](IConsole::IResult *, void *p) {
		static_cast<CPlatform *>(p)->Command("list");
	}, this, "List mods, errors and selected renderers");
	pConsole->Register("tw_scan", "", CFGFLAG_CLIENT, [](IConsole::IResult *, void *p) {
		static_cast<CPlatform *>(p)->Command("scan");
	}, this, "Discover added, changed and removed mods, preserving unrelated state");
	pConsole->Register("tw_reload", "", CFGFLAG_CLIENT, [](IConsole::IResult *, void *p) {
		static_cast<CPlatform *>(p)->Reload();
	}, this, "Reload mods at the next frame boundary");
	pConsole->Register("tw_enable", "s[id]", CFGFLAG_CLIENT, [](IConsole::IResult *pResult, void *p) {
		static_cast<CPlatform *>(p)->Command("enable", pResult->GetString(0));
	}, this, "Enable a mod without granting permissions");
	pConsole->Register("tw_disable", "s[id]", CFGFLAG_CLIENT, [](IConsole::IResult *pResult, void *p) {
		static_cast<CPlatform *>(p)->Command("disable", pResult->GetString(0));
	}, this, "Disable a mod and reload dependents");
	pConsole->Register("tw_api", "", CFGFLAG_CLIENT | CFGFLAG_STORE, [](IConsole::IResult *, void *p) {
		static_cast<CPlatform *>(p)->Command("api");
	}, this, "Export available API documentation");
}
}
