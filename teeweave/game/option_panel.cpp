#include "bridge.h"

#include <base/str.h>
#include <base/time.h>

#include <engine/shared/config.h>
#include <engine/textrender.h>
#include <game/client/components/menus.h>
#include <game/client/gameclient.h>

#include <algorithm>

void CMenus::RenderTeeWeaveOptions(CUIRect MainView)
{
	auto &Platform = GameClient()->m_pTeeWeave->Platform();
	const auto Options = Platform.Options(m_aTwOptions);
	const bool Chinese = str_find_nocase(g_Config.m_ClLanguagefile, "chinese") != nullptr;
	const auto Label = [&](const CUIRect &Rect, const char *pText, int Align = TEXTALIGN_ML) {
		SLabelProperties Props;
		Props.m_MaxWidth = Rect.w;
		Props.m_EllipsisAtEnd = true;
		Ui()->DoLabel(&Rect, pText, 14.f, Align, Props);
	};
	const auto Report = [&](bool Saved) {
		m_TwOptionErrorUntil = Saved ? 0 : time_get() + time_freq() * 5;
	};

	CUIRect Footer, Reset;
	MainView.Margin(6.f, &MainView);
	MainView.HSplitBottom(28.f, &MainView, &Footer);
	MainView.HSplitBottom(8.f, &MainView, nullptr);
	Footer.VSplitRight(128.f, &Footer, &Reset);
	static CButtonContainer s_Reset, s_PrevPage, s_NextPage;
	if(DoButton_Menu(&s_Reset, Chinese ? "恢复默认值" : "Reset defaults", 0, &Reset))
		Report(Platform.ResetOptions(m_aTwOptions));

	const int Rows = std::max(1, int(MainView.h / 44.f));
	const int Pages = (int(Options.size()) + Rows - 1) / Rows;
	m_TwOptionPage = std::clamp(m_TwOptionPage, 0, std::max(0, Pages - 1));
	if(Pages > 1)
	{
		CUIRect Prev, Next, Page;
		Footer.VSplitLeft(30.f, &Prev, &Footer);
		Footer.VSplitLeft(56.f, &Page, &Footer);
		Footer.VSplitLeft(30.f, &Next, &Footer);
		Footer.VSplitLeft(12.f, nullptr, &Footer);
		if(DoButton_Menu(&s_PrevPage, "<", 0, &Prev))
			m_TwOptionPage = (m_TwOptionPage + Pages - 1) % Pages;
		if(DoButton_Menu(&s_NextPage, ">", 0, &Next))
			m_TwOptionPage = (m_TwOptionPage + 1) % Pages;
		char aPage[32];
		str_format(aPage, sizeof(aPage), "%d / %d", m_TwOptionPage + 1, Pages);
		Label(Page, aPage, TEXTALIGN_MC);
	}
	if(time_get() < m_TwOptionErrorUntil)
	{
		TextRender()->TextColor(ColorRGBA(1.f, 0.65f, 0.55f, 1.f));
		Label(Footer, Chinese ? "更改失败，请检查 F1 日志或存储空间。" : "Change failed. Check the F1 log or storage.");
		TextRender()->TextColor(TextRender()->DefaultTextColor());
	}
	else
		Label(Footer, Chinese ? "松开滑块后自动保存。仅影响当前 Mod。" : "Saved on release for this Mod only.");

	// 控件身份固定在宿主，避免热重载后沿用已释放的 Mod 对象地址。
	struct SControls
	{
		CButtonContainer m_Less, m_More, m_Slider;
	};
	static SControls s_aControls[tw::SOption::MAX_OPTIONS];
	for(int i = Rows * m_TwOptionPage; i < std::min(int(Options.size()), Rows * (m_TwOptionPage + 1)); ++i)
	{
		const auto &Option = Options[i];
		auto &Controls = s_aControls[i];
		CUIRect Row, Less, More;
		MainView.HSplitTop(38.f, &Row, &MainView);
		MainView.HSplitTop(6.f, nullptr, &MainView);
		Row.Draw(ColorRGBA(0.8f, 0.9f, 1.f, 0.08f), IGraphics::CORNER_ALL, 5.f);
		Row.VMargin(10.f, &Row);
		Row.HMargin(6.f, &Row);
		Row.VSplitRight(30.f, &Row, &More);
		Row.VSplitRight(5.f, &Row, nullptr);
		Row.VSplitRight(30.f, &Row, &Less);
		Row.VSplitRight(12.f, &Row, nullptr);
		int Value = Option.m_Value;
		const bool Slider = Option.m_vChoices.empty();
		if(Slider)
		{
			Row.HMargin(2.f, &Row);
			Ui()->DoScrollbarOption(&Controls.m_Slider, &Value, &Row, Option.m_Label.c_str(), Option.m_Min, Option.m_Max,
				&CUi::ms_LinearScrollbarScale, CUi::SCROLLBAR_OPTION_DELAYUPDATE);
		}
		else
		{
			CUIRect Choice;
			Row.VSplitMid(&Row, &Choice, 10.f);
			Label(Row, Option.m_Label.c_str());
			Choice.Draw(ColorRGBA(0.15f, 0.48f, 0.51f, 0.5f), IGraphics::CORNER_ALL, 5.f);
			Label(Choice, Option.m_vChoices[Value - 1].c_str(), TEXTALIGN_MC);
		}

		if(DoButton_Menu(&Controls.m_Less, Slider ? "-" : "<", 0, &Less))
			Value = !Slider && Value == Option.m_Min ? Option.m_Max : std::max(Option.m_Min, Value - 1);
		if(DoButton_Menu(&Controls.m_More, Slider ? "+" : ">", 0, &More))
			Value = !Slider && Value == Option.m_Max ? Option.m_Min : std::min(Option.m_Max, Value + 1);
		if(Value != Option.m_Value)
			Report(Platform.SetOption(m_aTwOptions, Option.m_Key, Value));
	}
}
