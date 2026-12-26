"""在独立的 Windows 桌面验证工作区客户端。用法见 --help，日志保留在 tmp/。"""

import argparse
import ctypes
import hashlib
import os
import re
import shutil
import socket
import subprocess
import tempfile
import uuid
from ctypes import wintypes as win
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DRIVERS = ("OpenGL", "Vulkan")
CASES = ("empty", "overlay", "backend", "audio")
FALLBACKS = ("mismatch", "untrusted", "factory")
FIXTURE = "TwBackendFixture.dll"


class StartupInfo(ctypes.Structure):
    _fields_ = [
        ("cb", win.DWORD),
        ("lpReserved", win.LPWSTR),
        ("lpDesktop", win.LPWSTR),
        ("lpTitle", win.LPWSTR),
        ("position_size_and_fill", win.DWORD * 7),
        ("dwFlags", win.DWORD),
        ("wShowWindow", win.WORD),
        ("cbReserved2", win.WORD),
        ("lpReserved2", win.LPVOID),
        ("std_handles", win.HANDLE * 3),
    ]


class ProcessInfo(ctypes.Structure):
    _fields_ = [
        ("process", win.HANDLE),
        ("thread", win.HANDLE),
        ("pid", win.DWORD),
        ("tid", win.DWORD),
    ]


def run_client(work, commands, env, *, cwd=None, timeout=30):
    # SDL 会主动显示窗口。把窗口建在未切换到前台的桌面，避免抢走玩家焦点。
    user = ctypes.WinDLL("user32", use_last_error=True)
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    user.CreateDesktopW.argtypes = (win.LPCWSTR, win.LPWSTR, win.LPVOID, win.DWORD, win.DWORD, win.LPVOID)
    user.CreateDesktopW.restype = win.HANDLE
    user.CloseDesktop.argtypes = (win.HANDLE,)
    kernel.CreateProcessW.argtypes = (
        win.LPCWSTR, win.LPWSTR, win.LPVOID, win.LPVOID, win.BOOL, win.DWORD,
        win.LPVOID, win.LPCWSTR, ctypes.POINTER(StartupInfo), ctypes.POINTER(ProcessInfo),
    )
    kernel.CloseHandle.argtypes = (win.HANDLE,)
    kernel.WaitForSingleObject.argtypes = (win.HANDLE, win.DWORD)
    kernel.WaitForSingleObject.restype = win.DWORD
    kernel.TerminateProcess.argtypes = (win.HANDLE, win.UINT)
    kernel.GetExitCodeProcess.argtypes = (win.HANDLE, ctypes.POINTER(win.DWORD))

    exe = str(work / "TeeWeave.exe")
    command = ctypes.create_unicode_buffer(subprocess.list2cmdline([exe, "-s", *commands]))
    block = ctypes.create_unicode_buffer("".join(f"{key}={env[key]}\0" for key in sorted(env, key=str.upper)))
    startup = StartupInfo()
    startup.cb = ctypes.sizeof(startup)
    startup.lpDesktop = "TeeWeaveSmoke" + uuid.uuid4().hex
    startup.dwFlags = 1  # STARTF_USESHOWWINDOW，默认 SW_HIDE。
    info = ProcessInfo()
    desktop = user.CreateDesktopW(startup.lpDesktop, None, None, 0, 0x00C7, None)
    if not desktop:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        flags = subprocess.CREATE_NO_WINDOW | 0x400  # CREATE_UNICODE_ENVIRONMENT
        if not kernel.CreateProcessW(exe, command, None, None, False, flags, block, str(cwd or work),
                                     ctypes.byref(startup), ctypes.byref(info)):
            raise ctypes.WinError(ctypes.get_last_error())
        kernel.CloseHandle(info.thread)
        try:
            if kernel.WaitForSingleObject(info.process, int(timeout * 1000)) != 0:
                raise TimeoutError(f"客户端未在 {timeout} 秒内正常退出")
        except BaseException:
            # 只结束本次创建的子进程，不按可执行文件名或 PID 查找其他实例。
            kernel.TerminateProcess(info.process, 1)
            kernel.WaitForSingleObject(info.process, 3000)
            raise
        exit_code = win.DWORD()
        if not kernel.GetExitCodeProcess(info.process, ctypes.byref(exit_code)):
            raise ctypes.WinError(ctypes.get_last_error())
        if exit_code.value:
            raise RuntimeError(f"客户端退出码 0x{exit_code.value:08x}")
    finally:
        if info.process:
            kernel.CloseHandle(info.process)
        user.CloseDesktop(desktop)


