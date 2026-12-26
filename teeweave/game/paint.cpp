#include "paint.h"

#include <engine/graphics.h>
#include <engine/image.h>
#include <engine/shared/config.h>
#include <generated/protocol7.h>
#include <generated/client_data.h>
#include <game/client/animstate.h>
#include <game/client/render.h>

#include <algorithm>
#include <cmath>

namespace tw
{
void COutlineMasks::Capture(IGraphics *pGraphics, THandle Key, const CImageInfo &Image, const CDataSprite &Sprite)
{
	if(!Key.IsValid())
		return;
	Forget(pGraphics, Key);
	if(Image.m_Format != CImageInfo::FORMAT_RGBA || !Image.m_pData)
		return;
	const size_t UnitX = Image.m_Width / Sprite.m_pSet->m_Gridx;
	const size_t UnitY = Image.m_Height / Sprite.m_pSet->m_Gridy;
	const size_t X = Sprite.m_X * UnitX, Y = Sprite.m_Y * UnitY;
	const size_t Width = Sprite.m_W * UnitX, Height = Sprite.m_H * UnitY;
	if(!Width || !Height || X + Width > Image.m_Width || Y + Height > Image.m_Height)
		return;

	// 保留不超过 96×96 的透明度，深色皮肤不影响脚本设置的颜色。
	SMask Mask{std::min<size_t>(Width, 96), std::min<size_t>(Height, 96), {}};
	Mask.m_vAlpha.resize(Mask.m_Width * Mask.m_Height);
	for(size_t Row = 0; Row < Mask.m_Height; ++Row)
	{
		const auto *pLine = Image.m_pData + 4 * ((Y + Row * Height / Mask.m_Height) * Image.m_Width + X);
		for(size_t Col = 0; Col < Mask.m_Width; ++Col)
			Mask.m_vAlpha[Row * Mask.m_Width + Col] = pLine[4 * (Col * Width / Mask.m_Width) + 3];
	}
	m_Masks.emplace(Key.Id(), std::move(Mask));
}

COutlineMasks::THandle COutlineMasks::Use(IGraphics *pGraphics, THandle Key)
{
	const auto It = m_Masks.find(Key.Id());
	if(It == m_Masks.end())
		return {};
	const auto &Source = It->second;
	auto [Texture, New] = m_Textures.try_emplace(Key.Id());
	auto &Slot = Texture->second;
	if(New)
	{
		CImageInfo Image;
		Image.m_Width = Source.m_Width;
		Image.m_Height = Source.m_Height;
		Image.m_Format = CImageInfo::FORMAT_RGBA;
		Image.Allocate();
		for(size_t i = 0; i < Source.m_vAlpha.size(); ++i)
		{
			Image.m_pData[i * 4] = Image.m_pData[i * 4 + 1] = Image.m_pData[i * 4 + 2] = 255;
			Image.m_pData[i * 4 + 3] = Source.m_vAlpha[i];
		}
		Slot.m_Texture = pGraphics->LoadTextureRawMove(Image, 0, "TeeWeave contour");
	}
	Slot.m_Used = true;
	return Slot.m_Texture;
}

void COutlineMasks::Forget(IGraphics *pGraphics, THandle Key)
{
	m_Masks.erase(Key.Id());
	if(auto It = m_Textures.find(Key.Id()); It != m_Textures.end())
	{
		pGraphics->UnloadTexture(&It->second.m_Texture);
		m_Textures.erase(It);
	}
}

void COutlineMasks::Reclaim(IGraphics *pGraphics, bool All)
{
	for(auto It = m_Textures.begin(); It != m_Textures.end();)
	{
		if(All || !It->second.m_Used)
		{
			pGraphics->UnloadTexture(&It->second.m_Texture);
			It = m_Textures.erase(It);
		}
		else
		{
			It->second.m_Used = false;
			++It;
		}
	}
}

void SGradient::SetCorners(IGraphics *pGraphics, float Alpha) const
{
	const float X = std::cos(m_Angle);
	const float Y = std::sin(m_Angle);
	const float Scale = .5f / (std::abs(X) + std::abs(Y));
	const auto Color = [&](float Weight) {
		const float T = std::clamp(.5f + Weight * Scale, 0.f, 1.f);
		return ColorRGBA(mix(m_From.r, m_To.r, T), mix(m_From.g, m_To.g, T), mix(m_From.b, m_To.b, T), mix(m_From.a, m_To.a, T) * Alpha);
	};
	pGraphics->SetColor4(Color(-X - Y), Color(X - Y), Color(-X + Y), Color(X + Y));
}

void SPaint::Body(IGraphics *pGraphics, vec2 Position, float Size, float Angle, float Alpha) const
{
	pGraphics->QuadsBegin();
	pGraphics->QuadsSetRotation(Angle);
	if(m_FlipBody)
		pGraphics->QuadsSetSubset(1, 0, 0, 1);
	m_Body.SetCorners(pGraphics, Alpha);
	IGraphics::CQuadItem Item(Position.x, Position.y, Size, Size);
	pGraphics->QuadsDraw(&Item, 1);
	pGraphics->QuadsEnd();
	pGraphics->QuadsSetRotation(Angle);
}

void SPaint::Contour(IGraphics *pGraphics, const CAnimState *pAnim, const CTeeRenderInfo *pInfo, vec2 Direction, vec2 Position, float BodySize, float Alpha) const
{
	const bool Seven = pInfo->m_aSixup[g_Config.m_ClDummy].PartTexture(protocol7::SKINPART_BODY).IsValid();
	const float Size = pInfo->m_Size;
	// 身体和两只脚分别沿边缘扩张。每个部位一次提交，不复制纹理，也不读回显存。
	const auto Draw = [&](const CAnimKeyframe *pKey, bool Body, float Width, float Height) {
		const auto &Texture = Body ? m_BodyMask : m_FeetMask;
		if(!Texture.IsValid())
			return;
		const vec2 Center = Position + vec2(pKey->m_X, pKey->m_Y) * (Size / 64.f);
		pGraphics->TextureSet(Texture);
		pGraphics->QuadsBegin();
		if(Body ? m_FlipBody : (!Seven && Direction.x < 0.f && pInfo->m_FeetFlipped))
			pGraphics->QuadsSetSubset(1, 0, 0, 1);
		pGraphics->QuadsSetRotation(pKey->m_Angle * pi * 2.f);
		m_Edge.SetCorners(pGraphics, Alpha);
		const int Count = m_Width < 4.f ? 8 : 16;
		IGraphics::CQuadItem aQuads[16];
		for(int i = 0; i < Count; ++i)
		{
			const float Angle = float(i) * 2.f * pi / Count;
			aQuads[i] = IGraphics::CQuadItem(Center.x + m_Width * std::cos(Angle), Center.y + m_Width * std::sin(Angle), Width, Height);
		}
		pGraphics->QuadsDraw(aQuads, Count);
		pGraphics->QuadsEnd();
	};

	Draw(pAnim->GetBody(), true, BodySize, BodySize);
	for(const auto *pKey : {pAnim->GetBackFoot(), pAnim->GetFrontFoot()})
		Draw(pKey, false, Seven ? Size / 2.1f : Size, Seven ? Size / 2.1f : Size * .5f);
	pGraphics->QuadsSetRotation(0);
	pGraphics->SetColor(1.f, 1.f, 1.f, 1.f);
}
}
