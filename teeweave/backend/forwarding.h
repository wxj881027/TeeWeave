#ifndef TEEWEAVE_BACKEND_FORWARDING_H
#define TEEWEAVE_BACKEND_FORWARDING_H

#include <engine/client/graphics_threaded.h>

namespace tw
{
// 仅用于同一构建的原生扩展。借用已有后端，只重写需要拦截的调用。
class CForwardingBackend : public IGraphicsBackend
{
protected:
	IGraphicsBackend &m_Backend;

public:
	explicit CForwardingBackend(IGraphicsBackend &Backend) : m_Backend(Backend) {}
	int Init(const char *pName, int *pScreen, int *pWidth, int *pHeight, int *pRefreshRate, int *pFsaaSamples, int Flags, int *pDesktopWidth, int *pDesktopHeight, int *pCurrentWidth, int *pCurrentHeight, class IStorage *pStorage) override
	{
		return m_Backend.Init(pName, pScreen, pWidth, pHeight, pRefreshRate, pFsaaSamples, Flags, pDesktopWidth, pDesktopHeight, pCurrentWidth, pCurrentHeight, pStorage);
	}
	int Shutdown() override { return m_Backend.Shutdown(); }
	uint64_t TextureMemoryUsage() const override { return m_Backend.TextureMemoryUsage(); }
	uint64_t BufferMemoryUsage() const override { return m_Backend.BufferMemoryUsage(); }
	uint64_t StreamedMemoryUsage() const override { return m_Backend.StreamedMemoryUsage(); }
	uint64_t StagingMemoryUsage() const override { return m_Backend.StagingMemoryUsage(); }
	const TTwGraphicsGpuList &GetGpus() const override { return m_Backend.GetGpus(); }
	void GetVideoModes(CVideoMode *pModes, int MaxModes, int *pNumModes, float HiDPIScale, int MaxWindowWidth, int MaxWindowHeight, int Screen) override
	{
		m_Backend.GetVideoModes(pModes, MaxModes, pNumModes, HiDPIScale, MaxWindowWidth, MaxWindowHeight, Screen);
	}
	void GetCurrentVideoMode(CVideoMode &CurMode, float HiDPIScale, int MaxWindowWidth, int MaxWindowHeight, int Screen) override
	{
		m_Backend.GetCurrentVideoMode(CurMode, HiDPIScale, MaxWindowWidth, MaxWindowHeight, Screen);
	}
	int GetNumScreens() const override { return m_Backend.GetNumScreens(); }
	const char *GetScreenName(int Screen) const override { return m_Backend.GetScreenName(Screen); }
	void Minimize() override { m_Backend.Minimize(); }
	void SetWindowParams(int FullscreenMode, bool IsBorderless) override { m_Backend.SetWindowParams(FullscreenMode, IsBorderless); }
	bool SetWindowScreen(int Index, bool MoveToCenter, ivec2 *pDesktopSize) override
	{
		return m_Backend.SetWindowScreen(Index, MoveToCenter, pDesktopSize);
	}
	bool UpdateDisplayMode(int Index, ivec2 *pDesktopSize) override { return m_Backend.UpdateDisplayMode(Index, pDesktopSize); }
	int GetWindowScreen() override { return m_Backend.GetWindowScreen(); }
	int WindowActive() override { return m_Backend.WindowActive(); }
	int WindowOpen() override { return m_Backend.WindowOpen(); }
	void SetWindowGrab(bool Grab) override { m_Backend.SetWindowGrab(Grab); }
	bool ResizeWindow(int w, int h, int RefreshRate) override { return m_Backend.ResizeWindow(w, h, RefreshRate); }
	void GetViewportSize(int &w, int &h) override { m_Backend.GetViewportSize(w, h); }
	void GetDisplayCutoutInsets(int &Left, int &Right) override { m_Backend.GetDisplayCutoutInsets(Left, Right); }
	void NotifyWindow() override { m_Backend.NotifyWindow(); }
	bool IsScreenKeyboardShown() override { return m_Backend.IsScreenKeyboardShown(); }
	void WindowDestroyNtf(uint32_t WindowId) override { m_Backend.WindowDestroyNtf(WindowId); }
	void WindowCreateNtf(uint32_t WindowId) override { m_Backend.WindowCreateNtf(WindowId); }
	void RunBuffer(CCommandBuffer *pBuffer) override { m_Backend.RunBuffer(pBuffer); }
	void RunBufferSingleThreadedUnsafe(CCommandBuffer *pBuffer) override { m_Backend.RunBufferSingleThreadedUnsafe(pBuffer); }
	bool IsIdle() const override { return m_Backend.IsIdle(); }
	void WaitForIdle() override { m_Backend.WaitForIdle(); }
	bool GetDriverVersion(EGraphicsDriverAgeType DriverAgeType, int &Major, int &Minor, int &Patch, const char *&pName, EBackendType BackendType) override
	{
		return m_Backend.GetDriverVersion(DriverAgeType, Major, Minor, Patch, pName, BackendType);
	}
	bool IsConfigModernAPI() override { return m_Backend.IsConfigModernAPI(); }
	bool UseTrianglesAsQuad() override { return m_Backend.UseTrianglesAsQuad(); }
	bool HasTileBuffering() override { return m_Backend.HasTileBuffering(); }
	bool HasQuadBuffering() override { return m_Backend.HasQuadBuffering(); }
	bool HasTextBuffering() override { return m_Backend.HasTextBuffering(); }
	bool HasQuadContainerBuffering() override { return m_Backend.HasQuadContainerBuffering(); }
	bool Uses2DTextureArrays() override { return m_Backend.Uses2DTextureArrays(); }
	bool HasTextureArraysSupport() override { return m_Backend.HasTextureArraysSupport(); }
	const char *GetErrorString() override { return m_Backend.GetErrorString(); }
	const char *GetVendorString() override { return m_Backend.GetVendorString(); }
	const char *GetVersionString() override { return m_Backend.GetVersionString(); }
	const char *GetRendererString() override { return m_Backend.GetRendererString(); }
	TGLBackendReadPresentedImageData &GetReadPresentedImageDataFuncUnsafe() override
	{
		return m_Backend.GetReadPresentedImageDataFuncUnsafe();
	}
	const char *GetFatalError() const override { return m_Backend.GetFatalError(); }
	bool GetWarning(std::vector<std::string> &WarningStrings) override { return m_Backend.GetWarning(WarningStrings); }
	std::optional<int> ShowMessageBox(const IGraphics::CMessageBox &MessageBox) override { return m_Backend.ShowMessageBox(MessageBox); }
};
}
#endif
