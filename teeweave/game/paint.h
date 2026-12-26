#ifndef TEEWEAVE_GAME_PAINT_H
#define TEEWEAVE_GAME_PAINT_H

#include <base/color.h>
#include <base/vmath.h>
#include <engine/graphics.h>

#include <unordered_map>
#include <vector>

class CAnimState;
class CTeeRenderInfo;
class CImageInfo;
struct CDataSprite;

namespace tw
{
// 纹理编号可能复用。原贴图卸载时立即释放对应的轮廓，脚本不持有句柄。
class COutlineMasks
{
	struct SMask
	{
		size_t m_Width;
		size_t m_Height;
		std::vector<unsigned char> m_vAlpha;
	};
	struct STexture
	{
		IGraphics::CTextureHandle m_Texture;
		bool m_Used = false;
	};
	std::unordered_map<int, SMask> m_Masks;
	std::unordered_map<int, STexture> m_Textures;

public:
	using THandle = IGraphics::CTextureHandle;
	void Capture(IGraphics *pGraphics, THandle Key, const CImageInfo &Image, const CDataSprite &Sprite);
	THandle Use(IGraphics *pGraphics, THandle Key);
	void Forget(IGraphics *pGraphics, THandle Key);
	void Reclaim(IGraphics *pGraphics, bool All = false);
};


struct SGradient
{
	ColorRGBA m_From{};
	ColorRGBA m_To{};
	float m_Angle = 0.f;
	void SetCorners(IGraphics *pGraphics, float Alpha) const;
};

struct SPaint
{
	SGradient m_Body{};
	SGradient m_Edge{};
	IGraphics::CTextureHandle m_BodyMask;
	IGraphics::CTextureHandle m_FeetMask;
	float m_Width = 0.f;
	float m_Eyes = 1.f;
	bool m_Colored = false;
	bool m_FlipBody = false;

	bool Active() const { return m_Colored || m_FlipBody || m_Width > 0.f || m_Eyes != 1.f; }
	void Contour(IGraphics *pGraphics, const CAnimState *pAnim, const CTeeRenderInfo *pInfo, vec2 Direction, vec2 Position, float BodySize, float Alpha) const;
	void Body(IGraphics *pGraphics, vec2 Position, float Size, float Angle, float Alpha) const;
};
}

#endif
