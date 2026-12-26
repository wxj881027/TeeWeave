"""生成全新的 Windows x64 便携目录。只收集发布清单，拒绝覆盖旧包或玩家文件。"""

import argparse
from hashlib import sha256
from pathlib import Path
import re
import shutil
import zipfile


ROOT = Path(__file__).resolve().parents[1]
TW = ROOT / "teeweave"
REQUIRED = (
    "TeeWeave.exe", "twctl.exe", "libcurl.dll", "libfreetype.dll", "libogg.dll", "libopus.dll",
    "libopusfile.dll", "libpng16-16.dll", "libwavpack-1.dll", "libwinpthread-1.dll", "SDL2.dll",
    "sqlite3.dll", "steam_api.dll", "zlib1.dll",
)
OPTIONAL = ("vulkan-1.dll", "avcodec-*.dll", "avformat-*.dll", "avutil-*.dll", "swresample-*.dll", "swscale-*.dll")
LICENSES = {
    "third_party/luau/LICENSE.txt": "Luau.txt",
    "third_party/luau/lua_LICENSE.txt": "Lua.txt",
    "src/engine/external/glew/LICENSE.txt": "GLEW.txt",
    "src/engine/external/json-parser/LICENSE": "json-parser.txt",
    "ddnet-libs/opus/COPYING": "Opus.txt",
    "ddnet-libs/sdl/include/windows/SDL_copying.h": "SDL.txt",
    "ddnet-libs/vulkan/VulkanRT-License.txt": "VulkanRT.txt",
}
NATIVE = {"native-example": "TwCounter.dll", "map-example": "tw_map_example.dll"}


def copy(source, dest):
    if not source.is_file() or source.is_symlink() or ROOT not in source.resolve().parents:
        raise ValueError(f"文件不在工作区，或缺失文件 {source}")
    dest.parent.mkdir(exist_ok=True, parents=True)
    if dest.exists():
        raise FileExistsError(dest)
    shutil.copyfile(source, dest)


def check_binary(path):
    data = path.read_bytes().lower()
    if not data.startswith(b"mz"):
        raise ValueError(f"无法识别的二进制文件 {path}")
    for needle in (str(Path.home()).lower(), str(ROOT).lower()):
        for name in (needle, needle.replace("\\", "/")):
            if any(name.encode(enc) in data for enc in ("utf-8", "utf-16-le")):
                raise ValueError(f"编译产物含本地绝对路径 {path.name}")


