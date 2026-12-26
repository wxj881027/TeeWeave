"""将经过审核的中文教程、样例和实机图生成为可离线打开的文档站。"""
import argparse
import html
import json
from pathlib import Path
import re
import shutil

import markdown
from markdown.extensions.toc import TocExtension, slugify_unicode
from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import get_lexer_by_name

HERE = Path(__file__).resolve().parent
WIKI = HERE.parents[1] / "docs/wiki"
CHAPTERS = {
    "了解 TeeWeave": ["project", "install", "examples", "trust"],
    "编写 Luau 插件": ["first-mod", "options", "ai", "sharing"],
    "原生开发": ["native", "rendering"],
    "查阅和排错": ["reference", "troubleshooting"],
}
MEDIA = ("center", "scene", "apart", "mini-options", "manage", "consent", "shortcut", "comet", "bubbles", "renderer",
         "speed", "speed-options", "hello", "background")
SAMPLES = {
    "hello.luau", "velocity.luau", "my_speed.luau", "font_demo.luau", "preview.luau",
    "my_freeze.luau", "motion.luau", "motion_badge.luau", "threshold.luau", "notice.luau",
    "toggle.luau", "second_view.luau", "replacement.luau", "use_math.luau",
    "plugin.cpp", "manifest.ini", "CMakeLists.txt",
}
FENCE = re.compile(r"(?:<!-- sample:([\w.-]+) -->\n)?\x60{3}([\w+-]+)\n(.*?)\n\x60{3}", re.S)
TITLES = {"cpp": "C++", "luau": "Luau", "bat": "命令提示符", "ini": "INI", "cmake": "CMake", "text": "文本"}
SEARCH = """<dialog id="search" aria-label="搜索文档">
<form method="dialog"><label for="query">搜索文档</label><button aria-label="关闭搜索">Esc</button></form>
<input id="query" type="search" placeholder="输入功能、命令或接口名称…" autocomplete="off" autofocus>
<div id="results" aria-live="polite"></div><p>↑ ↓ 选择结果　Enter 跳转　Esc 关闭</p></dialog>"""
FILTER = """<div class="api-filter"><label for="filter">筛选接口</label>
<input type="search" id="filter" placeholder="例如 draw.scene、颜色、权限…" autocomplete="off">
<output id="matches" for="filter" aria-live="polite"></output></div>"""
TOP = """<a href="#main" class="skip">跳至正文</a>
<header><div class="top">
<a class="brand" href="index.html"><img src="mark.svg" width="36" height="36" alt="">TeeWeave <span>文档</span></a>
<nav class="primary-nav" aria-label="快捷入口">
<a href="install.html">玩家指南</a><a href="first-mod.html">插件教程</a>
<a href="reference.html">接口速查</a><a href="options.html#designer">速度表配置器</a></nav>
<button type="button" id="find" aria-label="搜索文档" aria-keyshortcuts="Control+k Meta+k">
<svg viewBox="0 0 24 24"><circle cx="10" cy="10" r="6.5"/><path d="m15 15 6 6"/></svg>
<span>搜索文档</span><kbd>Ctrl K</kbd></button>
<button id="menu" type="button" aria-controls="contents" aria-expanded="false" aria-label="目录">
<svg viewBox="0 0 24 24"><path d="M3 6h18M3 12h18M3 18h18"/></svg></button></div></header>"""
FOOT = """<footer><div><small>TeeWeave　/　Windows x64　·　DDNet 20.3　·　SDK ABI 1.0</small>
<a href="#page-top">回到顶部 ↑</a></div></footer>"""


def read(path):
    return path.read_text(encoding="utf-8")


def write(path, text):
    path.write_text(text, encoding="utf-8", newline="\n")


def link(name, text, current):
    active = ' aria-current="page"' if name == current else ""
    return f'<a href="{name}.html"{active}>{html.escape(text)}</a>'


def shell(title, content, sidebar, home=False):
    body = "landing" if home else "reader"
    return f"""<!doctype html>
<html lang="zh-CN" id="page-top"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="TeeWeave 中文文档。安装、调整、编写 DDNet 插件，学习 Luau 脚本和 C++ SDK。">
<title>{html.escape(title)} · TeeWeave 文档</title>
<link rel="icon" type="image/svg+xml" href="mark.svg"><link rel="stylesheet" href="site.css">
<script src="search.js" defer></script><script src="site.js" defer></script>
</head><body class="{body}">{TOP}
<div class="layout">{sidebar}{content}</div>
{FOOT}{SEARCH}<div id="notice" role="status" aria-live="polite"></div></body></html>
"""


def code_block(match, samples):
    name, lang, source = match.groups()
    if name:
        if name not in SAMPLES or name in samples:
            raise ValueError(f"unapproved or duplicate example {name}")
        samples[name] = source + "\n"
    lexer = get_lexer_by_name("lua" if lang == "luau" else lang)
    colored = highlight(source, lexer, HtmlFormatter(nowrap=True))
    download = f'<a href="samples/{name}" download>下载 ↓</a>' if name else ""
    return (f'<div class="snippet"><div class="code-bar"><span>{name or TITLES[lang]}</span>'
            f'{download}<button type="button" class="copy">复制</button></div>'
            f'<pre tabindex="0"><code>{colored}</code></pre></div>')


