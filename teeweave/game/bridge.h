#ifndef TEEWEAVE_GAME_BRIDGE_H
#define TEEWEAVE_GAME_BRIDGE_H

#include "internal.h"

#include <core/mod_page.h>
#include <core/platform.h>
#include <engine/graphics.h>
#include <engine/input.h>

#include <array>
#include <cmath>
#include <cstdint>
#include <map>
#include <string>

class CComponent;

namespace tw
{
class CBridge
{
public:
	explicit CBridge(CGameClient &Game);
	CPlatform &Platform() { return m_Platform; }
	void Start();
	void Shutdown();
	void Frame();
	void Snapshot(bool DummySwapped);
	void Reset();
	void Chat(int ClientId, int Team, const char *pText);
	void Input(const IInput::CEvent &Event);

	void MapLoaded();
	bool HasMapRenderer() const { return m_MapRenderer; }
	bool RenderMap(bool Foreground, const CRenderLayerParams &Params);
	void RenderComponent(CComponent *pComponent);
	bool ReplaceScoreboard();
	const char *ManagerProvider() const { return m_ModPage.Provider(); }
	bool ManagerPage(const CScreenRect &Area, const SPageFrame &Frame, CModPage::SAction &Action);
	void Options(const char *pId, const CScreenRect &Area, vec2 Cursor, bool Clicked, bool Held);

private:
	CGameClient &m_Game;
	CPlatform m_Platform;
	CModPage m_ModPage;
	SGameContext m_Context;
	bool m_Running = false;
	bool m_HasMap = false;
	bool m_MapRenderer = false;
	bool m_RefreshMap = false;
	bool m_Drawing = false;
	bool m_ScreenDraw = false;
	int m_SceneCount = 0;
	struct SViewport
	{
		const char *m_pOwner = nullptr;
		CScreenRect m_Window{0, 0, 0, 0};
		CScreenRect m_World{0, 0, 0, 0};
	};
	SViewport m_View;
	SViewport m_Panel;
	class CCanvas
	{
		IGraphics *m_pGraphics = nullptr;
		CScreenRect m_Original{0, 0, 0, 0};

	public:
		CCanvas(CBridge &Bridge, const char *pOwner);
		~CCanvas();
	};
	static bool ValidColor(double Value);
	static ColorRGBA Color(double Value);
	int64_t m_LastFrame = 0;
	int64_t m_LastMessage = 0;

	struct SSetting
	{
		const char *m_pName;
		int *m_pTarget;
		int m_Min;
		int m_Max;
		std::string m_Owner;
		int m_Value = 0;
		int m_PlayerValue = 0;
		bool m_PlayerChanged = false;
	};
	std::array<SSetting, 6> m_aSettings;
	SSetting *FindSetting(const TwValue &Key);
	void World(const char *pEvent);
	bool Screen(const char *pEvent, const char *pSlot = nullptr);

	// 结果仅借用至下一次服务调用，不把上游对象、容器和内存所有权跨 ABI 暴露。
	std::array<double, 8192> m_aResult;
	TwValue Values(std::initializer_list<double> Data);
	void RegisterGame();
	void RegisterMap();
	void RegisterDraw();
	void RegisterScene();
	void RegisterTextures();
	void RegisterBatches();
	static bool ValidSprites(const TwValue &Batch);

	// 公开编号只在单个 Mod 和本轮地图中有效，图形容器始终归宿主管理。
	struct SBatch
	{
		int m_Container = -1;
		size_t m_Size = 0;
	};
	struct SBatches
	{
		std::map<int, SBatch> m_Items;
		size_t m_Quads = 0;
	};
	std::map<std::string, SBatches, std::less<>> m_Batches;
	size_t m_CachedQuads = 0;
	size_t m_Uploads = 0;
	size_t m_CachedBatches = 0;
	bool Cache(const char *pOwner, int Id, const TwValue &Batch);
	void FreeBatch(SBatches &Batches, SBatch &Batch);
	void ClearBatches(bool KeepRetained);
	void Ready();
	void DropRenderer();
	bool InWorld() const;
	bool Playing() const;
	bool ShowHud() const;
	struct SPageDraw
	{
		const SPageFrame &m_Frame;
		CModPage::SAction &m_Action;
	};
	bool Draw(const char *pEvent, const char *pSlot, bool WorldSpace, std::initializer_list<TwValue> Args, SPageDraw *pPage = nullptr);

	// 对动态参数做范围检查后再窄化，避免脚本用 NaN 或极端数值触发未定义行为。
	static bool Fits(double Value, double Max = 16777216.0)
	{
		return std::isfinite(Value) && std::abs(Value) <= Max;
	}
	static bool Index(double Value, int Count)
	{
		return Value >= 0 && Value < Count && std::trunc(Value) == Value;
	}
};
}

#endif
