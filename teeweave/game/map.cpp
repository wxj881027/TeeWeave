#include "bridge.h"

#include <base/str.h>
#include <engine/map.h>
#include <engine/shared/config.h>

#include <game/client/gameclient.h>
#include <game/gamecore.h>
#include <game/map/render_layer.h>
#include <game/mapitems.h>

#include <algorithm>
#include <cmath>
#include <cstddef>

namespace tw
{
namespace
{
// 地图文件来自服务器，不能仅凭脚本请求的下标把原始记录强转为任意图层。
template<class T>
const T *MapItem(IMap *pMap, int Type, double Index, size_t Required = sizeof(T))
{
	int Start, Count;
	pMap->GetType(Type, &Start, &Count);
	if(!(Index >= 0 && Index < Count && std::trunc(Index) == Index))
		return nullptr;
	const int Id = Start + static_cast<int>(Index);
	if(pMap->GetItemSize(Id) < static_cast<int>(Required))
		return nullptr;
	return static_cast<const T *>(pMap->GetItem(Id));
}

const CMapItemLayerTilemap_v2 *TileLayer(IMap *pMap, double Layer)
{
	const auto *pTiles = MapItem<CMapItemLayerTilemap_v2>(pMap, MAPITEMTYPE_LAYER, Layer);
	if(!pTiles || pTiles->m_Layer.m_Type != LAYERTYPE_TILES || pTiles->m_Width <= 0 || pTiles->m_Height <= 0)
		return nullptr;
	return pTiles;
}

const CMapItemLayerQuads *QuadLayer(IMap *pMap, double Layer)
{
	const auto *pQuads = MapItem<CMapItemLayerQuads>(pMap, MAPITEMTYPE_LAYER, Layer, offsetof(CMapItemLayerQuads, m_aName));
	if(!pQuads || pQuads->m_Layer.m_Type != LAYERTYPE_QUADS || pQuads->m_NumQuads < 0)
		return nullptr;
	return pQuads;
}

// 数据块可能已被原版缓冲上传逻辑释放。每次重新借用，先触发延迟解包再检查实际长度。
template<class T>
const T *LayerData(IMap *pMap, int Data, int64_t Count)
{
	if(Data < 0 || Data >= pMap->NumData())
		return nullptr;
	const auto *pData = static_cast<const T *>(pMap->GetData(Data));
	return pData && Count <= pMap->GetDataSize(Data) / int(sizeof(T)) ? pData : nullptr;
}
}

void CBridge::MapLoaded()
{
	m_Preview.Reset();
	sha256_str(m_Game.Map()->Sha256(), m_aMapId, sizeof(m_aMapId));
	m_HasMap = true;
	Ready();
}

void CBridge::Ready()
{
	const auto Args = {TwNumber(m_Game.Collision()->GetWidth()), TwNumber(m_Game.Collision()->GetHeight())};
	if(m_RefreshMap)
		m_Platform.EmitNew("game.map_ready", Args, &m_Context);
	else
		m_Platform.Emit("game.map_ready", Args, &m_Context);
	m_RefreshMap = false;
	if(m_MapRenderer)
		return;
	// 接管时只保留一个资源所有者。两个绘制阶段和生命周期缺一则保留原版。
	if(m_Platform.Selected("map", "map.load") && m_Platform.Selected("map", "map.background") &&
		m_Platform.Selected("map", "map.foreground") && m_Platform.Selected("map", "map.unload"))
	{
		m_MapRenderer = true;
		if(!m_Platform.Replace("map", "map.load", Args, &m_Context))
			DropRenderer();
	}
}

void CBridge::DropRenderer()
{
	if(!m_MapRenderer)
		return;
	m_MapRenderer = false;
	m_Platform.Replace("map", "map.unload", {}, &m_Context);
}

bool CBridge::RenderMap(bool Foreground, const CRenderLayerParams &Params)
{
	m_Context.m_pLayerParams = &Params;
	const bool Handled = Draw(Foreground ? "map.foreground" : "map.background", "map", true,
		{TwNumber(Params.m_Center.x), TwNumber(Params.m_Center.y), TwNumber(Params.m_Zoom), TwNumber(Params.m_EntityOverlayVal)});
	m_Context.m_pLayerParams = nullptr;
	if(!Handled)
		DropRenderer();
	return Handled;
}

void CBridge::RegisterMap()
{
	m_Platform.Event("game.map_ready", "number,number", "", "Map width and height in tiles, including reload.");
	m_Platform.Event("map.load", "number,number", "", "Selected map renderer: width and height in tiles. Return true if ready.");
	m_Platform.Event("map.background", "number,number,number,number", "", "Selected map renderer: center x, y, zoom, entity opacity percent. Return true if rendered.");
	m_Platform.Event("map.foreground", "number,number,number,number", "", "Selected map renderer: center x, y, zoom, entity opacity percent. Return true if rendered.");
	m_Platform.Event("map.unload", "", "", "Selected map renderer: release map resources, including partially initialized ones.");

	m_Platform.Register("map.fingerprint", "->string", "", "SHA-256 of the loaded map as lowercase hex. Empty if no map is active. Does not expose a path.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		return TwString(Self.m_HasMap ? Self.m_aMapId : "");
	}, this);
	m_Platform.Register("map.overlay", "->number", "", "Percentage of DDNet entity overlay, 0 to 100. Read only.", [](void *, const TwCall *) {
		return TwNumber(g_Config.m_ClOverlayEntities);
	}, this);
	m_Platform.Register("map.layer_name", "number->string", "", "Name of a quad or tile layer, empty for unnamed, invalid or legacy layers.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return TwString("");
		auto *pMap = Self.m_Game.Map();
		const auto Id = pCall->args[0].number;
		const auto *pQuads = MapItem<CMapItemLayerQuads>(pMap, MAPITEMTYPE_LAYER, Id);
		if(pQuads && pQuads->m_Layer.m_Type == LAYERTYPE_QUADS && pQuads->m_Version >= 2)
			return TwString(IntsToStr(pQuads->m_aName, std::size(pQuads->m_aName), Self.m_aLayerName, sizeof(Self.m_aLayerName)) ? Self.m_aLayerName : "");
		const auto *pTiles = MapItem<CMapItemLayerTilemap_v3Teeworlds>(pMap, MAPITEMTYPE_LAYER, Id);
		if(pTiles && pTiles->m_Layer.m_Type == LAYERTYPE_TILES && pTiles->m_Version >= 3)
			return TwString(IntsToStr(pTiles->m_aName, std::size(pTiles->m_aName), Self.m_aLayerName, sizeof(Self.m_aLayerName)) ? Self.m_aLayerName : "");
		return TwString("");
	}, this);
	m_Platform.Register("map.image_name", "number->string", "", "Image name from the active map. No file lookup or image data.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return TwString("");
		auto *pMap = Self.m_Game.Map();
		const auto *pImage = MapItem<CMapItemImage_v1>(pMap, MAPITEMTYPE_IMAGE, pCall->args[0].number);
		if(!pImage || !Index(pImage->m_ImageName, pMap->NumData()))
			return TwString("");
		const char *pName = pMap->GetDataString(pImage->m_ImageName);
		return TwString(pName && str_length(pName) <= 128 && str_utf8_check(pName) ? pName : "");
	}, this);
	m_Platform.Register("map.info", "->numbers", "", "Width and height in tiles, group count, layer count. All map indices are zero-based.", [](void *pUser, const TwCall *) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		const auto *pCollision = Self.m_Game.Collision();
		const auto *pLayers = Self.m_Game.Layers();
		return Self.Values({double(pCollision->GetWidth()), double(pCollision->GetHeight()), double(pLayers->NumGroups()), double(pLayers->NumLayers())});
	}, this);
	m_Platform.Register("map.solid", "number,number->bool", "", "World x, y -> DDNet point collision. 32 units per tile.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		return TwBool(Self.m_HasMap && Fits(p[0].number) && Fits(p[1].number) &&
			      Self.m_Game.Collision()->CheckPoint(float(p[0].number), float(p[1].number)));
	}, this);
	m_Platform.Register("map.solids", "numbers->numbers", "", "Batch of up to 2048 world x,y pairs -> collision flags (1 solid, 0 clear).", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Batch = pCall->args[0];
		if(Batch.size > 4096 || Batch.size % 2 != 0 || (Batch.size && !Batch.data))
			return TwError("invalid map.solids batch");
		if(!Self.m_HasMap)
			return Self.Values({});
		const auto *p = static_cast<const double *>(Batch.data);
		const auto *pCollision = Self.m_Game.Collision();
		for(size_t i = 0; i < Batch.size; i += 2)
		{
			if(!Fits(p[i]) || !Fits(p[i + 1]))
				return TwError("invalid world coordinates");
			Self.m_aResult[i / 2] = pCollision->CheckPoint(float(p[i]), float(p[i + 1])) ? 1.0 : 0.0;
		}
		return TwNumbers(Self.m_aResult.data(), Batch.size / 2);
	}, this);
	m_Platform.Register("map.tile", "number,number->numbers", "", "World x, y -> game index, flags, front index, flags. Empty without a map.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap || !Fits(p[0].number) || !Fits(p[1].number))
			return Self.Values({});
		const auto *pCollision = Self.m_Game.Collision();
		const int Id = pCollision->GetPureMapIndex(float(p[0].number), float(p[1].number));
		return Self.Values({double(pCollision->GetTileIndex(Id)), double(pCollision->GetTileFlags(Id)),
			double(pCollision->GetFrontTileIndex(Id)), double(pCollision->GetFrontTileFlags(Id))});
	}, this);
	m_Platform.Register("map.intersect", "number,number,number,number->numbers", "", "World x1,y1,x2,y2 up to 8192 units -> tile, hit x,y, last clear x,y.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto *p = pCall->args;
		if(!Self.m_HasMap)
			return Self.Values({});
		if(!Fits(p[0].number) || !Fits(p[1].number) || !Fits(p[2].number) || !Fits(p[3].number))
			return TwError("invalid line coordinates");
		const vec2 Start{float(p[0].number), float(p[1].number)};
		const vec2 End{float(p[2].number), float(p[3].number)};
		if(distance(Start, End) > 8192.f)
			return TwError("line query exceeds 8192 units");
		vec2 Hit, Before;
		const int Type = Self.m_Game.Collision()->IntersectLine(Start, End, &Hit, &Before);
		return Self.Values({double(Type), Hit.x, Hit.y, Before.x, Before.y});
	}, this);
	m_Platform.Register("map.group", "number->numbers", "", "Group ID -> first layer, count, offset x,y, parallax x,y, clipping, clip x,y,w,h.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		auto *pMap = Self.m_Game.Map();
		const auto *pGroup = MapItem<CMapItemGroup_v1>(pMap, MAPITEMTYPE_GROUP, pCall->args[0].number);
		if(!pGroup)
			return Self.Values({});
		const auto *pClip = pGroup->m_Version >= 2 ? MapItem<CMapItemGroup>(pMap, MAPITEMTYPE_GROUP, pCall->args[0].number) : nullptr;
		return Self.Values({double(pGroup->m_StartLayer), double(pGroup->m_NumLayers), double(pGroup->m_OffsetX), double(pGroup->m_OffsetY),
			double(pGroup->m_ParallaxX), double(pGroup->m_ParallaxY), pClip ? pClip->m_UseClipping : 0.,
			pClip ? pClip->m_ClipX : 0., pClip ? pClip->m_ClipY : 0., pClip ? pClip->m_ClipW : 0., pClip ? pClip->m_ClipH : 0.});
	}, this);
	m_Platform.Register("map.layer", "number->numbers", "", "Layer ID -> type, flags, width or quad count, height, tile flags, image, tile RGBA channels and envelope ID/offset.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		auto *pMap = Self.m_Game.Map();
		const double Id = pCall->args[0].number;
		if(const auto *pTiles = TileLayer(pMap, Id))
			return Self.Values({double(LAYERTYPE_TILES), double(pTiles->m_Layer.m_Flags), double(pTiles->m_Width), double(pTiles->m_Height),
				double(pTiles->m_Flags), double(pTiles->m_Image), double(pTiles->m_Color.r), double(pTiles->m_Color.g),
				double(pTiles->m_Color.b), double(pTiles->m_Color.a), double(pTiles->m_ColorEnv), double(pTiles->m_ColorEnvOffset)});
		if(const auto *pQuads = QuadLayer(pMap, Id))
			return Self.Values({double(LAYERTYPE_QUADS), double(pQuads->m_Layer.m_Flags), double(pQuads->m_NumQuads), 0., 0., double(pQuads->m_Image)});
		return Self.Values({});
	}, this);
	m_Platform.Register("map.tiles", "number,number,number->numbers", "", "Design, game or front layer ID, row-major starting cell, count up to 4096 -> tile index and flags pairs.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		auto *pMap = Self.m_Game.Map();
		const auto *p = pCall->args;
		const auto *pLayer = TileLayer(pMap, p[0].number);
		if(!pLayer || !Index(p[2].number, 4097))
			return Self.Values({});
		int Data = pLayer->m_Data;
		const auto *pFront = Self.m_Game.Layers()->FrontLayer();
		if(pLayer == pFront)
			Data = pFront->m_Front;
		else if(pLayer->m_Flags != 0 && pLayer != Self.m_Game.Layers()->GameLayer())
			return Self.Values({});
		const auto *pTiles = LayerData<CTile>(pMap, Data, int64_t(pLayer->m_Width) * pLayer->m_Height);
		if(!pTiles)
			return Self.Values({});
		const int Cells = pLayer->m_Width * pLayer->m_Height;
		if(!Index(p[1].number, Cells))
			return Self.Values({});
		const int Start = static_cast<int>(p[1].number);
		const int Limit = std::min(Cells - Start, static_cast<int>(p[2].number));
		for(int i = 0; i < Limit; ++i)
		{
			Self.m_aResult[2 * i] = pTiles[Start + i].m_Index;
			Self.m_aResult[2 * i + 1] = pTiles[Start + i].m_Flags;
		}
		return TwNumbers(Self.m_aResult.data(), size_t(Limit) * 2);
	}, this);
	m_Platform.Register("map.entities", "number,number,number->numbers", "", "Tele, speedup, switch or tune layer ID, row-major start, count up to 1024 -> type, flags, number, delay, force, max speed, angle per cell.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		auto *pMap = Self.m_Game.Map();
		const auto *p = pCall->args;
		const auto *pLayer = TileLayer(pMap, p[0].number);
		if(!pLayer || !Index(p[2].number, 1025))
			return Self.Values({});
		const int64_t Cells = int64_t(pLayer->m_Width) * pLayer->m_Height;
		if(Cells > INT32_MAX || !Index(p[1].number, int(Cells)))
			return Self.Values({});
		const int Start = int(p[1].number);
		const int Count = std::min(int(Cells) - Start, int(p[2].number));
		const auto *pLayers = Self.m_Game.Layers();
		const auto *pTele = pLayer == pLayers->TeleLayer() ? LayerData<CTeleTile>(pMap, pLayers->TeleLayer()->m_Tele, Cells) : nullptr;
		const auto *pSpeed = pLayer == pLayers->SpeedupLayer() ? LayerData<CSpeedupTile>(pMap, pLayers->SpeedupLayer()->m_Speedup, Cells) : nullptr;
		const auto *pSwitch = pLayer == pLayers->SwitchLayer() ? LayerData<CSwitchTile>(pMap, pLayers->SwitchLayer()->m_Switch, Cells) : nullptr;
		const auto *pTune = pLayer == pLayers->TuneLayer() ? LayerData<CTuneTile>(pMap, pLayers->TuneLayer()->m_Tune, Cells) : nullptr;
		if(!pTele && !pSpeed && !pSwitch && !pTune)
			return Self.Values({});
		for(int i = 0; i < Count; ++i)
		{
			const int Id = Start + i;
			double *pOut = Self.m_aResult.data() + 7 * i;
			pOut[0] = pTele ? pTele[Id].m_Type : pSpeed ? pSpeed[Id].m_Type : pSwitch ? pSwitch[Id].m_Type : pTune[Id].m_Type;
			pOut[1] = pSwitch ? pSwitch[Id].m_Flags : 0;
			pOut[2] = pTele ? pTele[Id].m_Number : pTune ? pTune[Id].m_Number : pSwitch ? pSwitch[Id].m_Number : 0;
			pOut[3] = pSwitch ? pSwitch[Id].m_Delay : 0;
			pOut[4] = pSpeed ? pSpeed[Id].m_Force : 0;
			pOut[5] = pSpeed ? pSpeed[Id].m_MaxSpeed : 0;
			pOut[6] = pSpeed ? pSpeed[Id].m_Angle : 0;
		}
		return TwNumbers(Self.m_aResult.data(), size_t(Count) * 7);
	}, this);
	m_Platform.Register("map.world_quads", "number,number,number,number->numbers", "", "World draw pass only. Group, layer, start, count (1..512). Four perimeter x,y,RGBA triples followed by position and color envelope IDs per quad. Applies current envelopes and parallax, before group clip.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.InWorld() || !Self.m_Drawing || Self.m_ScreenDraw || Self.m_Panel.m_pOwner)
			return Self.Values({});
		const auto *p = pCall->args;
		auto &Game = Self.m_Game;
		auto *pMap = Game.Map();
		const auto *pGroup = MapItem<CMapItemGroup_v1>(pMap, MAPITEMTYPE_GROUP, p[0].number);
		const auto *pLayer = QuadLayer(pMap, p[1].number);
		if(!pGroup || !pLayer || pGroup->m_StartLayer < 0 || p[1].number < pGroup->m_StartLayer ||
			p[1].number - pGroup->m_StartLayer >= pGroup->m_NumLayers || !Index(pLayer->m_Data, pMap->NumData()) ||
			!Index(p[2].number, pLayer->m_NumQuads) || !Index(p[3].number, 513) || p[3].number < 1)
			return Self.Values({});
		const auto *pQuads = static_cast<const CQuad *>(pMap->GetDataSwapped(pLayer->m_Data));
		if(!pQuads || pMap->GetDataSize(pLayer->m_Data) / int(sizeof(CQuad)) < pLayer->m_NumQuads)
			return Self.Values({});

		// 与原版图层使用同一帧的包络时钟，不自行累加时间，也不向脚本借出地图指针。
		const auto &Evaluator = Game.m_MapLayersBackground.EnvEvaluator();
		auto *pGraphics = Game.Graphics();
		const auto &Camera = Game.m_Camera;
		const int Parallax = std::clamp(std::max(pGroup->m_ParallaxX, pGroup->m_ParallaxY), 0, 100);
		const CScreenRect Screen = pGraphics->MapScreenToWorld(Camera.m_Center.x, Camera.m_Center.y, float(pGroup->m_ParallaxX),
			float(pGroup->m_ParallaxY), float(Parallax), float(pGroup->m_OffsetX), float(pGroup->m_OffsetY), pGraphics->ScreenAspect(), Camera.m_Zoom);
		const CScreenRect World = pGraphics->MapScreenToWorld(Camera.m_Center.x, Camera.m_Center.y, 100.f, 100.f, 100.f,
			0.f, 0.f, pGraphics->ScreenAspect(), Camera.m_Zoom);
		const auto Extent = Screen.m_BottomRight - Screen.m_TopLeft;
		if(Extent.x <= 0 || Extent.y <= 0)
			return Self.Values({});
		const vec2 Scale = (World.m_BottomRight - World.m_TopLeft) / Extent;
		const int First = int(p[2].number);
		const int Count = std::min(int(p[3].number), pLayer->m_NumQuads - First);
		size_t N = 0;
		auto &aValues = Self.m_aResult;
		for(int i = 0; i < Count; ++i)
		{
			const auto &Quad = pQuads[First + i];
			ColorRGBA Transform(0.f, 0.f, 0.f, 0.f), Color(1.f, 1.f, 1.f, 1.f);
			if(Quad.m_PosEnv >= 0)
				Evaluator.EnvelopeEval(Quad.m_PosEnvOffset, Quad.m_PosEnv, Transform, 3);
			if(Quad.m_ColorEnv >= 0)
				Evaluator.EnvelopeEval(Quad.m_ColorEnvOffset, Quad.m_ColorEnv, Color, 4);
			const vec2 Center(Quad.m_aPoints[4].x / 1024.f, Quad.m_aPoints[4].y / 1024.f);
			const float Angle = Transform.b * pi / 180.f, C = std::cos(Angle), S = std::sin(Angle);
			for(int V : {0, 1, 3, 2})
			{
				const auto &Point = Quad.m_aPoints[V];
				const vec2 Delta = vec2(Point.x / 1024.f, Point.y / 1024.f) - Center;
				const vec2 Pos = Center + vec2(C * Delta.x - S * Delta.y + Transform.r, C * Delta.y + S * Delta.x + Transform.g);
				const vec2 Mapped = World.m_TopLeft + (Pos - Screen.m_TopLeft) * Scale;
				if(!Fits(Mapped.x) || !Fits(Mapped.y))
					return Self.Values({});
				const auto &Tint = Quad.m_aColors[V];
				const auto Channel = [](float Value) { return std::isfinite(Value) ? uint32_t(std::clamp(Value, 0.f, 255.f) + .5f) : 0u; };
				aValues[N++] = Mapped.x;
				aValues[N++] = Mapped.y;
				aValues[N++] = (Channel(Tint.r * Color.r) << 24) | (Channel(Tint.g * Color.g) << 16) |
					(Channel(Tint.b * Color.b) << 8) | Channel(Tint.a * Color.a);
			}
			aValues[N++] = Quad.m_PosEnv;
			aValues[N++] = Quad.m_ColorEnv;
		}
		return TwNumbers(aValues.data(), N);
	}, this);
	m_Platform.Register("map.quad", "number,number->numbers", "", "Layer ID, quad ID -> five world points, four RGBA colors, four UV pairs, position/color envelope IDs and offsets.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		if(!Self.m_HasMap)
			return Self.Values({});
		auto *pMap = Self.m_Game.Map();
		const auto *pLayer = QuadLayer(pMap, pCall->args[0].number);
		if(!pLayer || !Index(pLayer->m_Data, pMap->NumData()) || !Index(pCall->args[1].number, pLayer->m_NumQuads))
			return Self.Values({});
		const auto *pQuads = static_cast<const CQuad *>(pMap->GetDataSwapped(pLayer->m_Data));
		if(!pQuads || pMap->GetDataSize(pLayer->m_Data) / int(sizeof(CQuad)) < pLayer->m_NumQuads)
			return Self.Values({});
		const auto &Quad = pQuads[static_cast<int>(pCall->args[1].number)];
		size_t Count = 0;
		auto &aValues = Self.m_aResult;
		for(const auto &Point : Quad.m_aPoints)
		{
			aValues[Count++] = Point.x / 1024.;
			aValues[Count++] = Point.y / 1024.;
		}
		for(const auto &Color : Quad.m_aColors)
		{
			aValues[Count++] = Color.r;
			aValues[Count++] = Color.g;
			aValues[Count++] = Color.b;
			aValues[Count++] = Color.a;
		}
		for(const auto &UV : Quad.m_aTexcoords)
		{
			aValues[Count++] = UV.x / 1024.;
			aValues[Count++] = UV.y / 1024.;
		}
		aValues[Count++] = Quad.m_PosEnv;
		aValues[Count++] = Quad.m_PosEnvOffset;
		aValues[Count++] = Quad.m_ColorEnv;
		aValues[Count++] = Quad.m_ColorEnvOffset;
		return TwNumbers(aValues.data(), Count);
	}, this);
}
}
