#include <teeweave/sdk.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <new>
#include <vector>

namespace
{
constexpr int TILE_SIZE = 32;
// 每格最多两个四边形，每块不超过 1024 项。环形表限定常驻资源。
constexpr int CHUNK = 22;
constexpr int CAPACITY = 64;
#ifdef TW_TILES_IMMEDIATE
constexpr bool USE_CACHE = false;
#else
constexpr bool USE_CACHE = true;
#endif
constexpr int GAME = 1, FRONT = 8;
constexpr int MAX_CELLS = 16 * 1024 * 1024;

uint32_t Color(uint8_t Index)
{
	switch(Index)
	{
	case 1: return 0x466F85FF; // 实心
	case 2: return 0xEC506FFF; // 死亡
	case 3: return 0x9167CAFF; // 禁钩
	case 9:
	case 12: return 0x5DCBF4C0; // 冻结
	case 11:
	case 13: return 0x50E5A9AD; // 解冻
	case 33: return 0x47DD86B0; // 起点
	case 34: return 0xFFC660D0; // 终点
	default: return 0x748A9DA0;
	}
}

class CTiles
{
	const TwApi &m_Api;
	int m_Width = 0, m_Height = 0;
	std::vector<uint8_t> m_vGame, m_vFront;
	std::array<double, 6 * 1024> m_aBatch;
	size_t m_Used = 0;
	bool m_FirstBackground = true, m_FirstForeground = true;
	enum class EChunk : uint8_t
	{
		NEW,
		EMPTY,
		CACHED,
	};
	std::vector<EChunk> m_vChunks;
	int m_ChunksX = 0;
	std::array<int, CAPACITY> m_aResident;
	int m_Next = 0;
	bool m_ReportedCache = false;

	TwValue Call(const char *pName, std::initializer_list<TwValue> Args = {}) const
	{
		return m_Api.call(m_Api.ctx, pName, Args.begin(), Args.size());
	}

	bool ReadLayer(int Index, std::vector<uint8_t> &vCells)
	{
		const int Total = m_Width * m_Height;
		vCells.resize(Total);
		for(int Offset = 0; Offset < Total; Offset += 4096)
		{
			const int Count = std::min(Total - Offset, 4096);
			const auto Batch = Call("map.tiles", {TwNumber(Index), TwNumber(Offset), TwNumber(Count)});
			if(Batch.type != TW_NUMBERS || Batch.size != size_t(2 * Count))
				return false;
			// 服务返回的指针只借用至下一次调用。这里只缓存自定义配色所需的索引。
			const auto *p = static_cast<const double *>(Batch.data);
			for(int i = 0; i < Count; ++i)
				vCells[Offset + i] = uint8_t(p[i * 2]);
		}
		return true;
	}

	bool Flush()
	{
		const size_t Count = m_Used;
		m_Used = 0;
		return Count == 0 || Call("draw.sprites", {TwNumbers(m_aBatch.data(), Count)}).type == TW_NIL;
	}

	bool Sprite(double X, double Y, double Width, double Height, uint32_t Rgba)
	{
		if(m_Used == m_aBatch.size() && !Flush())
			return false;
		m_aBatch[m_Used++] = X;
		m_aBatch[m_Used++] = Y;
		m_aBatch[m_Used++] = Width;
		m_aBatch[m_Used++] = Height;
		m_aBatch[m_Used++] = 0;
		m_aBatch[m_Used++] = Rgba;
		return true;
	}

	bool Append(int Left, int Top, int Right, int Bottom, bool Foreground)
	{
		for(int Row = Top; Row < Bottom; ++Row)
		{
			for(int Col = Left; Col < Right; ++Col)
			{
				const int Cell = Row * m_Width + Col;
				const uint8_t Index = m_vGame[Cell];
				const double CX = Col * TILE_SIZE + 16., CY = Row * TILE_SIZE + 16.;
				if(!Foreground)
				{
					if(Index && !Sprite(CX, CY, 31, 31, Color(Index)))
						return false;
					continue;
				}
				// 角色上方绘制裸露的地面边缘，前景格用半透明小方块标记。
				if((Index == 1 || Index == 3) && (Row == 0 || !m_vGame[Cell - m_Width]))
					if(!Sprite(CX, CY - 15, 31, 2, 0xBCE7F6FF))
						return false;
				if(!m_vFront.empty() && m_vFront[Cell])
					if(!Sprite(CX, CY, 20, 20, (Color(m_vFront[Cell]) & 0xffffff00u) | 0x88))
						return false;
			}
		}
		return true;
	}

