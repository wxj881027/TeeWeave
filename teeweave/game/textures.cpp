#include "bridge.h"

#include <game/client/gameclient.h>
#include <game/mapitems.h>

#include <algorithm>

namespace tw
{
namespace
{
void TileUv(IGraphics *pGraphics, bool Array, int Index, int Flags)
{
	// 数组纹理按索引选层。旧后端的二维图集按 16×16 划分，向内收半个纹素。
	const float Inset = 0.5f / 1024.f;
	float Left = Array ? 0.f : (Index % 16) / 16.f + Inset;
	float Right = Array ? 1.f : (Index % 16 + 1) / 16.f - Inset;
	float Top = Array ? 0.f : (Index / 16) / 16.f + Inset;
	float Bottom = Array ? 1.f : (Index / 16 + 1) / 16.f - Inset;
	if(Flags & TILEFLAG_XFLIP)
		std::swap(Left, Right);
	if(Flags & TILEFLAG_YFLIP)
		std::swap(Top, Bottom);
	if(Flags & TILEFLAG_ROTATE)
		pGraphics->QuadsSetSubsetFree(Left, Bottom, Left, Top, Right, Top, Right, Bottom, Array ? Index : -1);
	else
		pGraphics->QuadsSetSubsetFree(Left, Top, Right, Top, Right, Bottom, Left, Bottom, Array ? Index : -1);
}
}

void CBridge::RegisterTextures()
{
	m_Platform.Register("map.image", "number->number", "", "Map image index -> usage flags: 1 tile atlas, 2 quad texture, 3 both, 0 unavailable.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const auto &Images = Self.m_Game.m_MapImages;
		const double Image = pCall->args[0].number;
		return TwNumber(Self.m_HasMap && Index(Image, Images.Num()) ? Images.TextureUsage(int(Image)) : 0);
	}, this);
	m_Platform.Register("draw.tiles", "number,numbers->bool", "", "Map atlas image index (-2 entities, -3 switch), up to 1024 tiles: x, y, w, h, index, flags, RGBA. False if unavailable.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Image = pCall->args[0].number;
		const auto &Batch = pCall->args[1];
		if(!Self.m_Drawing || Batch.size > 7 * 1024 || Batch.size % 7 || (Batch.size && !Batch.data))
			return TwError("invalid draw.tiles batch or outside drawing event");
		if(!Self.m_HasMap)
			return TwBool(false);
		const auto *p = static_cast<const double *>(Batch.data);
		for(size_t i = 0; i < Batch.size; i += 7)
		{
			if(!Fits(p[i]) || !Fits(p[i + 1]) || !Fits(p[i + 2]) || !Fits(p[i + 3]) ||
				!Index(p[i + 4], 256) || !Index(p[i + 5], 256) || !ValidColor(p[i + 6]))
				return TwError("invalid draw.tiles value");
		}
		auto &Images = Self.m_Game.m_MapImages;
		IGraphics::CTextureHandle Texture;
		if(Image == -2 || Image == -3)
			Texture = Images.GetEntities(Image == -2 ? MAP_IMAGE_ENTITY_LAYER_TYPE_ALL_EXCEPT_SWITCH : MAP_IMAGE_ENTITY_LAYER_TYPE_SWITCH);
		else if(Index(Image, Images.Num()) && (Images.TextureUsage(int(Image)) & 1))
			Texture = Images.Get(int(Image));
		if(!Texture.IsValid() || Texture.IsNullTexture())
			return TwBool(false);
		if(!Batch.size)
			return TwBool(true);
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		const bool Array = pGraphics->HasTextureArraysSupport();
		pGraphics->TextureSet(Texture);
		if(Array)
			pGraphics->QuadsTex3DBegin();
		else
			pGraphics->QuadsBegin();
		for(size_t i = 0; i < Batch.size; i += 7)
		{
			TileUv(pGraphics, Array, int(p[i + 4]), int(p[i + 5]));
			pGraphics->SetColor(Color(p[i + 6]));
			const IGraphics::CQuadItem Quad{float(p[i]), float(p[i + 1]), float(p[i + 2]), float(p[i + 3])};
			if(Array)
				pGraphics->QuadsTex3DDrawTL(&Quad, 1);
			else
				pGraphics->QuadsDrawTL(&Quad, 1);
		}
		if(Array)
			pGraphics->QuadsTex3DEnd();
		else
			pGraphics->QuadsEnd();
		pGraphics->TextureClear();
		return TwBool(true);
	}, this);
	m_Platform.Register("draw.quads", "number,numbers->bool", "", "Map image index (-1 untextured), up to 1024 quads: four vertices in TL, TR, BL, BR order with x,y,u,v,RGBA each. False if unavailable.", [](void *pUser, const TwCall *pCall) {
		auto &Self = *static_cast<CBridge *>(pUser);
		const double Image = pCall->args[0].number;
		const auto &Batch = pCall->args[1];
		if(!Self.m_Drawing || Batch.size > 20 * 1024 || Batch.size % 20 || (Batch.size && !Batch.data))
			return TwError("invalid draw.quads batch or outside drawing event");
		const auto &Images = Self.m_Game.m_MapImages;
		if(Image != -1 && (!Self.m_HasMap || !Index(Image, Images.Num()) || !(Images.TextureUsage(int(Image)) & 2)))
			return TwBool(false);
		if(!Batch.size)
			return TwBool(true);
		const auto *p = static_cast<const double *>(Batch.data);
		for(size_t i = 0; i < Batch.size; i += 5)
			if(!Fits(p[i]) || !Fits(p[i + 1]) || !Fits(p[i + 2]) || !Fits(p[i + 3]) || !ValidColor(p[i + 4]))
				return TwError("invalid draw.quads vertex");
		CCanvas Canvas(Self, pCall->caller);
		auto *pGraphics = Self.m_Game.Graphics();
		pGraphics->TextureSet(Image == -1 ? IGraphics::CTextureHandle() : Images.Get(int(Image)));
		pGraphics->TrianglesBegin();
		for(size_t i = 0; i < Batch.size; i += 20)
		{
			const auto *v = p + i;
			pGraphics->QuadsSetSubsetFree(float(v[2]), float(v[3]), float(v[7]), float(v[8]),
				float(v[12]), float(v[13]), float(v[17]), float(v[18]));
			pGraphics->SetColor4(Color(v[4]), Color(v[9]), Color(v[19]), Color(v[14]));
			const IGraphics::CFreeformItem Quad{float(v[0]), float(v[1]), float(v[5]), float(v[6]),
				float(v[10]), float(v[11]), float(v[15]), float(v[16])};
			pGraphics->QuadsDrawFreeform(&Quad, 1);
		}
		pGraphics->TrianglesEnd();
		pGraphics->TextureClear();
		return TwBool(true);
	}, this);
}
}
