"""生成相互独立的 Luau 安装包、离线索引和总包。仅处理仓库内的发布目录。"""

import argparse
import csv
import html
import io
import re
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
TW = ROOT / "teeweave"
SOURCE = TW / "plugins/collection"
OPTION = re.compile(
    r'^\s*([a-z0-9_-]{1,48}) = o\.(slider|choice)\("([a-z0-9_-]{1,48})", "([^"]+)", (-?\d+), (.+)\),$', re.M)
KEY = re.compile(r"[a-z][a-z0-9-]*\.[a-z0-9-]+")
BACKTICK = chr(96)


@dataclass(frozen=True)
class Plugin:
    identifier: str
    name: str
    version: str
    category: str
    reference: str
    source: bytes
    summary: str
    usage: str
    options: tuple
    permissions: tuple
    actions: tuple
    texts: tuple

    @property
    def brand(self):
        return self.name.split(" ", 1)[0]

    @property
    def archive(self):
        return self.brand + "-" + self.identifier.split(".", 1)[1] + "-" + self.version + ".zip"

    @property
    def filename(self):
        return "TeeWeave/mods/" + self.identifier + ".luau"

    @property
    def digest(self):
        return sha256(self.source).hexdigest()


def read_options(data, identifier):
    rows = []
    keys = set()
    for match in OPTION.finditer(data):
        field, kind, key, label, default, bounds = match.groups()
        if key in keys or field != key:
            raise ValueError(f"{identifier} 的选项键重复或不一致 {key}")
        keys.add(key)
        if kind == "choice":
            if not re.fullmatch(r'"[^"]+"', bounds):
                raise ValueError(f"{identifier} 的选项格式不明确 {key}")
            choices = bounds[1:-1].split("|")
            if not all(choices) or not 1 <= int(default) <= len(choices) <= 8:
                raise ValueError(f"{identifier} 的枚举值越界 {key}")
            bounds = " / ".join(choices)
            default = choices[int(default) - 1]
        else:
            low, high = map(int, bounds.split(","))
            if not -1000000 <= low <= int(default) <= high <= 1000000:
                raise ValueError(f"{identifier} 的数值超出范围 {key}")
            bounds = f"{low} 至 {high}"
        rows.append((label, default, bounds, key))
    if len(rows) != data.count("o.choice(") + data.count("o.slider(") or len(rows) > 32:
        raise ValueError(f"{identifier} 的参数声明格式或数量不符合发布约定")
    return tuple(rows)


def parse(path, registry, permissions):
    raw = path.read_bytes()
    data = raw.decode("utf-8").replace("\r\n", "\n")
    meta = re.findall(r"^-- (\w+)=(.+)$", data, re.M)
    fields = dict(meta)
    identifier = fields["id"]
    name = fields["name"]
    if (len(meta) != len(fields) or fields.get("default") != "0" or not KEY.fullmatch(identifier)
            or not re.fullmatch(r"\d+\.\d+\.\d+", fields["version"])
            or not name.startswith(path.parent.name + " ") or not re.fullmatch(r"[a-zA-Z0-9]+", path.parent.name)
            or identifier.split(".")[1] != path.stem or not identifier.isascii()):
        raise ValueError(f"检查插件 ID、名称、版本、默认状态和路径 {path}")
    category, reference = registry[identifier]
    notes = data.split("\n\n", 1)[1].splitlines()
    if not notes[0].startswith("-- "):
        raise ValueError(f"{identifier} 缺少首行功能介绍")
    hint = notes[1][6:] if len(notes) > 1 and notes[1].startswith("-- 操作 ") else ""
    required = set(re.findall(r'if not weave\.allowed\("([a-z0-9_.-]+)"\) then print\("等待授权 ', data))
    requested = fields["permissions"].split(",") if "permissions" in fields else []
    if len(set(requested)) != len(requested) or not required.issubset(requested):
        raise ValueError(f"权限声明不一致 {identifier}")
    details = tuple((key, "必需" if key in required else "按功能", permissions[key]) for key in requested)
    commands = ()
    if '"game.action"' in data:
        if "+tw_action" not in hint:
            raise ValueError(f"请为 {identifier} 补充按键用法")
        brand = identifier.split(".")[0]
        commands = tuple(dict.fromkeys(re.findall(r'(?<![a-z0-9_.])' + brand + r'\.[a-z][a-z0-9_-]*', hint)))
        if not commands:
            raise ValueError(f"{identifier} 缺少动作名")
    defaults = re.search(r'^local defaults = \{(.+)\}$', data, re.M)
    texts = tuple(re.findall(r'([a-z0-9_-]+) = "([^"]*)"', defaults[1])) if defaults else ()
    if '"options.text"' in data and not texts:
        raise ValueError(f"{identifier} 的文本参数缺少说明")
    return Plugin(identifier, name, fields["version"], category, reference, raw, notes[0][3:], hint,
                  read_options(data, identifier), details, commands, texts)