def prepare(build, work, driver, proxy, *, reference=False):
    # 不从构建目录带入设置、玩家安装的 Mod 或信任记录。
    if ROOT not in build.resolve().parents or (ROOT / "tmp") not in work.resolve().parents:
        raise ValueError("仅允许从工作区构建目录复制到 tmp/ 下的独立目录")
    work.mkdir()
    if reference:
        client = ROOT / "tmp/ref-build/DDNetReference.exe"
        if client.resolve().parent != (ROOT / "tmp/ref-build"):
            raise ValueError("对照客户端必须位于工作区的 tmp/ref-build")
    else:
        client = build / "TeeWeave.exe"
    for src in [client, build / "twctl.exe", *build.glob("*.dll")]:
        if ROOT not in src.resolve().parents:
            raise ValueError(f"不能从工作区外复制 {src.name}")
        if src.name.lower() != FIXTURE.lower():
            shutil.copy2(src, work / "TeeWeave.exe" if src == client else work)
    shutil.copytree(build / "data", work / "data")
    (work / "save").mkdir()
    (work / "storage.cfg").write_text("add_path save\nadd_path $DATADIR\n", encoding="ascii")
    env = {key: value for key, value in os.environ.items() if not key.upper().startswith("STEAM")}
    profile = work / "Profile"
    roaming, local = profile / "AppData/Roaming", profile / "AppData/Local"
    temp = local / "Temp"
    roaming.mkdir(parents=True)
    temp.mkdir(parents=True)
    env.update(USERPROFILE=str(profile), HOME=str(profile), APPDATA=str(roaming),
               LOCALAPPDATA=str(local), TEMP=str(temp), TMP=str(temp))
    env.pop("TW_TEST_WINDOW_FOCUSED", None)
    env.pop("TW_TEST_BACKEND_FAIL", None)
    env.update(DDNET_DRIVER=driver, HTTP_PROXY=proxy, HTTPS_PROXY=proxy, ALL_PROXY=proxy, NO_PROXY="")
    return env


def install_backend(build, work, env, build_id, case):
    folder = work / "TeeWeave/mods/test.backend"
    folder.mkdir(parents=True)
    fixture = build / "teeweave" / FIXTURE
    if not fixture.exists():
        fixture = build / FIXTURE
    if build not in fixture.resolve().parents:
        raise ValueError("测试后端必须来自同一个工作区构建目录")
    dll = shutil.copy2(fixture, folder)
    if case == "mismatch":
        build_id += "-mismatch"
    (folder / "manifest.ini").write_text(
        f"[mod]\nid=test.backend\nlibrary={FIXTURE}\nbuild={build_id}\nreplaces=backend\n",
        encoding="ascii",
    )
    commands = [["select", "backend", "test.backend"]]
    if case == "factory":
        env["TW_TEST_BACKEND_FAIL"] = "1"
    if case != "untrusted":
        digest = hashlib.sha256(Path(dll).read_bytes()).hexdigest()
        commands.insert(0, ["trust", "test.backend", digest])
    with (work / "twctl.log").open("wb") as log:
        for command in commands:
            subprocess.run([work / "twctl.exe", *command], cwd=work, env=env, check=True, timeout=10,
                           stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                           creationflags=subprocess.CREATE_NO_WINDOW)


