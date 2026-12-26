#include "browser.h"
#include "bridge.h"

#include <backend/loader.h>
#include <base/str.h>
#include <base/time.h>
#include <engine/font_icons.h>
#include <engine/textrender.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>

#include <algorithm>

namespace tw
{
SBrowser::SBrowser(CMenus &Menus) :
	m_Menus(Menus)
{
	for(auto *pChoice : {&m_Source, &m_Category})
		pChoice->m_Popup.m_SelectionPopupContext.m_pScrollRegion = &pChoice->m_Scroll;
}

CBridge &SBrowser::Bridge() const { return *m_Menus.GameClient()->m_pTeeWeave; }
CPlatform &SBrowser::Platform() const { return Bridge().Platform(); }
CUi *SBrowser::Ui() const { return m_Menus.Ui(); }

void SBrowser::Label(CUIRect Rect, const char *pText, float Size, ColorRGBA Color, int Align)
{
	if(Rect.w <= 0.f || !pText || !*pText)
		return;
	SLabelProperties Props;
	Props.m_MaxWidth = Rect.w;
	Props.m_EllipsisAtEnd = true;
	Props.m_EnableWidthCheck = false;
	Props.m_MinimumFontSize = Size;
	auto *pRender = m_Menus.TextRender();
	pRender->TextColor(Color);
	Ui()->DoLabel(&Rect, pText, Size, Align, Props);
	pRender->TextColor(pRender->DefaultTextColor());
}

void SBrowser::Icon(CUIRect Rect, const char *pGlyph, float Size, ColorRGBA Color)
{
	auto *pRender = m_Menus.TextRender();
	pRender->SetFontPreset(EFontPreset::ICON_FONT);
	pRender->SetRenderFlags(TEXT_RENDER_FLAG_ONLY_ADVANCE_WIDTH | TEXT_RENDER_FLAG_NO_X_BEARING | TEXT_RENDER_FLAG_NO_Y_BEARING | TEXT_RENDER_FLAG_NO_PIXEL_ALIGNMENT | TEXT_RENDER_FLAG_NO_OVERSIZE);
	Label(Rect, pGlyph, Size, Color, TEXTALIGN_MC);
	pRender->SetRenderFlags(0);
	pRender->SetFontPreset(EFontPreset::DEFAULT_FONT);
}

void SBrowser::Logo(CUIRect Rect, const SMod &Mod)
{
	// 只按本地类别选择内置图标。搜索列表无须读取外部资源。
	struct SSymbol
	{
		const char *m_pCategory;
		const char *m_pGlyph;
		ColorRGBA m_Color;
	};
	static const ColorRGBA BLUE{0.48f, 0.77f, 1.f, 1.f}, LILAC{0.76f, 0.66f, 1.f, 1.f};
	static const SSymbol s_aSymbols[] = {
		{"世界特效", FontIcon::STAR, LILAC}, {"外观", FontIcon::BRUSH, ACCENT},
		{"输入控制", FontIcon::KEYBOARD, BLUE}, {"聊天工具", FontIcon::COMMENT, ACCENT},
		{"几何辅助", FontIcon::EYE, ALERT}, {"地图", FontIcon::MAP, BLUE},
		{"镜头", FontIcon::CAMERA, LILAC}, {"画面与声音", FontIcon::MUSIC, BLUE},
		{"练习与保护", FontIcon::FLAG_CHECKERED, ACCENT}, {"游戏工具", FontIcon::GEAR, ALERT},
		{"组队与社交", FontIcon::USER, DANGER}, {"插件管理", FontIcon::LAYER_GROUP, BLUE}};
	const char *pGlyph = Mod.m_Native ? FontIcon::NETWORK_WIRED : FontIcon::LAYER_GROUP;
	ColorRGBA Tint = Mod.m_Native ? ALERT : BLUE;
	for(const auto &Symbol : s_aSymbols)
		if(Mod.m_Category == Symbol.m_pCategory)
		{
			pGlyph = Symbol.m_pGlyph;
			Tint = Symbol.m_Color;
			break;
		}
	Rect.Draw(ColorRGBA(Tint.r, Tint.g, Tint.b, 0.14f), IGraphics::CORNER_ALL, Rect.w * 0.27f);
	Icon(Rect, pGlyph, Rect.w * 0.49f, Tint);
}

bool SBrowser::Button(const void *pId, CUIRect Rect, const char *pText, ColorRGBA Color, bool Primary, const char *pGlyph)
{
	const bool Click = Ui()->DoButtonLogic(pId, 0, &Rect, BUTTONFLAG_LEFT) == 1;
	const bool Hot = Ui()->HotItem() == pId;
	const bool Press = Ui()->ActiveItem() == pId;
	ColorRGBA Bg = Primary ? Color : RAISED;
	if(Hot || Press)
	{
		const float Shift = Press ? -0.07f : 0.08f;
		Bg = ColorRGBA(std::clamp(Bg.r + Shift, 0.f, 1.f), std::clamp(Bg.g + Shift, 0.f, 1.f), std::clamp(Bg.b + Shift, 0.f, 1.f), 1.f);
	}
	Rect.Draw(Bg, IGraphics::CORNER_ALL, 5.f);
	if(Primary)
		Color = ColorRGBA(0.06f, 0.13f, 0.16f, 1.f);
	if(pGlyph && (!*pText || Rect.w > 75.f))
	{
		CUIRect Glyph = Rect;
		if(*pText)
		{
			Rect.VSplitLeft(5.f, nullptr, &Rect);
			Rect.VSplitLeft(19.f, &Glyph, &Rect);
			Rect.VSplitRight(4.f, &Rect, nullptr);
		}
		Icon(Glyph, pGlyph, 12.f, Color);
	}
	Label(Rect, pText, Rect.h > 26.f ? 14.f : 12.5f, Color, TEXTALIGN_MC);
	return Click;
}

void SBrowser::Begin(CScrollRegion &Scroll, CUIRect &Rect, float Unit)
{
	CScrollRegionParams Params;
	Params.m_ScrollbarThickness = 11.f;
	Params.m_ScrollbarMargin = 3.f;
	Params.m_ScrollUnit = Unit;
	Params.m_RailBgColor = ColorRGBA(1, 1, 1, 0.065f);
	Params.m_SliderColor = ColorRGBA(0.47f, 0.62f, 0.71f, 0.75f);
	Params.m_SliderColorHover = ACCENT;
	Scroll.Begin(&Rect, &Params);
}

float SBrowser::Measure(float Width, const char *pText, float Size)
{
	return std::max(Size, m_Menus.TextRender()->TextBoundingBox(Size, pText, -1, std::max(Width, 1.f)).m_H);
}

void SBrowser::Paragraph(CUIRect Rect, const char *pText, ColorRGBA Color, float Size)
{
	auto *pRender = m_Menus.TextRender();
	pRender->TextColor(Color);
	pRender->Text(Rect.x, Rect.y, Size, pText, Rect.w);
	pRender->TextColor(pRender->DefaultTextColor());
}

void SBrowser::Message(const char *pText)
{
	str_copy(m_Menus.m_aTwPageMessage, pText);
	m_Menus.m_TwPageMessageUntil = time_get() + time_freq() * 4;
}

bool SBrowser::NeedsBinding(const SMod &Mod) const
{
	if(Mod.m_vActions.empty() || !Mod.Required("game.bind"))
		return false;
	for(size_t i = 0; i < Mod.m_vActions.size(); ++i)
		if(Bridge().Bound(Mod, i))
			return false;
	return true;
}

SBrowser::EState SBrowser::State(const SMod &Mod) const
{
	if(!Mod.m_Valid || Mod.m_Error == "duplicate mod id")
		return EState::INVALID;
	const bool Backend = std::find(Mod.m_vReplaces.begin(), Mod.m_vReplaces.end(), "backend") != Mod.m_vReplaces.end();
	const bool Chosen = Backend && Platform().Catalog().Selected("backend") == Mod.m_Id;
	if(Backend && ActiveBackend(Mod.m_Id, Mod.m_Digest))
		return Mod.m_Enabled && Mod.m_Trusted && Chosen ? EState::ACTIVE : EState::STOPPING;
	if(!Mod.m_Enabled)
		return EState::OFF;
	if(!Mod.m_Error.empty() || Mod.MissingRequired() || (Mod.m_Native && !Mod.m_Trusted))
		return EState::PENDING;
	if(Backend)
		return Chosen ? EState::STARTING : EState::PENDING;
	return Platform().Active(Mod.m_Id.c_str()) && !NeedsBinding(Mod) ? EState::ACTIVE : EState::PENDING;
}

const char *SBrowser::Status(const SMod &Mod) const
{
	switch(State(Mod))
	{
	case EState::ACTIVE: return T("运行中", "Running");
	case EState::OFF: return T("已关闭", "Disabled");
	case EState::INVALID: return T("不可用", "Invalid");
	case EState::STOPPING: return T("重启停用", "Stops on restart");
	case EState::STARTING: return T("重启生效", "Starts on restart");
	case EState::PENDING:
		if(Mod.m_Native && !Mod.m_Trusted)
			return T("待信任", "Needs trust");
		if(Mod.MissingRequired())
			return T("待授权", "Needs access");
		if(Platform().Active(Mod.m_Id.c_str()) && NeedsBinding(Mod))
			return T("待绑定", "Needs a key");
		return T("待处理", "Needs setup");
	}
	return "";
}

void SBrowser::Refresh()
{
	const auto &vMods = Platform().Catalog().Mods();
	if(m_Generation != Platform().Generation() || m_vIndex.size() != vMods.size())
	{
		if(m_Generation)
		{
			// 保留搜索文字和焦点。重载时取消旧页面按住的控件，防止松手改到新脚本。
			if(Ui()->ActiveItem() != &m_Menus.m_TwManagerSearch)
				Ui()->SetActiveItem(nullptr);
			Bridge().ClearBindingEditor();
		}
		m_Generation = Platform().Generation();
		m_vIndex.clear();
		m_Category.m_vItems.clear();
		m_Source.m_vItems.clear();
		for(const auto &Mod : vMods)
		{
			const auto &Entry = m_vIndex.emplace_back(Mod, Platform().Options(Mod.m_Id));
			if(!Entry.m_Category.empty())
				m_Category.m_vItems.push_back(Entry.m_Category);
			if(!Entry.m_Source.empty())
				m_Source.m_vItems.push_back(Entry.m_Source);
		}
		for(auto *p : {&m_Source, &m_Category})
		{
			auto &vItems = p->m_vItems;
			std::sort(vItems.begin(), vItems.end());
			vItems.erase(std::unique(vItems.begin(), vItems.end()), vItems.end());
			if(!std::binary_search(vItems.begin(), vItems.end(), p->m_Selected))
				p->m_Selected.clear();
		}
		m_Reveal = true;
	}
	if(m_Query != m_Menus.m_TwManagerSearch.GetString())
	{
		m_Query = m_Menus.m_TwManagerSearch.GetString();
		m_vTerms = SListing::Terms(m_Query);
		m_List.Reset();
		m_Reveal = true;
	}
}

void SBrowser::ResetFilters()
{
	m_Category.m_Selected.clear();
	m_Source.m_Selected.clear();
	m_Filter = 0;
	m_Menus.m_TwManagerSearch.Clear();
	m_List.Reset();
}

void SBrowser::Focus(const char *pId, bool Clear)
{
	Bridge().ClearBindingEditor();
	Ui()->SetActiveItem(nullptr);
	m_Menus.m_TwManagerSearch.Deactivate();
	if(Clear)
		ResetFilters();
	str_copy(m_Menus.m_aTwSelected, pId);
	m_Tab = 0;
	m_Reveal = true;
	m_Detail.Reset();
	m_Menus.m_TwPageMessageUntil = 0;
}

bool SBrowser::Filter(CUIRect Rect, SChoice &Choice, const char *pDefault)
{
	std::array<const char *, CCatalog::MAX_MODS + 1> apLabels;
	apLabels[0] = pDefault;
	int Current = 0;
	for(size_t i = 0; i < Choice.m_vItems.size(); ++i)
	{
		apLabels[i + 1] = Choice.m_vItems[i].c_str();
		if(Choice.m_vItems[i] == Choice.m_Selected)
			Current = int(i + 1);
	}
	const int Next = Ui()->DoDropDown(&Rect, Current, apLabels.data(), int(Choice.m_vItems.size() + 1), Choice.m_Popup);
	if(Next < 0 || Next == Current || size_t(Next) > Choice.m_vItems.size())
		return false;
	Choice.m_Selected = Next ? Choice.m_vItems[Next - 1] : "";
	return true;
}

void SBrowser::Library(CUIRect Area)
{
	const auto &vMods = Platform().Catalog().Mods();
	CUIRect Left;
	Area.VSplitLeft(std::clamp(Area.w * 0.349f, 192.f, 330.f), &Left, &Area);
	Area.VSplitLeft(9.f, nullptr, &Area);
	Left.Draw(PANEL, IGraphics::CORNER_ALL, 9.f);
	Area.Draw(PANEL, IGraphics::CORNER_ALL, 9.f);
	Left.Margin(8.f, &Left);
	CUIRect Row, Name, Count;
	Left.HSplitTop(24.f, &Row, &Left);
	Row.VMargin(5.f, &Row);
	Row.VSplitRight(95.f, &Name, &Count);
	Label(Name, T("我的插件", "My mods"), 15.f);
	Left.HSplitTop(6.f, nullptr, &Left);
	Left.HSplitTop(24.f, &Row, &Left);
	const char *apFilters[] = {T("全部", "All"), T("运行中", "On"), T("待处理", "Setup"), T("已关", "Off")};
	const float Segment = (Row.w - 9.f) / 4;
	for(int i = 0; i < 4; ++i)
	{
		CUIRect Tab;
		Row.VSplitLeft(Segment, &Tab, &Row);
		Row.VSplitLeft(3.f, nullptr, &Row);
		if(Button(&m_aFilters[i], Tab, apFilters[i], m_Filter == i ? ACCENT : MUTED, m_Filter == i))
		{
			m_Filter = i;
			m_List.Reset();
			m_Reveal = true;
		}
	}
	Left.HSplitTop(6.f, nullptr, &Left);
	Left.HSplitTop(23.f, &Row, &Left);
	CUIRect Group, Source;
	Row.VSplitMid(&Group, &Source, 5.f);
	const bool ChangedCategory = Filter(Group, m_Category, T("所有分类", "Category"));
	const bool ChangedSource = Filter(Source, m_Source, T("所有来源", "Source"));
	if(ChangedCategory || ChangedSource)
	{
		m_List.Reset();
		m_Reveal = true;
	}
	Left.HSplitTop(7.f, nullptr, &Left);

	std::array<size_t, CCatalog::MAX_MODS> aMatch;
	size_t Matches = 0;
	for(size_t i = 0; i < vMods.size(); ++i)
	{
		const auto &Entry = m_vIndex[i];
		if((!m_Category.m_Selected.empty() && m_Category.m_Selected != Entry.m_Category) ||
			(!m_Source.m_Selected.empty() && m_Source.m_Selected != Entry.m_Source) || !Entry.Matches(m_vTerms))
			continue;
		if(m_Filter)
		{
			const auto Current = State(vMods[i]);
			if(m_Filter != (Current == EState::ACTIVE ? 1 : Current == EState::OFF ? 3 : 2))
				continue;
		}
		aMatch[Matches++] = i;
	}
	char aText[128];
	str_format(aText, sizeof(aText), "%d / %d", int(Matches), int(vMods.size()));
	Label(Count, aText, 13.f, MUTED, TEXTALIGN_MR);
	if(!Matches)
	{
		const bool Empty = vMods.empty();
		CUIRect Inner;
		Area.Margin(24.f, &Inner);
		Inner.HMargin(std::max(0.f, (Inner.h - 138.f) * 0.5f), &Inner);
		Inner.HSplitTop(39.f, &Row, &Inner);
		Icon(Row, Empty ? FontIcon::FOLDER_OPEN : FontIcon::MAGNIFYING_GLASS, 26.f, ACCENT);
		Inner.HSplitTop(35.f, &Row, &Inner);
		Label(Row, Empty ? T("还没有安装插件", "No mods installed") : T("找不到匹配的插件", "No matches"), 18.f, WHITE, TEXTALIGN_MC);
		if(Empty)
		{
			const auto &Error = Platform().Catalog().Error();
			Paragraph(Inner, !Error.empty() ? Error.c_str() : T("点击上方「打开目录」，放入 .luau 脚本或解压后的插件目录，再点击「刷新」。", "Open the mods folder, add a .luau file or an extracted mod folder, then scan."), MUTED);
		}
		else
		{
			Inner.HSplitTop(10.f, nullptr, &Inner);
			Inner.HSplitTop(29.f, &Row, &Inner);
			Row.VMargin((Row.w - 144.f) * 0.5f, &Row);
			if(Button(&m_Clear, Row, T("清除搜索与筛选", "Clear filters"), ACCENT))
				ResetFilters();
		}
		return;
	}

	size_t Selected = aMatch[0];
	for(size_t i = 0; i < Matches; ++i)
	{
		const auto Index = aMatch[i];
		if(vMods[Index].m_Id == m_Menus.m_aTwSelected)
		{
			Selected = Index;
			if(m_Highlight == Index || vMods[Index].m_Valid)
				break;
		}
	}
	if(vMods[Selected].m_Id != m_Menus.m_aTwSelected)
	{
		// 搜索边输入边定位，不抢输入框焦点。
		str_copy(m_Menus.m_aTwSelected, vMods[Selected].m_Id.c_str());
		m_Tab = 0;
		m_Detail.Reset();
		Bridge().ClearBindingEditor();
	}
	Begin(m_List, Left, 53.f);
	for(size_t i = 0; i < Matches; ++i)
	{
		const auto Index = aMatch[i];
		const auto &Mod = vMods[Index];
		Left.HSplitTop(53.f, &Row, &Left);
		const bool Chosen = Index == Selected;
		if(!m_List.AddRect(Row, m_Reveal && Chosen))
			continue;
		Row.HMargin(2.f, &Row);
		const bool Hot = Ui()->MouseHovered(&Row);
		if(Chosen || Hot)
			Row.Draw(Chosen ? ColorRGBA(0.085f, 0.24f, 0.26f, 1.f) : RAISED, IGraphics::CORNER_ALL, 7.f);
		if(Ui()->DoButtonLogic(&m_aRows[Index], 0, &Row, BUTTONFLAG_LEFT) == 1)
		{
			Selected = Index;
			Focus(Mod.m_Id.c_str(), false);
		}
		if(Chosen)
			CUIRect{Row.x, Row.y + 9.f, 3.f, Row.h - 18.f}.Draw(ACCENT, IGraphics::CORNER_ALL, 1.5f);
		Row.VMargin(8.f, &Row);
		CUIRect Glyph, Dot, Top, Bottom;
		Row.VSplitLeft(30.f, &Glyph, &Row);
		Glyph.HMargin((Glyph.h - Glyph.w) * 0.5f, &Glyph);
		Logo(Glyph, Mod);
		Row.VSplitLeft(8.f, nullptr, &Row);
		Row.HMargin(5.f, &Row);
		Row.HSplitTop(21.f, &Top, &Bottom);
		Top.VSplitRight(7.f, &Top, &Dot);
		Dot.HMargin((Dot.h - Dot.w) * 0.5f, &Dot);
		const auto Current = State(Mod);
		Dot.Draw(Current == EState::ACTIVE ? ACCENT : Current == EState::OFF ? ColorRGBA(0.35f, 0.42f, 0.50f, 1.f) : ALERT, IGraphics::CORNER_ALL, 3.5f);
		Top.VSplitRight(4.f, &Top, nullptr);
		Label(Top, Mod.m_Name.empty() ? T("无效插件", "Invalid mod") : Mod.m_Name.c_str(), 14.5f, Chosen ? ACCENT : WHITE);
		const char *pDetail = Mod.m_Description.empty() ? Mod.m_Id.c_str() : Mod.m_Description.c_str();
		Label(Bottom, Current != EState::OFF && Current != EState::ACTIVE ? Status(Mod) : pDetail, 11.7f, Current != EState::OFF && Current != EState::ACTIVE ? ALERT : MUTED);
	}
	m_List.End();
	m_Reveal = false;
	m_Highlight = Selected;
	Details(Area, vMods[Selected]);
}
}