def collect():
    with (SOURCE.with_suffix(".tsv")).open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    registry = {r["id"]: (r["category"], r["reference"]) for r in rows}
    # 授权说明和客户端保持同源，插件自身不能提供权限解释。
    translations = (TW / "game/permissions.cpp").read_text(encoding="utf-8")
    permissions = dict(re.findall(r'if\(Name == "([a-z0-9_.-]+)"\)\s+return Chinese \? "([^"]+)"', translations))
    records = [parse(p, registry, permissions) for p in sorted(SOURCE.glob("*/*.luau"))]
    ids = {p.identifier for p in records}
    if (not ids or ids != set(registry) or len(records) != len(ids) or len(rows) != len(ids)
            or len({p.archive.lower() for p in records}) != len(ids)):
        raise ValueError("插件、包名或来源索引有重复或缺失 " + str(ids ^ set(registry)))
    return records


def code(text):
    return BACKTICK + text + BACKTICK


def guide(p, build_id):
    rows = [f"# {p.name}", "", p.summary, "",
            f"分类为{p.category}。脚本版本 {p.version}，配套客户端构建 {code(build_id)}。", "",
            f"参考 {p.brand} 的 {code(p.reference)} 这一功能线索。这里按 TeeWeave 接口独立实现，实际行为以此页为准。", "",
            "## 安装与启用", "",
            f"1. 关闭开发客户端。把压缩包内的 {code(p.filename)} 放到 {code('TeeWeave.exe')} 同级目录下的对应位置。保留文件名和扩展名。",
            "2. 启动配套客户端，按 F1 输入 " + code("tw_settings original") + "。也可在客户端运行时放入脚本后先输入 " + code("tw_scan") + "。",
            f"3. 找到「{p.name}」，启用并逐项查看权限。也可用 {code('tw_enable ' + p.identifier)} 启用。脚本更新时请重新核对授权。"]
    if p.options:
        rows += [f"4. 打开「选项」，或在 F1 输入 {code('tw_options ' + p.identifier)} 后收起控制台。修改参数，按需恢复默认值。"]
    rows += ["", "## 使用", "", p.usage or "启用后进入地图，在符合上述条件时自动生效。"]
    if p.actions:
        rows += ["", "下面是可绑定的动作。先在按键设置中选好空闲键。示例只展示第一个动作，请将 F8 换成你的空闲键。", "",
                 code('bind f8 "+tw_action ' + p.actions[0] + '"'), ""]
        rows.extend("- " + code("+tw_action " + item) for item in p.actions)
        rows += ["", "每个动作绑定不同的键。停用插件不会改动已有绑定。仅当示例键原来为空时，用 " + code("unbind f8") + " 移除示例绑定。"]
    if p.texts:
        rows += ["", "文本参数保存在这个插件自己的存储中。在 F1 输入下面的命令，替换「内容」。单个减号恢复默认值，不要填写密码或密钥。", ""]
        for key, text in p.texts:
            rows.append("- " + code(f"tw_text {p.identifier} {key} 内容") + "，默认" + (code(text) if text else "为空") + "。")
    rows += ["", "## 权限", ""]
    if p.permissions:
        for key, mode, summary in p.permissions:
            rows.append(f"- {mode} {code(key)}。{summary}")
        rows += ["", "选中插件后点「查看并授权」。只授予需要的权限。未授权时可以看到插件条目，对应能力仍不会生效。"]
    else:
        rows.append("无需额外授权，仍可使用公开游戏数据、绘制和脚本私有存储。")
    if p.options:
        rows += ["", "## 可调参数", "", "| 选项 | 默认值 | 范围 | 键 |", "| --- | --- | --- | --- |"]
        for label, default, values, key in p.options:
            rows.append(f"| {label} | {default} | {values} | {code(key)} |")
    rows += ["", "## 停用或移除", "",
             "在插件管理页关闭，或用 " + code("tw_disable " + p.identifier) + "。已发送的消息和已经发生的服务器操作无法撤回。",
             f"要移除时，退出客户端后只移走 {code(p.filename)}。同一个 ID 只保留一份。移走脚本不会删除它的私有存储。如需撤销权限，请在移除前到授权页撤销。",
             "", "脚本 SHA-256 为 " + code(p.digest) + "。", ""]
    return "\n".join(rows).encode("utf-8")


