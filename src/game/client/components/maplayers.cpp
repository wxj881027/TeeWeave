/* (c) Magnus Auvinen. See licence.txt in the root of the distribution for more information. */
/* If you are missing that file, acquire a complete release at teeworlds.com.                */
#include "maplayers.h"

#include <engine/map.h>

#include <game/bridge.h>
#include <game/client/gameclient.h>
#include <game/localization.h>

CMapLayers::CMapLayers(ERenderType Type, bool OnlineOnly)
{
	m_Type = Type;
	m_OnlineOnly = OnlineOnly;

	// static parameters for ingame rendering
	m_Params.m_RenderType = m_Type;
	m_Params.m_RenderInvalidTiles = false;
	m_Params.m_RenderTileBorder = true;
}

void CMapLayers::OnInit()
{
	m_pLayers = Layers();
	m_pImages = &GameClient()->m_MapImages;
	m_MapRenderer.Clear();
}

CCamera *CMapLayers::GetCurCamera()
{
	return &GameClient()->m_Camera;
}

void CMapLayers::OnMapLoad()
{
	char aCaption[64 + MAX_MAP_LENGTH];
	str_format(aCaption, sizeof(aCaption), "%s: %s", Localize("Loading map"), m_pLayers->Map()->BaseName());

	FCallbackMapRendererInit ProgressBarCallback = [&](int GroupId, int NumGroups, int LayerId, int NumLayers) {
		GameClient()->m_Menus.RenderLoadingDirect(aCaption, Localize("Initializing layers"), std::make_optional((GroupId + (float)LayerId / NumLayers) / (float)NumGroups));
	};

	// can't do that in CMapLayers::OnInit, because some of this interfaces are not available yet
	m_MapRenderer.OnInit(Graphics(), TextRender(), RenderMap());

	m_EnvEvaluator = CEnvelopeState(m_pLayers->Map(), m_OnlineOnly);
	m_EnvEvaluator.OnInterfacesInit(GameClient());
	// 替换只接管游戏前景和背景，菜单地图、实体模式专用背景保持独立。
	m_SceneUsed = false;
	m_RendererLoaded = false;
	const bool External = (this == &GameClient()->m_MapLayersBackground || this == &GameClient()->m_MapLayersForeground) && GameClient()->m_pTeeWeave->HasMapRenderer();
	if(External)
	{
		m_MapRenderer.Clear();
		return;
	}
	m_MapRenderer.Load(m_Type, m_pLayers, m_pImages, &m_EnvEvaluator, ProgressBarCallback, true);
	m_RendererLoaded = true;
}

void CMapLayers::OnStateChange(int NewState, int OldState)
{
	if(NewState < IClient::STATE_ONLINE && m_pLayers == Layers())
	{
		m_MapRenderer.Clear();
		m_RendererLoaded = false;
		m_SceneUsed = false;
	}
}

void CMapLayers::EnsureRenderer()
{
	if(!m_RendererLoaded)
	{
		m_MapRenderer.Load(m_Type, m_pLayers, m_pImages, &m_EnvEvaluator, std::nullopt, true);
		m_RendererLoaded = true;
	}
}

void CMapLayers::RenderScene(vec2 Center, float Zoom)
{
	// 复用本帧的包络时间和贴图。独立视角不重复触发外部地图回调，也不改变主相机。
	EnsureRenderer();
	m_SceneUsed = true;
	auto Params = m_Params;
	Params.m_Center = Center;
	Params.m_Zoom = Zoom;
	m_MapRenderer.Render(Params);
}

void CMapLayers::OnRender()
{
	if(m_OnlineOnly && Client()->State() != IClient::STATE_ONLINE && Client()->State() != IClient::STATE_DEMOPLAYBACK)
		return;

	m_EnvEvaluator.Update();

	// dynamic parameters for ingame rendering
	m_Params.m_EntityOverlayVal = m_Type == RENDERTYPE_FULL_DESIGN ? 0 : g_Config.m_ClOverlayEntities;
	m_Params.m_Center = GetCurCamera()->m_Center;
	m_Params.m_Zoom = GetCurCamera()->m_Zoom;
	m_Params.m_RenderText = g_Config.m_ClTextEntities;
	m_Params.m_DebugRenderGroupClips = g_Config.m_DbgRenderGroupClips;
	m_Params.m_DebugRenderQuadClips = g_Config.m_DbgRenderQuadClips;
	m_Params.m_DebugRenderClusterClips = g_Config.m_DbgRenderClusterClips;
	m_Params.m_DebugRenderTileClips = g_Config.m_DbgRenderTileClips;

	const bool SceneUsed = m_SceneUsed;
	m_SceneUsed = false;
	if((this == &GameClient()->m_MapLayersBackground || this == &GameClient()->m_MapLayersForeground) && GameClient()->m_pTeeWeave->HasMapRenderer())
	{
		// 外部渲染器接管主画面时，只有子视角仍在使用才保留原版资源。
		if(m_RendererLoaded && !SceneUsed)
		{
			m_MapRenderer.Clear();
			m_RendererLoaded = false;
		}
		if(GameClient()->m_pTeeWeave->RenderMap(this == &GameClient()->m_MapLayersForeground, m_Params))
		{
			if(this == &GameClient()->m_MapLayersBackground)
				Graphics()->MapScreenToInterface(m_Params.m_Center.x, m_Params.m_Center.y, m_Params.m_Zoom);
			return;
		}
	}
	// 热重载、禁用或回调失败后，在首次需要时重建原版资源。
	EnsureRenderer();
	auto Params = m_Params;
	if(this == &GameClient()->m_MapLayersBackground || this == &GameClient()->m_MapLayersForeground)
	{
		Params.m_SkipDetail = GameClient()->m_pTeeWeave->Skip(tw::EFilter::DETAIL);
		Params.m_SkipQuads = GameClient()->m_pTeeWeave->Skip(tw::EFilter::QUADS);
		Params.m_TileRange = GameClient()->m_pTeeWeave->Range(tw::CBridge::ERange::TILES);
	}
	m_MapRenderer.Render(Params);
}
