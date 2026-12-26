"""验证玩家安装包和待发布目录，离线操作真实目录页，不发起外部请求。"""

import argparse
import csv
import re
import tempfile
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
RELEASE = "https://github.com/wxj881027/TeeWeave-Mods/releases/download/"
BUNDLE = "TeeWeave-Plugins.zip"


def manifest(folder):
    checks = {}
    for line in (folder / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines():
        digest, name = line.split("  ", 1)
        assert name not in checks and re.fullmatch("[0-9a-f]{64}", digest)
        checks[name] = digest
    actual = {path.relative_to(folder).as_posix(): sha256(path.read_bytes()).hexdigest()
              for path in folder.rglob("*") if path.is_file() and path != folder / "SHA256SUMS.txt"}
    assert checks == actual
    flat = (folder / "SHA256SUMS-release.txt").read_text(encoding="utf-8").splitlines()
    archives = [f"{digest}  {Path(name).name}" for name, digest in actual.items() if name.endswith(".zip")]
    assert sorted(flat) == sorted(archives) and len(flat) == len({line[66:].lower() for line in flat})
    with (folder / "catalog.csv").open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    assert len(rows) == len({row["ID"] for row in rows}) == len(list((folder / "single").glob("*.zip")))
    return rows


def verify_files(folder, session, rows):
    known = {p.read_bytes() for p in (ROOT / "teeweave/plugins/collection").glob("*/*.luau")}
    assert len(known) == len(rows)
    previews = {p.relative_to(folder).as_posix() for p in (folder / "previews").glob("*.png")}
    assert previews.issubset({f'previews/{row["ID"]}.png' for row in rows})
    retired = set()
    mapping = (folder / "migration.md").read_text(encoding="utf-8")
    with ZipFile(folder / BUNDLE) as bundle:
        files = {"TeeWeave/plugin-guides/index.html"}
        for name in {"catalog.csv", "migration.md", *previews}:
            full = "TeeWeave/plugin-guides/" + name
            assert bundle.read(full) == (folder / name).read_bytes()
            files.add(full)
        for row in rows:
            identifier = row["ID"]
            assert re.fullmatch(r"[a-z0-9-]+\.[a-z0-9-]+", identifier)
            assert re.fullmatch(r"[a-zA-Z0-9.-]+\.zip", row["压缩包"])
            script = f"TeeWeave/mods/{identifier}.luau"
            guide = f"TeeWeave/plugin-guides/{identifier}.md"
            with ZipFile(folder / "single" / row["压缩包"]) as archive:
                assert sorted(archive.namelist()) == [script, guide]
                source = archive.read(script)
                assert sha256(source).hexdigest() == row["脚本 SHA-256"]
                assert source in known and bundle.read(script) == source
                known.remove(source)
                assert bundle.read(guide) == archive.read(guide)
                text = archive.read(guide).decode()
                assert row["名称"] in text and row["简介"] and row["简介"] in text
                assert row["操作"] and row["操作"] in text and row["脚本 SHA-256"] in text
                assert "使用与设置" in text and "权限与数据" in text
                for key in row["必要授权"].split() + row["按功能授权"].split():
                    assert key in text
                old_ids = row["已整合的旧 ID"].split()
                assert bool(old_ids) == (int(row["兼容参数数"]) > 0)
                for old in old_ids:
                    assert old not in retired and old in mapping and old in text
                    retired.add(old)
            files.update((script, guide))
        assert not known and sorted(bundle.namelist()) == sorted(files)
        assert not retired.intersection({row["ID"] for row in rows})
        # 只提取已经核对过的条目，到本次测试独占的新目录。
        bundle.extractall(session)
    print("Verified", len(rows), "single archives and matching combined payload")


def verify_extras(folder, repo, release, readme):
    extra = folder / "optional"
    examples = ROOT / "teeweave/examples"
    plugins = ROOT / "teeweave/plugins"
    sources = {path.name: b"-- default=0\n" + path.read_text(encoding="utf-8-sig").encode()
               for path in examples.glob("*.luau")}
    for name in ("mod_center.luau", "practice_feedback.luau"):
        sources[name] = (plugins / name).read_text(encoding="utf-8-sig").encode()
    expected = set()
    with ZipFile(extra / "TeeWeave-Examples.zip") as archive:
        assert release + "TeeWeave-Examples.zip" in readme
        for filename, script in sources.items():
            key = re.search(rb"^-- id=([a-z0-9.-]+)$", script, re.M)[1].decode()
            version = re.search(rb"^-- version=([0-9.]+)$", script, re.M)[1].decode()
            name = f"TeeWeave-{key}-{version}.zip"
            assert release + name in readme
            paths = [f"mods/{filename}", f"plugin-guides/{key}.md"]
            with ZipFile(extra / name) as single:
                assert sorted(single.namelist()) == ["TeeWeave/" + p for p in paths]
                for path in paths:
                    filename = "optional/" + path
                    expected.add(filename)
                    raw = single.read("TeeWeave/" + path)
                    assert raw == archive.read("TeeWeave/" + path) == (repo / filename).read_bytes()
                    if path.endswith(".luau"):
                        assert raw == script and raw.count(b"-- default=0\n") == 1
                    else:
                        assert key in raw.decode() and sha256(script).hexdigest() in raw.decode()
        assert len(archive.namelist()) == len(expected)
    for subdir, special in [("native-example", ["use_counter.luau", "plugin.cpp"]), ("map-example", ["tiles.cpp"])]:
        name = f"TeeWeave-{subdir}-source.zip"
        assert release + name in readme
        with ZipFile(extra / name) as archive:
            paths = [subdir + "/" + p for p in ("README.md", "CMakeLists.txt", "manifest.ini", "license.txt", *special)]
            assert sorted(archive.namelist()) == sorted(paths)
            for path in paths:
                filename = "native/" + path
                expected.add(filename)
                raw = archive.read(path)
                assert raw == (repo / filename).read_bytes()
                if path.endswith("license.txt"):
                    assert raw == (ROOT / "license.txt").read_bytes()
                elif not path.endswith("README.md"):
                    assert raw == (ROOT / "teeweave" / path).read_bytes()
    assert len(list(extra.glob("*.zip"))) == len(sources) + 3
    print("Verified independent optional installers, disabled defaults, two source-only native examples")
    return expected


def verify_repo(folder, repo, session, rows):
    readme = (repo / "README.md").read_text(encoding="utf-8")
    tag = re.search(r"\btw-[0-9a-f]{24}\b", readme)[0]
    release = RELEASE + tag + "/"
    assert release + BUNDLE in readme
    expected = {"README.md", "index.html"} | verify_extras(folder, repo, release, readme)
    for name in ["catalog.csv", "migration.md", *(p.relative_to(folder).as_posix()
                                                  for p in (folder / "previews").glob("*.png"))]:
        assert (repo / name).read_bytes() == (folder / name).read_bytes()
        expected.add(name)
    for row in rows:
        identifier = row["ID"]
        assert release + row["压缩包"] in readme and f"plugin-guides/{identifier}.md" in readme
        for filename in (f"mods/{identifier}.luau", f"plugin-guides/{identifier}.md"):
            expected.add(filename)
            assert (repo / filename).read_bytes() == (session / "TeeWeave" / filename).read_bytes()
    actual = {p.relative_to(repo).as_posix() for p in repo.rglob("*") if p.is_file()}
    assert actual == expected, actual ^ expected
    # 待发布文件不得夹带本机目录。
    for name in expected:
        if not name.endswith(".png"):
            text = (repo / name).read_text(encoding="utf-8-sig")
            assert not re.search(r"(?i)\b[a-z]:[/\\]|file://", text), name
    print("Verified clean public staging tree and release tag", tag)
    return release


def exercise(page, file, rows, session, width, mode, release):
    count = len(rows)
    page.set_viewport_size({"width": width, "height": 920})
    page.goto(file.as_uri())
    visible = page.locator("section details:visible")
    assert visible.count() == count
    extra_links = page.locator("details.optional a[download]")
    if mode != "installed":
        page.locator("details.optional summary").click()
        assert extra_links.count() == 10 and "分身小窗" in page.locator("details.optional").inner_text()
        assert not page.evaluate("document.documentElement.scrollWidth > window.innerWidth")
        page.locator("details.optional summary").click()
    assert page.locator("a[download]").count() == (0 if mode == "installed" else count + 1 + extra_links.count())
    targets = page.locator("a[download]").evaluate_all("links=>links.map(a=>a.getAttribute('href'))")
    if mode == "offline":
        assert set(targets) == {p.relative_to(file.parent).as_posix() for p in file.parent.rglob("*.zip")}
    elif mode == "public":
        assets = {line[66:] for line in (session / "release-sums.txt").read_text(encoding="utf-8").splitlines()}
        assert set(targets) == {release + name for name in assets}
    previews = page.locator("img.preview").evaluate_all("list=>list.map(img=>img.getAttribute('src'))")
    assert set(previews) == {p.relative_to(file.parent).as_posix() for p in (file.parent / "previews").glob("*.png")}
    if width == 1440 and mode == "offline":
        page.screenshot(path=session / "index.png")
    page.locator("#brand").select_option(label="Qm")
    page.locator("#kind").select_option(label="练习与保护")
    page.locator("#perm").select_option(label="game.practice")
    page.locator("#q").fill("qm.practice")
    assert visible.count() == 1
    visible.locator("summary").click()
    assert "tw_practice_exit" in visible.inner_text() and "+tw_action qm.swap" in visible.inner_text()
    assert visible.locator("tbody tr").count() > 4
    assert not page.evaluate("document.documentElement.scrollWidth > window.innerWidth")
    if width == 390 and mode == "offline":
        page.screenshot(path=session / "mobile.png")
    if width == 1440 and mode == "offline":
        anchor = visible.locator("a[download]")
        expected = file.parent / anchor.get_attribute("href")
        with page.expect_download() as pending:
            anchor.click()
        assert pending.value.path().read_bytes() == expected.read_bytes()
    page.locator("#perm").select_option("no")
    assert page.locator("#none").is_visible()
    page.locator("button[type=reset]").click()
    page.wait_for_function("n=>document.querySelectorAll('section details:not([hidden])').length===n", arg=count)
    page.locator("#q").fill("bc_snap_tap")
    assert visible.count() == 1 and "best.snap-tap" in visible.inner_text()
    page.locator("#q").fill("qm_repeat")
    assert visible.count() == 1 and "qm.repeat" in visible.inner_text()
    visible.locator("summary").click()
    assert "长按不会复读" in visible.inner_text() and "game.bind" in visible.inner_text()
    assert "game.input" not in visible.inner_text()
    page.locator("#q").fill("qm.follow")
    assert visible.count() == 1 and "qm.follow" in visible.inner_text()
    visible.locator("summary").click()
    assert "「跟随」" in visible.inner_text() and "「停止」" in visible.inner_text()
    assert "「应用」" not in visible.inner_text()
    page.locator("#q").fill("qm.auto-switch")
    assert visible.count() == 1 and "qm.resume" in visible.inner_text()
    visible.locator("summary").click()
    assert "跨 ID" in visible.inner_text() and "切换角色" in visible.inner_text()
    page.locator("#q").fill("qm.regex")
    assert visible.count() == 1 and "qm.word-filter" in visible.inner_text()
    visible.locator("summary").click()
    assert "重新填写" in visible.inner_text() and visible.locator("th.group").count() == 2
    page.locator("#perm").select_option("game.bind")
    page.locator('[data-find="exora.motion"]').click()
    assert visible.count() == 1 and visible.locator("th.group").count() == 3
    assert "跑动扬尘" in visible.inner_text() and page.locator("#perm").input_value() == ""
    assert not page.evaluate("document.documentElement.scrollWidth > window.innerWidth")


def run(folder, chrome, repo):
    session = Path(tempfile.mkdtemp(prefix="catalog-", dir=ROOT / "tmp"))
    print("Extracted", session, flush=True)
    rows = manifest(folder)
    verify_files(folder, session, rows)
    (session / "release-sums.txt").write_bytes((folder / "SHA256SUMS-release.txt").read_bytes())
    release = verify_repo(folder, repo, session, rows) if repo else ""
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=chrome, headless=True, args=["--disable-background-networking"])
        context = browser.new_context(accept_downloads=True, offline=True, locale="zh-CN")
        page = context.new_page()
        page.set_default_timeout(8000)
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        for width in (1440, 768, 390):
            exercise(page, folder / "index.html", rows, session, width, "offline", release)
            exercise(page, session / "TeeWeave/plugin-guides/index.html", rows, session, width, "installed", release)
            if repo:
                exercise(page, repo / "index.html", rows, session, width, "public", release)
        assert not errors, errors
        browser.close()
    print("PASS offline catalog, 3 widths, filters, consent, input actions, legacy search, single download")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--chrome", type=Path, default=Path("C:/Program Files/Google/Chrome/Application/chrome.exe"))
    parser.add_argument("--repo", type=Path, help="打包器输出的待发布目录，含可选插件和原生示例源码")
    args = parser.parse_args()
    run(args.folder.resolve(), args.chrome, args.repo.resolve() if args.repo else None)