def card(p, links):
    e = html.escape
    authorizations = " ".join(key for key, _, _ in p.permissions)
    request = f'<span class="ask">{len(p.permissions)} 项授权</span>' if authorizations else '<span class="free">无额外权限</span>'
    label = "yes " + authorizations if authorizations else "no"
    sections = [
        f'<details data-brand="{e(p.brand)}" data-kind="{e(p.category)}" data-perm="{e(label)}">',
        f'<summary class="row"><span><strong>{e(p.name)}</strong><small>{e(p.identifier)}</small></span>'
        f'<span class="kind">{e(p.category)}</span><span class="desc">{e(p.summary)}</span>{request}</summary>',
        '<div class="more"><div class="actions">',
        f'<code>tw_enable {e(p.identifier)}</code>',
    ]
    if p.options:
        sections.append(f'<code>tw_options {e(p.identifier)}</code>')
    sections.append(f'<code>tw_disable {e(p.identifier)}</code>')
    if links:
        sections.append(f'<a download href="single/{e(p.archive)}">独立包 ↓</a>')
    sections.append("</div>")
    if p.usage:
        sections.append(f"<p>{e(p.usage)}</p>")
    if p.actions:
        sections.append('<h3>绑定动作</h3><p>不同动作请选择不同的空闲键，下面以 F8 为例。</p>')
        sections.extend(f'<div><code>bind f8 &quot;+tw_action {e(a)}&quot;</code></div>' for a in p.actions)
    if p.texts:
        sections.append("<h3>文本设置</h3><p>用自己的文本替换「内容」，单个减号恢复默认值。</p>")
        for key, value in p.texts:
            sections.append(f'<div><code>tw_text {e(p.identifier)} {e(key)} 内容</code> 默认值为 {e(value) or "空"}</div>')
    if p.permissions:
        sections.append("<h3>授权说明</h3><ul>")
        for key, mode, note in p.permissions:
            sections.append(f"<li>{e(mode)} <code>{e(key)}</code> {e(note)}</li>")
        sections.append("</ul>")
    if p.options:
        sections.append("<h3>可调参数</h3><table><thead><tr><th>选项</th><th>默认值</th><th>范围</th></tr></thead><tbody>")
        for title, default, limits, _ in p.options:
            sections.append(f"<tr><td>{e(title)}</td><td>{e(default)}</td><td>{e(limits)}</td></tr>")
        sections.append("</tbody></table>")
    sections.append(f"<p>版本 {p.version} · 参考配置 <code>{e(p.reference)}</code></p></div></details>")
    return "\n".join(sections)


def index(items, build_id, links):
    def options(values):
        return "".join("<option>" + html.escape(k) + "</option>" for k in sorted(set(values)))

    data = {
        "BUILD": build_id,
        "COUNT": str(len(items)),
        "BRANDS": str(len({p.brand for p in items})),
        "ALL": '<a class="pack" download href="TeeWeave-Plugins.zip">下载总包 <b>↓</b></a>' if links else "",
        "SOURCE": options(p.brand for p in items),
        "CATS": options(p.category for p in items),
        "PERMS": options(key for p in items for key, _, _ in p.permissions),
        "CARDS": "\n".join(card(p, links) for p in items),
    }
    template = Path(__file__).with_name("collection.html").read_text(encoding="utf-8")
    return re.sub(r"@([A-Z]+)@", lambda m: data[m[1]], template).encode("utf-8")