def zip_folder(folder, dest):
    with zipfile.ZipFile(dest, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as bundle:
        for item in sorted(folder.rglob("*")):
            bundle.write(item, item.relative_to(folder.parent).as_posix())
    with zipfile.ZipFile(dest) as bundle:
        bad = bundle.testzip()
        if bad:
            raise ValueError(f"压缩包校验失败 {bad}")
    print(dest, sha256(dest.read_bytes()).hexdigest(), flush=True)


def package(build, api, out, archive, sdk_archive, wiki=False, center=False, collection=False):
    if ROOT not in build.parents or ROOT not in api.parents or build in out.parents:
        raise ValueError("构建与 API 必须来自工作区，输出目录不能位于构建目录内")
    if wiki:
        # 在生成包目录前检查可选依赖。站点由同一组受控的教程和样例生成。
        from wiki.build import build_site
    zipped = out.with_name(out.name + ".zip")
    sdk_zipped = out.with_name(out.name + "-SDK.zip")
    if out.exists() or (archive and zipped.exists()) or (sdk_archive and sdk_zipped.exists()):
        raise FileExistsError("请指定全新的输出路径，避免覆盖已有安装")
    generated = build / "teeweave/generated"
    build_id = (generated / "build-id.txt").read_text().strip()
    if not re.fullmatch(r"tw-[0-9a-f]{24}", build_id):
        raise ValueError("构建编号缺失")
    docs = (api / "api.md").read_text(encoding="utf-8")
    if build_id not in docs or "Provider " in docs or "game.map_ready" not in docs:
        raise ValueError("请先用当前客户端在空载状态下执行 tw_api")
    if build_id.encode() not in (build / "TeeWeave.exe").read_bytes():
        raise ValueError("客户端与生成头文件不是同一个构建")

    files = [build / name for name in REQUIRED]
    for wildcard in OPTIONAL:
        matches = list(build.glob(wildcard))
        if len(matches) > 1:
            raise ValueError(f"构建目录存在多个版本的 {wildcard}")
        files.extend(matches)
    for src in [*files, *(build / "teeweave" / folder / dll for folder, dll in NATIVE.items())]:
        check_binary(src)

    out.mkdir(parents=True)
    (out / "save").mkdir()
    (out / "storage.cfg").write_text("add_path save\nadd_path $DATADIR\n", encoding="ascii")
    for src in files:
        copy(src, out / src.name)
    # data 为 CMake 产生的游戏运行资源。排除服务端启动配置和非资源文件。
    for item in (build / "data").rglob("*"):
        if item.is_file() and item.name != "autoexec_server.cfg":
            if item.suffix.lower() in (".cfg", ".dll", ".ini", ".exe", ".log", ".bat", ".cmd"):
                raise ValueError(f"发现非游戏资源 {item}")
            copy(item, out / item.relative_to(build))
    for source, name in LICENSES.items():
        copy(ROOT / source, out / "licenses" / name)
    copy(ROOT / "license.txt", out / "license.txt")
    copy(TW / "portable.md", out / "README.md")
    sdk = out / "SDK"
    copy(ROOT / "license.txt", sdk / "license.txt")
    for src in (TW / "include/teeweave").glob("*.h*"):
        copy(src, sdk / "include/teeweave" / src.name)
    copy(generated / "teeweave/build.h", sdk / "include/teeweave/build.h")
    copy(generated / "build-id.txt", sdk / "build-id.txt")
    copy(ROOT / "qmclient_scripts/cmake-windows.cmd", sdk / "cmake-windows.cmd")
    for name in ("api.md", "weave.d.luau"):
        copy(api / name, sdk / name)
    for name in ("README.md", "examples/README.md", "mods/README.md", "backend/README.md",
                 "backend/forwarding.h", "backend/test_backend.cpp", "game/internal.h", "native-example/use_counter.luau"):
        copy(TW / name, sdk / name)
    for folder, dll in NATIVE.items():
        for src in [*(TW / folder).glob("*.cpp"), TW / folder / "CMakeLists.txt", TW / folder / "manifest.ini"]:
            copy(src, sdk / folder / src.name)
        copy(build / "teeweave" / folder / dll, sdk / folder / dll)
    if wiki:
        build_site(sdk / "wiki")
    mods = out / "TeeWeave/mods"
    mods.mkdir(parents=True)
    for src in sorted((TW / "examples").glob("*.luau")):
        source = src.read_text(encoding="utf-8-sig")
        if re.search(r"(?m)^--\s*default\s*=", source):
            raise ValueError(f"示例已经有默认开关 {src}")
        copy(src, sdk / "examples" / src.name)
        (mods / src.name).write_text("-- default=0\n" + source, encoding="utf-8", newline="\n")

    if center:
        if "manager.replace" not in docs:
            raise ValueError("API 导出文件不含管理页支持")
        copy(TW / "plugins/mod_center.luau", mods / "mod_center.luau")

    if collection:
        from package_collection import collect, optional_scripts, player_bundle, publish_files
        payload, _ = player_bundle(collect(), build_id, {})
        publish_files(out, payload)
        for fields, _, files in optional_scripts(build_id):
            if fields["id"] == "mod.center" and not center:
                continue
            for name, raw in files.items():
                target = out / "TeeWeave" / name
                if not target.exists():
                    publish_files(out / "TeeWeave", {name: raw})
                elif target.read_bytes() != raw:
                    raise ValueError(f"便携包和独立安装包不一致 {name}")

    # 包内没有预授权、玩家配置、脚本私有数据或后端测试 DLL。
    if (out / "TeeWeave/policy").exists() or any((out / "save").iterdir()):
        raise ValueError("安装目录不干净")
    print(f"Windows x64  {build_id}  {out}", flush=True)
    if archive:
        zip_folder(out, zipped)
    if sdk_archive:
        zip_folder(sdk, sdk_zipped)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--api", type=Path, required=True, help="当前客户端空载执行 tw_api 后的 TeeWeave 目录")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--zip", action="store_true")
    parser.add_argument("--sdk-zip", action="store_true", help="另行生成只含 SDK 的压缩包")
    parser.add_argument("--wiki", action="store_true", help="在 SDK 中附带可离线阅读的中文文档和教学示例")
    parser.add_argument("--center", action="store_true", help="附带默认禁用、未授权的独立插件中心")
    parser.add_argument("--collection", action="store_true", help="预装默认关闭的玩家插件、练习示例和离线插件目录")
    options = parser.parse_args()
    package(options.build.resolve(), options.api.resolve(), options.output.resolve(), options.zip, options.sdk_zip, options.wiki, options.center, options.collection)
