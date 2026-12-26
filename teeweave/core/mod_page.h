#ifndef TEEWEAVE_CORE_MOD_PAGE_H
#define TEEWEAVE_CORE_MOD_PAGE_H

#include <teeweave/sdk.h>

#include <array>
#include <span>
#include <string>
#include <string_view>

namespace tw
{
class CPlatform;
struct SMod;

// 这些行号只在一次页面回调中有效，不跨目录刷新借用 Mod 或控件地址。
struct SPageFrame
{
	double m_Width = 0, m_Height = 0, m_X = -1, m_Y = -1;
	bool m_Clicked = false, m_Held = false, m_Released = false;
	int m_Wheel = 0;
	bool m_Chinese = true;
	double m_Delta = 0;
	std::span<const double> m_Rows;
	std::span<const double> m_States;
	const char *m_pFocus = "";
	const char *m_pFeedback = "";
};

class CModPage
{
public:
	enum class EAction
	{
		NONE,
		TOGGLE,
		SET,
		RESET,
		CUSTOM,
		DETAILS,
		REVIEW,
	};
	struct SAction
	{
		EAction m_Type = EAction::NONE;
		std::string m_Id;
		std::string m_Key;
		int m_Value = 0;
	};

	explicit CModPage(CPlatform &Platform);
	const char *Provider() const;
	bool Render(const SPageFrame &Frame, SAction &Result);

private:
	CPlatform &m_Platform;
	const SPageFrame *m_pFrame = nullptr;
	const char *m_pOwner = nullptr;
	SAction m_Action;
	std::array<double, 5> m_aNumbers{};
	std::string m_Text;

	bool CanToggle(const SMod &Mod) const;
	const SMod *Row(const TwCall *pCall) const;
	TwValue Field(const SMod &Mod, std::string_view Key);
	TwValue Request(const SMod &Mod, const TwValue *p);
};
}
#endif