def sheet(records):
    buf = io.StringIO(newline="")
    out = csv.writer(buf)
    out.writerow(["ID", "名称", "版本", "分类", "配置线索", "简介", "操作", "必要授权", "按功能授权", "参数数", "压缩包", "脚本 SHA-256"])
    for p in records:
        out.writerow([p.identifier, p.name, p.version, p.category, p.reference, p.summary, p.usage,
                      " ".join(k for k, m, _ in p.permissions if m == "必需"),
                      " ".join(k for k, m, _ in p.permissions if m != "必需"), len(p.options), p.archive, p.digest])
    return buf.getvalue().encode("utf-8-sig")


def write_and_verify(path, members):
    # 固定时间戳使相同内容的单包在相同打包环境中可重现。
    with ZipFile(path, "x") as archive:
        for name, payload in sorted(members.items()):
            entry = ZipInfo(name)
            entry.create_system = 0
            archive.writestr(entry, payload, compress_type=ZIP_DEFLATED, compresslevel=9)
    with ZipFile(path) as archive:
        if sorted(archive.namelist()) != sorted(members):
            raise ValueError(f"打包条目不一致 {path}")
        for name, data in members.items():
            if archive.read(name) != data:
                raise ValueError(f"打包内容不一致 {path} {name}")


def package(build, dest):
    build_id = (build / "teeweave/generated/build-id.txt").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"tw-[0-9a-f]{24}", build_id) or build_id.encode() not in (build / "TeeWeave.exe").read_bytes():
        raise ValueError("客户端和构建标识不匹配，请先构建当前 Windows 客户端")
    records = collect()
    dest.mkdir(parents=True, exist_ok=False)
    single = dest / "single"
    single.mkdir()
    all_files = {}
    for item in records:
        files = {
            item.filename: item.source,
            "TeeWeave/plugin-guides/" + item.identifier + ".md": guide(item, build_id),
        }
        write_and_verify(single / item.archive, files)
        all_files.update(files)
    all_files["TeeWeave/plugin-guides/index.html"] = index(records, build_id, False)
    all_files["TeeWeave/plugin-guides/catalog.csv"] = sheet(records)
    write_and_verify(dest / "TeeWeave-Plugins.zip", all_files)
    (dest / "index.html").write_bytes(index(records, build_id, True))
    (dest / "catalog.csv").write_bytes(sheet(records))
    (dest / "安装说明.md").write_text(
        f"# TeeWeave 插件集\n\n配套构建 {code(build_id)}，共 {len(records)} 个独立脚本。\n\n"
        "1. 双击 index.html 离线检索。single 文件夹里是各个独立包，TeeWeave-Plugins.zip 是总包。二选一。\n"
        "2. 把所选包内的 TeeWeave 文件夹解压到配套 TeeWeave.exe 所在目录。请先备份本地改动。相同 ID 只保留一份。\n"
        "3. 启动客户端，F1 输入 tw_settings original，找到插件并启用。查看并授权所需能力，点「选项」调参。"
        "如果客户端已经运行，先输入 tw_scan。没有额外授权也能启用的脚本仍可读取公开数据或绘制画面。\n"
        "4. 按键、文本参数、权限和生效条件见各包的 TeeWeave/plugin-guides/。建议先在本地服试一两个插件，"
        "不要批量授予操作权限。练习期间真实服务器时间仍在流逝，F1 输入 tw_practice_exit 可强制退出。\n"
        "5. 需要撤销权限时打开原版管理页，选择已批准的权限后撤销。停用插件后退出客户端，再移走对应的单个脚本即可。"
        "这不会撤回历史消息、服务器操作或改动已有绑定。脚本文件更换后须重新检查授权和参数。\n\n"
        "包内没有 DLL、证书、账号、预置授权、客户端二进制文件或第三方素材。不要把整套开发客户端上传到公共目录。\n",
        encoding="utf-8", newline="\n")
    checksums = "".join(f"{sha256(p.read_bytes()).hexdigest()}  {p.relative_to(dest).as_posix()}\n"
                        for p in sorted(dest.rglob("*")) if p.is_file())
    (dest / "SHA256SUMS.txt").write_text(checksums, encoding="utf-8", newline="\n")
    print(build_id, len(records), "independent archives + aggregate", Counter(p.brand for p in records))
    print(sum(len(p.options) for p in records), "adjustable options", dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    package(args.build.resolve(), args.output.resolve())