	bool Chunk(int X, int Y, bool Foreground)
	{
		const int Id = 2 * (Y * m_ChunksX + X) + int(Foreground);
		auto &State = m_vChunks[Id];
		if(State == EChunk::EMPTY)
			return true;
		const auto Key = TwNumber(Id);
		if(State == EChunk::CACHED)
		{
			const auto Drawn = Call("draw.cached", {Key});
			if(Drawn.type == TW_BOOL && Drawn.number)
			{
				if(!m_ReportedCache)
				{
					m_ReportedCache = true;
					m_Api.log(m_Api.ctx, "TW_TILES_CACHE_HIT");
				}
				return true;
			}
			State = EChunk::NEW;
			for(int &Resident : m_aResident)
				if(Resident == Id)
					Resident = -1;
		}

		if(!Append(X * CHUNK, Y * CHUNK, std::min(m_Width, (X + 1) * CHUNK), std::min(m_Height, (Y + 1) * CHUNK), Foreground))
			return false;
		if(!m_Used)
		{
			State = EChunk::EMPTY;
			return true;
		}
		auto &Slot = m_aResident[m_Next];
		if(Slot != -1)
		{
			Call("draw.release", {TwNumber(Slot)});
			m_vChunks[Slot] = EChunk::NEW;
			Slot = -1;
		}
		const auto Cached = Call("draw.cache", {Key, TwNumbers(m_aBatch.data(), m_Used)});
		if(Cached.type != TW_BOOL || !Cached.number)
			return Flush();
		State = EChunk::CACHED;
		Slot = Id;
		m_Next = (m_Next + 1) % CAPACITY;
		m_Used = 0;
		const auto Drawn = Call("draw.cached", {Key});
		return Drawn.type == TW_BOOL && Drawn.number != 0;
	}

public:
	explicit CTiles(const TwApi &Api) : m_Api(Api) { m_aResident.fill(-1); }

	bool Load()
	{
		const auto Info = Call("map.info");
		if(Info.type != TW_NUMBERS || Info.size < 4)
			return false;
		const auto *pInfo = static_cast<const double *>(Info.data);
		m_Width = int(pInfo[0]);
		m_Height = int(pInfo[1]);
		const int Layers = int(pInfo[3]);
		if(m_Width <= 0 || m_Height <= 0 || m_Width > MAX_CELLS / m_Height)
			return false;

		int Game = -1, Front = -1;
		for(int i = 0; i < Layers; ++i)
		{
			const auto Layer = Call("map.layer", {TwNumber(i)});
			if(Layer.type != TW_NUMBERS || Layer.size < 5)
				continue;
			const auto *p = static_cast<const double *>(Layer.data);
			if(p[0] != 2 || p[2] != m_Width || p[3] != m_Height)
				continue;
			if(p[4] == GAME)
				Game = i;
			else if(p[4] == FRONT)
				Front = i;
		}
		if(Game < 0 || !ReadLayer(Game, m_vGame) || (Front >= 0 && !ReadLayer(Front, m_vFront)))
			return false;
		m_ChunksX = (m_Width + CHUNK - 1) / CHUNK;
		m_vChunks.assign(2 * m_ChunksX * ((m_Height + CHUNK - 1) / CHUNK), EChunk::NEW);
		m_aResident.fill(-1);
		m_Next = 0;
		m_FirstBackground = m_FirstForeground = true;
		m_Api.log(m_Api.ctx, "TW_TILES_LOAD");
		return true;
	}

