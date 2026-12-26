#ifndef TEEWEAVE_GAME_BINDINGS_H
#define TEEWEAVE_GAME_BINDINGS_H

#include <core/bindings.h>
#include <game/client/lineinput.h>
#include <game/client/ui.h>

#include <array>

namespace tw
{
// 按键读取器、编辑框和确认按钮必须有稳定的地址，不能使用会随目录扫描重排的插件地址。
struct SBindingEditor
{
	struct SKeyRow
	{
		CButtonContainer m_Read, m_Clear, m_Confirm, m_Cancel;
		int64_t m_ErrorUntil = 0;
	};
	struct STextRow
	{
		CLineInputBuffered<513> m_Input;
		CButtonContainer m_Apply;
		char m_aHint[96]{};
		bool m_Loaded = false;
		const char *m_pFeedback = nullptr;
		int64_t m_Until = 0;
	};
	struct SConflict
	{
		std::string m_Action;
		SShortcut m_Slot;
		std::string m_Peer;
		std::string m_Command;
	};
	std::string m_Id, m_Digest;
	std::array<SKeyRow, 64> m_aKeys;
	std::array<STextRow, 64> m_aTexts;
	SConflict m_Conflict;
	CLineInput *m_pEditing = nullptr;
	int m_Capture = -1;
	bool m_CaptureShown = false;
	bool m_ConflictShown = false;
	bool m_EditShown = false;
	int64_t m_NextScan = 0;
};
}

#endif
