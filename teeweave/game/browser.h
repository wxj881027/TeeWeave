#ifndef TEEWEAVE_GAME_BROWSER_H
#define TEEWEAVE_GAME_BROWSER_H

#include <core/discovery.h>
#include <core/platform.h>
#include <game/client/ui_scrollregion.h>

#include <array>
#include <cstdint>

class CMenus;

namespace tw
{
class CBridge;

// 控件和弹窗属于客户端，不把目录里可能失效的指针或键盘输入交给页面插件。
struct SBrowser
{
	static constexpr ColorRGBA PANEL{0.066f, 0.096f, 0.143f, 0.98f};
	static constexpr ColorRGBA RAISED{0.13f, 0.18f, 0.24f, 1.f};
	static constexpr ColorRGBA MUTED{0.68f, 0.76f, 0.84f, 1.f};
	static constexpr ColorRGBA WHITE{0.95f, 0.97f, 1.f, 1.f};
	static constexpr ColorRGBA ACCENT{0.38f, 0.91f, 0.79f, 1.f};
	static constexpr ColorRGBA ALERT{1.f, 0.77f, 0.48f, 1.f};
	static constexpr ColorRGBA DANGER{1.f, 0.60f, 0.55f, 1.f};
	static constexpr ColorRGBA CLEAR{0.f, 0.f, 0.f, 0.f};

	enum class EState { OFF, ACTIVE, PENDING, INVALID, STOPPING, STARTING };
	enum class EDialog { PERMISSIONS, NATIVE, MIGRATION };
	struct SChoice
	{
		std::vector<std::string> m_vItems;
		std::string m_Selected;
		CUi::SDropDownState m_Popup;
		CScrollRegion m_Scroll;
	};
	struct SOptionControls
	{
		CButtonContainer m_Less, m_More, m_Slider, m_Choice;
	};
	CMenus &m_Menus;
	bool m_Zh = false;
	bool m_Editing = false;
	bool m_Tools = false;
	bool m_Profile = false;
	unsigned m_Budget = 0;
	int m_Filter = 0;
	int m_Tab = 0;
	std::string m_Query;
	std::vector<std::string> m_vTerms;
	std::vector<SListing> m_vIndex;
	uint64_t m_Generation = 0;
	SChoice m_Category, m_Source;
	CScrollRegion m_List, m_Detail, m_Inspector, m_Permissions;
	bool m_Reveal = true;
	size_t m_Highlight = 0;
	std::array<CButtonContainer, CCatalog::MAX_MODS> m_aRows;
	std::array<SOptionControls, SOption::MAX_OPTIONS> m_aFields;
	std::array<CButtonContainer, 64> m_aPermissionIds;
	std::array<CButtonContainer, 64> m_aLinkIds;
	std::array<CButtonContainer, 64> m_aSlots;
	std::array<CButtonContainer, 4> m_aFilters, m_aBudgets;
	std::array<CButtonContainer, 3> m_aTabs, m_aTransfers;
	CButtonContainer m_Toggle, m_Back, m_Open, m_Again, m_Switch, m_Tool, m_Export, m_ProfileId, m_Custom, m_Reset;
	CButtonContainer m_Review, m_Migrate, m_Cancel, m_Submit, m_Accept, m_Older, m_Newer, m_Clear, m_Fix;
	EDialog m_Dialog = EDialog::PERMISSIONS;
	std::string m_Owner;
	std::string m_Digest;
	uint64_t m_ReviewGeneration = 0;
	SGrantSelection m_Stage;
	bool m_Acknowledged = false;
	std::vector<SMigration> m_vHistory;
	size_t m_HistoryIndex = 0;
	std::array<bool, 3> m_aTransfer{};

	explicit SBrowser(CMenus &Menus);
	CBridge &Bridge() const;
	CPlatform &Platform() const;
	CUi *Ui() const;
	const char *T(const char *pZh, const char *pEn) const { return m_Zh ? pZh : pEn; }
	void Label(CUIRect Rect, const char *pText, float Size, ColorRGBA Color = WHITE, int Align = TEXTALIGN_ML);
	void Icon(CUIRect Rect, const char *pGlyph, float Size, ColorRGBA Color);
	void Logo(CUIRect Rect, const SMod &Mod);
	bool Button(const void *pId, CUIRect Rect, const char *pText, ColorRGBA Color = WHITE, bool Primary = false, const char *pGlyph = nullptr);
	void Begin(CScrollRegion &Scroll, CUIRect &Rect, float Unit = 40.f);
	float Measure(float Width, const char *pText, float Size = 13.f);
	void Paragraph(CUIRect Rect, const char *pText, ColorRGBA Color = WHITE, float Size = 13.f);
	void Message(const char *pText);
	EState State(const SMod &Mod) const;
	bool NeedsBinding(const SMod &Mod) const;
	const char *Status(const SMod &Mod) const;
	void Refresh();
	void Focus(const char *pId, bool Clear);
	void ResetFilters();
	bool Filter(CUIRect Rect, SChoice &Choice, const char *pDefault);
	void Show(CUIRect MainView);
	void Library(CUIRect Area);
	void Tools(CUIRect Area);
	void Details(CUIRect Area, const SMod &Mod);
	void Options(CUIRect &Area, const SMod &Mod);
	void Links(CUIRect &Area, const SMod &Mod);
	void Enable(const SMod &Mod);
	void Review(const SMod &Mod, bool Enabling);
	void Migrate(const SMod &Mod);
	void Open(const SMod &Mod, EDialog Dialog);
	void Close();
	void Popup(CUIRect Screen);
	bool PermissionRows(CUIRect Area, const SMod &Mod);
	bool NativeRows(CUIRect Area, const SMod &Mod);
	bool MigrationRows(CUIRect Area);
};
}

#endif