	bool Draw(bool Foreground)
	{
		const auto View = Call("draw.view");
		if(View.type != TW_NUMBERS || View.size < 4 || m_vGame.empty())
			return false;
		const auto *p = static_cast<const double *>(View.data);
		const double X = p[0], Y = p[1], W = p[2], H = p[3];
		if(!std::isfinite(X + Y + W + H) || W <= 0 || H <= 0)
			return false;
		const int Left = int(std::clamp(std::floor(X / TILE_SIZE), 0., double(m_Width)));
		const int Top = int(std::clamp(std::floor(Y / TILE_SIZE), 0., double(m_Height)));
		const int Right = int(std::clamp(std::ceil((X + W) / TILE_SIZE), 0., double(m_Width)));
		const int Bottom = int(std::clamp(std::ceil((Y + H) / TILE_SIZE), 0., double(m_Height)));
		// 缩放到地图全览时避免为大量不可辨认的小格子提交绘制，交回原版。
		if((Right - Left) * (Bottom - Top) > 65536)
			return false;
		if(!Foreground && !Sprite(X + W / 2, Y + H / 2, W, H, 0x101C2AFF))
			return false;

		const int FirstX = Left / CHUNK, FirstY = Top / CHUNK;
		const int LastX = (Right + CHUNK - 1) / CHUNK, LastY = (Bottom + CHUNK - 1) / CHUNK;
		constexpr int MaxVisible = USE_CACHE ? CAPACITY / 2 : 0;
		if((LastX - FirstX) * (LastY - FirstY) > MaxVisible)
		{
			// 全景下直接提交视区，避免同一帧反复淘汰并重建图形容器。
			if(!Append(Left, Top, Right, Bottom, Foreground))
				return false;
		}
		else
		{
			if(!Flush())
				return false;
			for(int YBlock = FirstY; YBlock < LastY; ++YBlock)
				for(int XBlock = FirstX; XBlock < LastX; ++XBlock)
					if(!Chunk(XBlock, YBlock, Foreground))
						return false;
		}
		if(!Flush())
			return false;
		bool &First = Foreground ? m_FirstForeground : m_FirstBackground;
		if(First)
		{
			First = false;
			m_Api.log(m_Api.ctx, Foreground ? "TW_TILES_FOREGROUND" : "TW_TILES_BACKGROUND");
		}
		return true;
	}

	void Unload()
	{
		for(int Id : m_aResident)
			if(Id != -1)
				Call("draw.release", {TwNumber(Id)});
		m_aResident.fill(-1);
		std::vector<EChunk>().swap(m_vChunks);
		std::vector<uint8_t>().swap(m_vGame);
		std::vector<uint8_t>().swap(m_vFront);
		m_Used = 0;
		m_Api.log(m_Api.ctx, "TW_TILES_UNLOAD");
	}
};

int Init(const TwApi *pApi, void **ppState)
{
	auto *pTiles = new(std::nothrow) CTiles(*pApi);
	*ppState = pTiles;
	if(!pTiles)
		return 1;
	return pApi->on(pApi->ctx, "map.load", [](void *p, const TwCall *) {
		try { return TwBool(static_cast<CTiles *>(p)->Load()); }
		catch(...) { return TwBool(false); }
	}, pTiles) ||
		pApi->on(pApi->ctx, "map.background", [](void *p, const TwCall *) {
			return TwBool(static_cast<CTiles *>(p)->Draw(false));
		}, pTiles) ||
		pApi->on(pApi->ctx, "map.foreground", [](void *p, const TwCall *) {
			return TwBool(static_cast<CTiles *>(p)->Draw(true));
		}, pTiles) ||
		pApi->on(pApi->ctx, "map.unload", [](void *p, const TwCall *) {
			static_cast<CTiles *>(p)->Unload();
			return TwNil();
		}, pTiles);
}

void Shutdown(void *pState)
{
	delete static_cast<CTiles *>(pState);
}
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
	static const TwPlugin s_Plugin = {sizeof(TwPlugin), TW_ABI_MAJOR, 0, "tw.tiles", Init, Shutdown};
	return Major == TW_ABI_MAJOR ? &s_Plugin : nullptr;
}