def render(source, samples):
    blocks = []

    def insert(match):
        blocks.append(code_block(match, samples))
        return f"TEEW_CODE_{len(blocks)}"

    source = FENCE.sub(insert, source)
    source = re.sub(r"\]\(([\w-]+)\.md(#[^)]*)?\)", r"](\1.html\2)", source)
    md = markdown.Markdown(extensions=["tables", "sane_lists", TocExtension(slugify=slugify_unicode, toc_depth=2)])
    markup = md.convert(source)
    for i, block in enumerate(blocks, 1):
        token = f"<p>TEEW_CODE_{i}</p>"
        if markup.count(token) != 1:
            raise ValueError("code example must be a separate block")
        markup = markup.replace(token, block)
    if "<!-- widget:designer -->" in markup:
        designer = read(HERE / "designer.html").replace("{{script}}", html.escape(samples["my_speed.luau"]))
        markup = markup.replace("<!-- widget:designer -->", designer)
    markup = markup.replace("<!-- widget:filter -->", FILTER)
    markup = markup.replace("<table>", '<div class="wide" tabindex="0"><table>').replace("</table>", "</table></div>")
    markup = re.sub(r'<p><img alt="([^"]+)" src="(media/[^"]+)"\s*/></p>',
                    r'<figure><a href="\2" target="_blank" rel="noopener"><img alt="\1" src="\2" loading="lazy"></a>'
                    r'<figcaption>\1 · 点击查看原图</figcaption></figure>', markup)
    return markup, md.toc_tokens[0]["children"]


def chapters(titles, current):
    return "".join(f'<div><h2>{group}</h2>' + "".join(link(n, titles[n], current) for n in names) + "</div>"
                   for group, names in CHAPTERS.items())


def search_rows(name, source, title, headings):
    # 按章节切分，阅读本地文件时不发起网络请求。
    sections = re.split(r"(?m)^## ", FENCE.sub("", source))
    if len(sections) != len(headings) + 1:
        raise ValueError(f"{name} headings changed")
    for section, entry in zip(sections, [None, *headings]):
        subtitle = entry["name"] if entry else ""
        href = name + ".html" + ("#" + entry["id"] if entry else "")
        clean = re.sub(r"<!--.*?-->|!\[.*?\]\(.*?\)|\]\(.*?\)", "", section.partition("\n")[2])
        plain = " ".join(re.sub(r"[\x60*#\[|]|---", " ", clean).split())
        yield [href, title, subtitle, plain]


def article(name, index, titles, content, headings):
    names = list(titles)
    group = next(group for group, pages in CHAPTERS.items() if name in pages)
    sections = "".join(f'<a href="#{entry["id"]}">{entry["name"]}</a>' for entry in headings)
    prev = names[index - 1] if index else None
    nxt = names[index + 1] if index + 1 < len(names) else None
    before = link(prev, "← " + titles[prev], name) if prev else link("index", "← 文档首页", name)
    after = link(nxt, titles[nxt] + " →", name) if nxt else link("index", "返回首页 →", name)
    return f"""<main id="main"><div class="trail"><a href="index.html">文档</a> / {group}</div>
<article>{content}</article><nav class="pager" aria-label="相邻章节">{before}{after}</nav></main>
<aside><nav aria-label="本页目录"><b>本页内容</b>{sections}</nav></aside>"""


def build_site(output):
    if output.exists() and any(output.iterdir()):
        raise FileExistsError(f"Choose an empty output directory: {output}")
    pages = {name: read(WIKI / (name + ".md")) for names in CHAPTERS.values() for name in names}
    titles = {name: text.partition("\n")[0].removeprefix("# ") for name, text in pages.items()}
    output.mkdir(parents=True, exist_ok=True)
    samples, index = {}, []
    for i, (name, source) in enumerate(pages.items()):
        content, headings = render(source, samples)
        index.extend(search_rows(name, source, titles[name], headings))
        body = article(name, i, titles, content, headings)
        sidebar = f'<nav id="contents" aria-label="文档目录">{chapters(titles, name)}</nav>'
        write(output / (name + ".html"), shell(titles[name], body, sidebar))
    home = read(HERE / "home.html").replace("{{chapter_links}}", chapters(titles, None))
    nav = f'<nav id="contents" aria-label="文档目录">{chapters(titles, None)}</nav>'
    write(output / "index.html", shell("为 DDNet 编写你的第一个插件", home, nav, True))
    index.insert(0, ["options.html#designer", "速度表配置器", "试调外观并下载", "位置 字号 颜色 透明度 my_speed.luau"])
    write(output / "search.js", "window.TW_INDEX=" + json.dumps(index, ensure_ascii=False) + ";\n")
    if samples.keys() != SAMPLES:
        raise ValueError(f"missing samples: {SAMPLES - samples.keys()}")
    (output / "samples").mkdir()
    for name, body in samples.items():
        write(output / "samples" / name, body)
    (output / "media").mkdir()
    for name in MEDIA:
        shutil.copyfile(WIKI / "media" / (name + ".png"), output / "media" / (name + ".png"))
    for name in ("mark.svg", "site.js", "site.css"):
        shutil.copyfile(HERE / name, output / name)
    write(output / ".nojekyll", "")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    build_site(parser.parse_args().output)
