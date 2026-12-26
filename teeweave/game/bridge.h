#ifndef TEEWEAVE_GAME_BRIDGE_H
#define TEEWEAVE_GAME_BRIDGE_H

#include "internal.h"
#include "bindings.h"
#include "button.h"
#include "filters.h"
#include "follow.h"
#include "mask.h"
#include "paint.h"
#include "request.h"
#include "practice.h"
#include "preview.h"

#include <base/hash.h>
#include <core/mod_page.h>
#include <core/platform.h>
#include <mods/chat_journal.h>
#include <engine/graphics.h>
#include <engine/input.h>
#include <engine/shared/protocol.h>
#include <game/map/render_layer.h>

#include <array>
#include <cmath>
#include <cstdint>
#include <map>
#include <set>
#include <string>

class CComponent;
class CTeeRenderInfo;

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
	void UpdateFollow();
	void FollowState(int NewState, int OldState);
	void Snapshot(bool DummySwapped);
	void Reset();
	void Chat(int ClientId, int Team, const char *pText);
	bool Input(const IInput::CEvent &Event);
	void BindingRow(const CUIRect &Row, const SMod &Mod, size_t Index, bool Chinese);
	void TextRow(const CUIRect &Row, const SMod &Mod, size_t Index, bool Chinese);
	bool Bound(const SMod &Mod, size_t Index) const;
	bool BindingConflict(const SMod &Mod, size_t Index) const;
	void ClearBindingEditor();
	vec2 MouseDelta(vec2 Delta) const;
	void LimitPointer(vec2 &Pos) const;
	void ControlPress(int Index);
	int Controls(int *pData, int Size);
	int PartnerInput(int *pData, int Size, bool Hammer);
	void DummyDisconnected();
	const char *ProfileName(int Conn, const char *pOriginal) const;
	void FinishControls();
	void StopPractice();
	bool Hammer() const { return m_Hammer; }
	bool BlockKill();
	void Death(int Victim, int Killer, int Weapon);
	void SetVoteCaller(int Id) { m_VoteCaller = Id; }
	void Vote();
	void Invite(const char *pLine);
	void Mention(int Id);
	bool Filter(int Id, const char *pText, std::string &Masked);

	void MapLoaded();
	bool HasMapRenderer() const { return m_MapRenderer; }
	bool RenderMap(bool Foreground, const CRenderLayerParams &Params);
	void RenderComponent(CComponent *pComponent);
	vec2 ProjectCursor(vec2 Position, vec2 Center) const;
	float PausedOpacity(int Id) const;
	bool Skip(EFilter Kind) const { return (m_Suppressed & FilterBit(Kind)) != 0; }
	enum class ERange : unsigned
	{
		PLAYERS,
		ITEMS,
		PARTICLES,
		TILES,
		COUNT
	};
	const CRenderRange &Range(ERange Kind) const { return m_aRanges[unsigned(Kind)]; }
	bool SkipParticle(int Sprite) const;
	float SoundGain(int Channel, int Sound) const;
	SLocalSounds LocalSounds() const;
	bool MuteWorld(const SLocalSounds &Local, int Sound, vec2 Pos) const;
	bool MuteJump(int Id) const;

	struct SLook
	{
		ColorRGBA m_Weapon{1.f, 1.f, 1.f, 1.f};
		ColorRGBA m_Hook{1.f, 1.f, 1.f, 1.f};
		vec2 m_Offset{0.f, 0.f};
		float m_Rotation = 0.f;
		vec2 m_Scale{1.f, 1.f};
		int m_Emote = -1;
		int m_Sprite = -1;
		bool m_Emoticon = true;
		bool m_Muzzle = true;
		SPaint m_Paint;
	};
	COutlineMasks m_OutlineMasks;
	SLook ApplyLook(int Id, CTeeRenderInfo &Info, float &Alpha);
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
	char m_aMapId[SHA256_MAXSTRSIZE]{};
	char m_aLayerName[32]{};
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
	std::array<int64_t, 2> m_aLastMessage{};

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
	void RegisterWorld();
	void RegisterControls();
	void RegisterSocial();
	CBindingMap m_Bindings;
	CShortcutStrokes m_Strokes;
	SBindingEditor m_BindingEditor;
	bool m_BindingsDirty = true;
	std::set<std::string, std::less<>> m_BindingFocus;
	void RefreshBindings();
	void SyncManualKeys();
	void BindingFrame();
	void CancelBindings();
	void LegacyAction(const char *pAction, bool Down);
	bool ShortcutInput(const IInput::CEvent &Event);
	void PrepareBindingEditor(const SMod &Mod);
	bool SaveBinding(CBindingMap::SAction &Action, SShortcut Slot, const std::string &Consent);
	bool PlayerText(const char *pId, const char *pKey, const char *pValue);
	void RegisterFollow();
	bool SelectFollow(const char *pOwner);
	struct SPlayerText
	{
		const char *m_pOwner;
		const char *m_pKey;
		const char *m_pValue;
		bool m_FollowSelected = false;
	};
	SPlayerText *m_pPlayerText = nullptr;
	struct SFollow
	{
		std::string m_Owner;
		SFollowTarget m_Target;
		CFollowSession m_Session;
		unsigned m_Generation = 0;
		double m_NextUpdate = 0.;
	};
	SFollow m_Follow;
	double m_NextDirectoryRequest = 0.;
	bool m_AutoConnecting = false;
	bool *m_pFollowRequest = nullptr;
	void RegisterActions();
	void RegisterProfile();
	void RefreshProfiles();
	struct SProfile
	{
		std::string m_Owner, m_Base, m_Name;
		int64_t m_Next = 0;
		bool m_Sent = false;
	};
	std::array<SProfile, 2> m_aProfile;
	void ApplyActions();
	void ClearPending();
	CRequest<int> m_Kill, m_Emote;
	CRequest<bool> m_ConnectDummy;
	int64_t m_LastKill = 0, m_LastEmote = 0, m_LastConnect = 0;
	void RegisterPractice();
	CPractice m_Practice;
	CPreview m_Preview;
	int64_t m_LastPractice = 0;
	bool SendAction(int Conn, const char *pMessage, bool InBackground = false);
	bool Whisper(int Id, const TwValue &Message, bool Reply, int Conn = -1);
	void SubmitActions();
	void ClearActions();
	int m_VoteCaller = -1;
	int m_Mention = -1;
	CRequest<int> m_Ballot;
	struct SArchiveRequest
	{
		std::string m_Id;
		bool m_Name;
		int m_Days;
	};
	struct SChatDelivery
	{
		int m_Team;
		std::vector<SArchiveRequest> m_vRequests;
	};
	CChatJournal m_Journal;
	SChatDelivery *m_pDelivery = nullptr;
	CRequest<bool> *m_pHideLine = nullptr;
	CChatMask *m_pMask = nullptr;
	std::array<CRequest<int>, 2> m_aJoin;
	std::array<CRequest<int>, 2> m_aLock;
	struct SControl
	{
		CRequest<int> m_Direction, m_Jump, m_Hook, m_Weapon;
		CRequest<std::array<int, 2>> m_Aim;
		CRequest<bool> m_Hammer, m_Fire;
		CRequest<int> m_PartnerDirection, m_PartnerJump, m_PartnerHook;
		CRequest<bool> m_PartnerFire;
		CRequest<std::array<int, 2>> m_PartnerAim;
	};
	struct SPartner
	{
		int m_Direction = -2, m_Jump = -1, m_Hook = -1;
		bool m_Fire = false;
		std::array<int, 2> m_Aim{};
		bool operator==(const SPartner &) const = default;
	};
	SPartner m_Partner;
	std::array<CButtonOverlay, 2> m_aFire;
	SControl *m_pControl = nullptr;
	CRequest<std::array<double, 2>> m_Pointer, m_PointerBounds;
	bool m_PreparingPointer = false;
	int m_PointerConnection = -1;
	CRequest<bool> *m_pKill = nullptr;
	CRequest<bool> *m_pDismiss = nullptr;
	CFilterRequests m_Drafts;
	bool m_Hammer = false;
	bool m_HadFocus = false;
	std::array<double, 6> m_Presses{-1., -1., -1., -1., -1., 0.};
	std::array<std::array<int, 6>, 2> m_Changes{};
	CRequest<bool> m_Swap;
	void Focus();
	void RegisterMap();
	void RegisterGeometry();
	void RegisterDraw();
	void RegisterScene();
	void RegisterFilters();
	void PrepareFilters();
	bool AddFilter(const TwCall *pCall, bool Sound);
	std::array<CRequest<CRenderRange>, unsigned(ERange::COUNT)> m_aRangeRequests;
	std::array<CRenderRange, unsigned(ERange::COUNT)> m_aRanges{};
	bool m_ChangingRange = false;
	CFilterRequests m_Filters;
	int m_FilterPhase = 0;
	uint32_t m_Suppressed = 0;
	static constexpr size_t SOUND_GROUPS = unsigned(EFilter::SOUND_MAP) - unsigned(EFilter::SOUND_JUMP);
	std::array<CRequest<float>, SOUND_GROUPS> m_aVolumes;
	std::array<float, SOUND_GROUPS> m_aAttenuation{};
	bool m_ChangingVolume = false;

	void RegisterView();
	void BeginWorld();
	bool LocalSkinName(const TwValue &Value, std::array<char, MAX_SKIN_LENGTH> &Name) const;
	void PrepareLooks();
	struct SFrameCamera
	{
		CRequest<std::array<double, 2>> m_Offset;
		CRequest<std::array<double, 2>> m_Target;
		CRequest<double> m_Zoom;
		CRequest<double> m_Roll;
		CRequest<std::array<double, 2>> m_Aspect;
	};
	SFrameCamera *m_pCamera = nullptr;
	vec2 m_WorldCenter{0.f, 0.f};
	vec2 m_OriginalCenter{0.f, 0.f};
	float m_WorldZoom = 1.f;
	float m_WorldAspect = 0.f;
	vec2 m_CursorWorldScale{1.f, 1.f};
	vec2 m_CursorHudScale{1.f, 1.f};
	vec4 m_WorldBasis{1.f, 0.f, 0.f, 1.f};
	bool m_ApplyCamera = false;
	double m_FrameTime = 0.;
	enum EProperty
	{
		BODY, FEET, SIZE, OPACITY, HOOK, WEAPON, ROTATION, OFFSET_X, OFFSET_Y, SKIN, EMOTE, VISIBLE_WEAPON, SPRITE,
		SCALE_X, SCALE_Y, FLAKES, SPARKLE, EMOTICON, MUZZLE, EYES, PAUSED_OPACITY, FLIP_BODY, PROPERTY_COUNT
	};
	struct SAppearance
	{
		std::array<CRequest<double>, PROPERTY_COUNT> m_aValues;
		CRequest<std::array<char, MAX_SKIN_LENGTH>> m_LocalSkin;
		CRequest<std::array<double, 3>> m_Gradient;
		CRequest<std::array<double, 4>> m_Contour;
		bool m_Used = false;
	};
	std::array<SAppearance, MAX_CLIENTS> m_aLooks;
	bool m_ChangingLook = false;
	bool m_ApplyingLook = false;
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