def smoke(build, work, driver, case, build_id):
    # 仅占用一个不监听的临时回环端口，让 HTTP 请求在本地失败。
    with socket.socket() as guard:
        guard.bind(("127.0.0.1", 0))
        env = prepare(build, work, driver, f"http://127.0.0.1:{guard.getsockname()[1]}")
        if case == "overlay":
            mods = work / "TeeWeave/mods"
            mods.mkdir(parents=True)
            shutil.copy2(Path(__file__).with_name("tw_smoke.luau"), mods)
        elif case == "audio":
            env["SDL_AUDIODRIVER"] = "dummy"
            mods = work / "TeeWeave/mods"
            mods.mkdir(parents=True)
            shutil.copy2(Path(__file__).with_name("tw_audio.luau"), mods)
            subprocess.run([work / "twctl.exe", "grant", "tw.audio", "audio.samples"], cwd=work, env=env,
                           check=True, timeout=10, creationflags=subprocess.CREATE_NO_WINDOW)
        elif case == "backend" or case in FALLBACKS:
            install_backend(build, work, env, build_id, case)
        version = 3 if driver == "OpenGL" else 1
        run_client(work, [
            "logfile client.log", "loglevel 2", "gfx_fullscreen 0",
            *(["snd_enable 1", "snd_enable_music 1", "snd_rate 48000"] if case == "audio" else ["snd_enable 0"]),
            "gfx_screen_width 800", "gfx_screen_height 600", "gfx_backgroundrender 1",
            "gfx_vsync 0", "cl_refresh_rate 60", "cl_refresh_rate_inactive 60", "gfx_refresh_rate 60",
            "cl_show_welcome 0", "cl_download_skins 0", "cl_show_start_menu_images 0",
            "player_name TeeWeaveSmoke", "br_indicate_finished 0", f"gfx_backend {driver}",
            f"gfx_gl_major {version}", f"gfx_gl_minor {version}", "benchmark_quit 2 frames.log",
        ], env)

    log = (work / "save/client.log").read_text(encoding="utf-8", errors="replace")
    context = re.search(rf"Created {driver} \d+\.\d+ context", log)
    if not context:
        raise RuntimeError(f"没有创建指定的 {driver} 上下文")
    count = int(case in ("overlay", "audio"))
    expected = [f"TeeWeave {build_id} | {count} mods active."]
    if case == "overlay":
        expected.extend(["TW_SMOKE_INIT", "TW_SMOKE_OVERLAY"])
    if case == "audio":
        expected.extend(["audio driver 'dummy'", "TW_AUDIO_WINDOW_OK"])
    if case == "backend":
        expected.extend(["Using external backend test.backend", "Released external backend test.backend"])
        if not re.search(r"TW_BACKEND_PROBE [1-9]\d* submits [1-9]\d* commands", log):
            raise RuntimeError("外部后端没有记录到命令提交")
    elif "Using external backend" in log or "Released external backend" in log:
        raise RuntimeError("客户端应保持使用原版后端")
    if case == "mismatch":
        expected.append(f"Backend test.backend requires an independent trusted library for build {build_id}")
    if case == "factory":
        expected.append("Backend test.backend failed to create, using default backend")
    if case == "untrusted":
        expected.append("test.backend: native library requires explicit trust")
    for marker in expected:
        if log.count(marker) != 1:
            raise RuntimeError(f"应恰好记录一次 {marker}，实际 {log.count(marker)} 次")
    frames = len(re.findall(rb"Frametime \d+ us", (work / "frames.log").read_bytes()))
    if frames < 2:
        raise RuntimeError("未记录连续帧")
    print(f"PASS {work.name}  {context.group()}  {frames} frames", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=Path("build"))
    parser.add_argument("--driver", choices=DRIVERS)
    parser.add_argument("--case", choices=CASES + FALLBACKS,
                        help="默认测试空载、叠加绘制、原生后端和游戏混音采样。可另选构建不符、未授权或创建失败回退。")
    args = parser.parse_args()
    build = (ROOT / args.build).resolve()
    tmp = ROOT / "tmp"
    if os.name != "nt" or ROOT not in build.parents or tmp.resolve().parent != ROOT:
        parser.error("仅允许在 Windows 工作区内验证开发构建")
    generated = build / "teeweave/generated/build-id.txt"
    build_id = (generated if generated.exists() else build / "build-id.txt").read_text().strip()
    if not re.fullmatch(r"tw-[0-9a-f]+", build_id):
        parser.error("缺少有效的构建标识")
    tmp.mkdir(exist_ok=True)
    out = Path(tempfile.mkdtemp(prefix="client-smoke-", dir=tmp))
    print(build_id, out, flush=True)
    failed = 0
    for driver in [args.driver] if args.driver else DRIVERS:
        for case in [args.case] if args.case else CASES:
            work = out / f"{driver}-{case}"
            try:
                smoke(build, work, driver, case, build_id)
            except (OSError, RuntimeError, subprocess.SubprocessError) as error:
                failed += 1
                print(f"FAIL {work.name}  {error}", flush=True)
    return int(failed != 0)


if __name__ == "__main__":
    raise SystemExit(main())
