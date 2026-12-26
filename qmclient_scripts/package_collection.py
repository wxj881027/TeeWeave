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
REPO = "https://github.com/wxj881027/TeeWeave-Mods"
BUNDLE = "TeeWeave-Plugins.zip"
BACKUP = "退出客户端，将原脚本和自己改过的文件备份到扫描目录外。"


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
    text_defaults: dict
    groups: dict
    needs: dict
    conflicts: tuple
    imports: tuple
    tags: str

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
    if len(rows) != data.count("o.choice(") + data.count("o.slider(") or len(rows) > 128:
        raise ValueError(f"{identifier} 的参数声明格式或数量不符合发布约定")
    return tuple(rows)


def unique_tokens(value, pattern, name, limit):
    items = tuple(value.split(",")) if value else ()
    if (len(set(items)) != len(items) or len(items) > limit
            or not all(re.fullmatch(pattern, token) for token in items)):
        raise ValueError(f"{name} 的条目重复、过长或不符合格式")
    return items


def labels(fields, key, limit=64):
    key_pattern = r"[a-z0-9_.-]{1,64}" if key == "actions" else r"[a-z0-9_-]{1,48}"
    items = unique_tokens(fields.get(key), key_pattern + r"\|[^|,]+", fields["id"] + " " + key, limit)
    result = dict(item.split("|") for item in items)
    if len(result) != len(items) or any(not s.strip() or len(s.encode()) > 160 for s in result.values()):
        raise ValueError(f"{fields['id']} 的 {key} 键重复、标签为空或过长")
    return result


def parse(path, registry, permissions):
    if path.is_symlink() or not path.resolve().is_relative_to(SOURCE.resolve()):
        raise ValueError(f"脚本必须直接来自发布目录 {path}")
    raw = path.read_bytes()
    data = raw.decode("utf-8").replace("\r\n", "\n")
    header, _, body = data.partition("\n\n")
    meta = re.findall(r"^-- (\w+)=(.+)$", header, re.M)
    fields = dict(meta)
    identifier = fields.get("id", "")
    name = fields.get("name", "")
    if (not body.strip() or len(meta) != len(fields) or len(meta) != len(header.splitlines())
            or fields.get("default") != "0" or not KEY.fullmatch(identifier)
            or not re.fullmatch(r"\d+\.\d+\.\d+", fields.get("version", ""))
            or not name.startswith(path.parent.name + " ") or not re.fullmatch(r"[a-zA-Z0-9]+", path.parent.name)
            or identifier != path.parent.name.lower() + "." + path.stem or identifier not in registry):
        raise ValueError(f"检查插件 ID、名称、版本、默认状态和路径 {path}")
    category, reference = registry[identifier]
    for key, length in {"description": 1024, "usage": 4096, "category": 160}.items():
        if not fields.get(key, "").strip() or len(fields[key].encode()) > length:
            raise ValueError(f"{identifier} 缺少 {key} 或内容过长")
    if (fields["category"] != category or not reference.strip()
            or len(fields.get("tags", "").encode()) > 1024 or len(fields.get("imports", "").encode()) > 16384):
        raise ValueError(f"{identifier} 的分类、参考信息或字段长度不符合规范")

    # 发行物使用和客户端相同的声明。脚本注释、示例命令和函数名称不参与推断。
    pattern = r"[a-z0-9_.-]{1,64}"
    requested = unique_tokens(fields.get("permissions"), pattern, identifier + " permissions", 64)
    required = unique_tokens(fields.get("required"), pattern, identifier + " required", 64)
    if not set(required).issubset(requested) or not set(requested).issubset(permissions):
        raise ValueError(f"{identifier} 的权限声明不一致，或缺少客户端授权说明")
    details = tuple((key, "必需" if key in required else "按功能", permissions[key]) for key in requested)
    actions = labels(fields, "actions")
    texts = labels(fields, "texts")
    groups = labels(fields, "groups", 128)
    needs = labels(fields, "needs", 128)
    options = read_options(data, identifier)
    preview = "、".join(dict.fromkeys(row[0] for row in options))
    if preview != fields.get("parameters", "") or len(preview.encode()) > 4096:
        raise ValueError(f"{identifier} 启用前显示的参数与实际选项不一致，预期 -- parameters={preview}")
    keys = {row[3] for row in options}
    if (actions and "game.bind" not in requested or not set(groups).issubset(keys)
            or not set(needs).issubset(keys) or not set(needs.values()).issubset(requested)):
        raise ValueError(f"{identifier} 的按键、参数分组或授权条件不一致")
    conflicts = unique_tokens(fields.get("conflicts"), KEY, identifier + " conflicts", 32)
    imports = unique_tokens(fields.get("imports"), pattern + r"\|[a-z0-9_-]{1,48}\|[a-z0-9_-]{1,48}",
                            identifier + " imports", 128)
    mapping = tuple(tuple(entry.split("|")) for entry in imports)
    if (set(old for old, _, _ in mapping) != set(conflicts)
            or len({(old, source) for old, source, _ in mapping}) != len(mapping)
            or len({(old, target) for old, _, target in mapping}) != len(mapping)
            or not all(target in keys for _, _, target in mapping)):
        raise ValueError(f"{identifier} 的旧版参数映射重复或缺少对应选项")
    # 简单脚本还在说明里展示文本默认值。调色表、临时跟随指令等没有单一字符串默认值。
    line = re.search(r'^local defaults = \{(.+)\}$', body, re.M)
    defaults = dict(re.findall(r'([a-z0-9_-]+) = "([^"]*)"', line[1])) if line else {}
    return Plugin(identifier, name, fields["version"], category, reference, raw, fields["description"],
                  fields["usage"], options, details, tuple(actions.items()), tuple(texts.items()),
                  defaults, groups, needs, conflicts, mapping, fields.get("tags", ""))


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
    retired = [old for p in records for old in p.conflicts]
    commands = [key for p in records for key, _ in p.actions]
    if set(retired) & ids or len(retired) != len(set(retired)) or len(commands) != len(set(commands)):
        raise ValueError("插件 ID、动作或整合前的 ID 存在冲突")
    return records


def code(text):
    return BACKTICK + text + BACKTICK


def release(build_id, name):
    return f"{REPO}/releases/download/{build_id}/{name}"


def migration_steps():
    return [
        "1. 先在旧版里禁用要替换的脚本，记下按键和自己调整过的参数。" + BACKUP,
        "2. 同一个 ID 只保留一份脚本。下表中的旧 ID 已并入新插件，升级后请移出旧脚本，避免两份功能同时运行。"
        "客户端会提示重叠，不能替你判断哪些旧功能需要保留。",
        "3. 安装新插件后在「设置 → TeeWeave」刷新，找到新插件并启用。逐项检查权限，安装包不授予任何权限。",
        "4. 在「权限与数据」查看旧版。明确选中并确认后才会导入兼容参数。"
        "同 ID 升级时，按键绑定和私人数据各自选择。不同 ID 之间只导入列出的兼容参数，不导入按键、私人数据和权限。",
        "5. 回到「使用与设置」核对各组开关，手动打开需要的子功能。已停用的旧插件不要同时开启。"
        "以前在 F1 写的绑定可能仍在原版设置里，确认后再决定是否保留。",
    ]


def migration(records, build_id):
    rows = ["# 旧版插件迁移清单", "", "适用于构建 " + code(build_id) + "。", "", *migration_steps(),
            "", "## 旧插件去向", "", "表中只列出 ID 变化的插件。保留原 ID 的插件可直接搜索原名称或 ID。",
            "", "| 旧 ID | 新插件 | 新 ID | 兼容参数数 |", "| --- | --- | --- | --- |"]
    for p in records:
        for old in p.conflicts:
            count = sum(o == old for o, _, _ in p.imports)
            rows.append(f"| {code(old)} | {p.name} | {code(p.identifier)} | {count} |")
    if any("qm.regex" in p.conflicts for p in records):
        rows += ["", "## Qm 聊天过滤", "",
                 "原有屏蔽词可按同 ID 的私人数据单独迁移。旧 " + code("qm.regex") +
                 " 的正则表达式属于另一个插件的私人数据，不会导入。请保留旧文件和存储，"
                 "在新版「过滤表达式」手动重新填写，点「应用」后打开正则表达式开关。"]
    rows += ["", "每项旧参数的新键名见新插件的独立说明。原授权不会迁移，重新检查时只勾选要使用的能力。", ""]
    return "\n".join(rows).encode("utf-8")


def text_default(p, key):
    if key not in p.text_defaults:
        return "按使用说明操作"
    value = p.text_defaults[key]
    return "默认值为 " + value if value else "默认留空"


def text_action(p):
    if p.identifier == "qm.follow":
        return "填完整昵称或本服玩家编号后点「跟随」。在空白输入框右侧点「停止」或禁用插件可取消跟随。"
    return "填写后点该行「应用」。清空后再点「应用」可还原该项。"


def guide(p, build_id):
    rows = [f"# {p.name}", "", p.summary, "", p.usage, "",
            f"{p.category} · 脚本版本 {p.version} · 配套 Windows 构建 {code(build_id)}", "",
            f"[下载独立包]({release(build_id, p.archive)})", "",
            "## 安装与启用", "",
            "1. 如果已装旧版，先禁用它。" + BACKUP,
            f"2. 将压缩包里的 {code('TeeWeave')} 文件夹解压到 {code('TeeWeave.exe')} 所在目录。"
            f"脚本相对路径应为 {code(p.filename)}，保留文件名和扩展名。",
            f"3. 打开「设置 → TeeWeave」并刷新。按 Ctrl+F 搜索 {code(p.identifier)} 或「{p.name}」。"
            "若启用了自定义管理页，可切回「内置管理」。",
            "4. 点「启用」。若弹出授权窗口，阅读每项能力和风险，确认后再启用。"
            "可选能力能留空，之后可在「权限与数据」里调整。",
            "5. 打开「使用与设置」，按上面的说明试用。"]
    if p.actions:
        rows += ["", "## 按键绑定", "",
                 "在「使用与设置 → 按键绑定」找到需要的动作，点右侧「点击绑定」，再按空闲键。每个动作选不同的键，回到游戏中操作。"
                 "如果提示需要权限，到「权限与数据」确认已允许接收绑定动作。", "",
                 "已经通过控制台绑定的玩家可按下表核对动作名。使用界面绑定后无需再执行命令。", "",
                 "| 动作 | 控制台动作名 |", "| --- | --- |"]
        rows.extend(f"| {label} | {code('+tw_action ' + key)} |" for key, label in p.actions)
        rows += ["", "仅在 F8 未绑定时，才可用 F1 手动绑定第一个动作。示例命令为 "
                 + code('bind f8 "+tw_action ' + p.actions[0][0] + '"') + "。"
                 "要移除这个手工绑定，先确认 F8 仍用于该动作，再输入 " + code("unbind f8") + "。"]
    if p.texts:
        rows += ["", "## 输入内容", "", text_action(p),
                 "避免输入密码、密钥或其他私密信息。需要在 F1 操作时，下列命令里的「内容」换成实际文本。"
                 "在命令中使用单个减号可恢复默认值或取消跟随。", ""]
        for key, label in p.texts:
            rows.append(f"- {label}，{text_default(p, key)}。{code(f'tw_text {p.identifier} {key} 内容')}")
    rows += ["", "## 权限", ""]
    if p.permissions:
        rows.extend(f"- {mode} {code(key)}。{summary}" for key, mode, summary in p.permissions)
    else:
        rows.append("无需额外授权，脚本仍可使用公开游戏数据、绘制和自己的私有存储。")
    if p.options:
        rows += ["", "## 可调参数", "", "在「使用与设置」中调整。参数自动保存，「恢复默认参数」会重置这些选项。",
                 "", "| 分组 | 选项 | 默认值 | 可选范围 | 键 | 另需授权 |", "| --- | --- | --- | --- | --- | --- |"]
        group = ""
        for label, default, values, key in p.options:
            group = p.groups.get(key, group)
            perm = code(p.needs[key]) if key in p.needs else ""
            rows.append(f"| {group} | {label} | {default} | {values} | {code(key)} | {perm} |")
    if p.imports:
        rows += ["", "## 从旧插件迁移", "", *migration_steps(), "",
                 "| 旧插件 | 旧参数 | 新参数 |", "| --- | --- | --- |"]
        rows.extend(f"| {code(old)} | {code(source)} | {code(target)} |" for old, source, target in p.imports)
    if p.identifier == "qm.word-filter":
        rows += ["", "## 正则表达式", "",
                 r"支持中文、.、^、$、分组、|、*、+、?、字符类、\d、\w、\s 和对应的大写反集。最多 96 个字符和 12 层括号。"
                 "不支持反向引用、断言或大括号计数。无效新表达式保留原规则，空表达式不筛选。",
                 "", "旧词表按同 ID 的私人数据单独迁移。原 " + code("qm.regex") +
                 " 只能选择导入处理方式和大小写设置，表达式需保留旧文件并手动重新填写。"]
    if p.identifier == "qm.practice":
        rows += ["", "## 提供给其他插件的接口", "",
                 "使用方声明 " + code("-- requires=qm.practice") + "。默认不公开，需玩家打开「公开练习状态和手动存点通知」。",
                 "- " + code('weave.call("qm.practice.status")') + " 返回 -1 表示未公开，0 表示未练习，1 表示练习中。",
                 "- " + code('weave.on("qm.practice.saved", function(slot) print(slot) end)') +
                 " 只接收打开公开开关之后手动存点成功的槽号 1 到 4。不提供坐标、轨迹或控制权限。"]
    rows += ["", "## 停用或移除", "",
             "在插件页点「禁用」。已发送的消息和已经发生的服务器操作无法撤回。禁用会保留当前版本的授权，"
             "要撤销时在「权限与数据」中管理。退出客户端后，移出对应脚本即可卸载，私有存储会保留。",
             "", f"如需打开内置管理页，可在 F1 输入 {code('tw_settings original')}。"
             f"重新扫描用 {code('tw_scan')}，停用用 {code('tw_disable ' + p.identifier)}。",
             "", f"参考 {p.brand} 的功能线索 {code(p.reference)}。本插件按 TeeWeave 接口独立实现，实际行为以此页为准。",
             "", "脚本 SHA-256 为 " + code(p.digest) + "。", ""]
    return "\n".join(rows).encode("utf-8")


def card(p, target, image_path):
    e = html.escape
    required = sum(mode == "必需" for _, mode, _ in p.permissions)
    auth = " ".join(key for key, _, _ in p.permissions)
    badge = f"{required} 必需 · {len(p.permissions) - required} 可选" if required else f"{len(p.permissions)} 项可选"
    request = f'<span class="ask">{badge}</span>' if auth else '<span class="free">无额外权限</span>'
    tag = "yes " + auth if auth else "no"
    sections = [
        f'<details data-brand="{e(p.brand)}" data-kind="{e(p.category)}" data-perm="{e(tag)}" '
        f'data-tags="{e(p.tags)}" data-id="{e(p.identifier)}">',
        f'<summary class="row"><span><strong>{e(p.name)}</strong><small>{e(p.identifier)}</small></span>'
        f'<span class="kind">{e(p.category)}</span><span class="desc">{e(p.summary)}</span>{request}</summary>',
        '<div class="more"><div class="actions">',
        f'<span>v{p.version} · {len(p.options)} 项参数 · {len(p.actions)} 个按键动作</span>',
    ]
    if target:
        sections.append(f'<a download href="{e(target)}">下载独立包 ↓</a>')
    sections += ["</div>", f"<p>{e(p.usage)}</p>"]
    if image_path:
        sections.append(f'<img class="preview" loading="lazy" alt="{e(p.name)} 效果图" src="{e(image_path)}">')
    if p.conflicts:
        previous = "、".join(f"<code>{e(old)}</code>" for old in p.conflicts)
        sections += ['<div class="upgrade">', f"已整合旧插件 {previous}。请先停用旧脚本，在「权限与数据」中按需选择兼容参数。"
                     "新开关需自行开启，跨 ID 不迁移权限、按键和私人数据。", "</div>"]
    if p.actions:
        sections += ["<h3>按键绑定</h3>", "<p>启用后在「使用与设置」里为所需动作分别绑定空闲键，回到游戏中使用。"
                     "右侧是供原版绑定核对的动作名。</p>"]
        for key, name in p.actions:
            sections.append(f'<div class="binding"><span>{e(name)}</span><code>+tw_action {e(key)}</code></div>')
    if p.texts:
        sections += ["<h3>输入内容</h3>", f"<p>{e(text_action(p))}</p>"]
        for key, name in p.texts:
            sections.append(f'<div class="binding"><span>{e(name)} · {e(text_default(p, key))}</span><code>{e(key)}</code></div>')
    if p.permissions:
        sections.append("<h3>授权说明</h3><ul>")
        for key, mode, note in p.permissions:
            sections.append(f"<li>{e(mode)} <code>{e(key)}</code> {e(note)}</li>")
        sections.append("</ul>")
    if p.options:
        sections.append("<h3>可调参数</h3><table><thead><tr><th>选项</th><th>默认值</th><th>范围</th></tr></thead><tbody>")
        for title, default, limits, key in p.options:
            if key in p.groups:
                sections.append(f'<tr><th class="group" colspan="3">{e(p.groups[key])}</th></tr>')
            needed = f"<small>需 {e(p.needs[key])}</small>" if key in p.needs else ""
            sections.append(f"<tr><td>{e(title)}<small>{e(key)}</small>{needed}</td><td>{e(default)}</td><td>{e(limits)}</td></tr>")
        sections.append("</tbody></table>")
    sections.append(f"<p>参考配置 <code>{e(p.reference)}</code></p></div></details>")
    return "\n".join(sections)


def index(items, build_id, mode, previews, optional=()):
    def options(values):
        return "".join("<option>" + html.escape(k) + "</option>" for k in sorted(set(values)))

    def download(name):
        if mode == "public":
            return release(build_id, name)
        if mode == "offline":
            return name if name == BUNDLE else "single/" + name
        return ""

    def preview(item):
        path = "previews/" + item.identifier + ".png"
        return path if path in previews else ""

    extra_links = ""
    if optional:
        extra_links = '<details class="help optional"><summary>可选脚本和原生源码示例（总包外）</summary><ol>'
        for title, filename, note in optional:
            url = release(build_id, filename) if mode == "public" else "optional/" + filename
            extra_links += f'<li><a download href="{html.escape(url)}">{html.escape(title)}</a> · {html.escape(note)}</li>'
        extra_links += "</ol></details>"
    data = {
        "EXTRAS": extra_links,
        "BUILD": build_id,
        "MODE": "插件仓库" if mode == "public" else "离线目录",
        "COUNT": str(len(items)),
        "BRANDS": str(len({p.brand for p in items})),
        "ALL": f'<a class="pack" download href="{download(BUNDLE)}">下载总包 <b>↓</b></a>' if download(BUNDLE) else "",
        "SOURCE": options(p.brand for p in items),
        "CATS": options(p.category for p in items),
        "PERMS": options(key for p in items for key, _, _ in p.permissions),
        "CARDS": "\n".join(card(p, download(p.archive), preview(p)) for p in items),
    }
    template = Path(__file__).with_name("collection.html").read_text(encoding="utf-8")
    return re.sub(r"@([A-Z]+)@", lambda m: data[m[1]], template).encode("utf-8")


def sheet(records):
    buf = io.StringIO(newline="")
    out = csv.writer(buf)
    out.writerow(["ID", "名称", "版本", "分类", "配置线索", "简介", "操作", "必要授权", "按功能授权", "参数数",
                  "压缩包", "脚本 SHA-256", "按键动作", "文本设置", "已整合的旧 ID", "兼容参数数"])
    for p in records:
        out.writerow([p.identifier, p.name, p.version, p.category, p.reference, p.summary, p.usage,
                      " ".join(k for k, m, _ in p.permissions if m == "必需"),
                      " ".join(k for k, m, _ in p.permissions if m != "必需"), len(p.options), p.archive, p.digest,
                      "、".join(key + " " + label for key, label in p.actions),
                      "、".join(key + " " + label for key, label in p.texts),
                      " ".join(p.conflicts), len(p.imports)])
    return buf.getvalue().encode("utf-8-sig")


def readme(items, build_id, supplements, public=False, previews=None):
    intro = [f"配套 Windows 构建 {code(build_id)}。共 {len(items)} 个独立 Luau 插件。首次安装默认关闭。"
             "这里只提供插件和使用说明，不包含客户端。",
             "", "## 安装", ""]
    if public:
        intro[0:0] = ["# TeeWeave Mods", "",
                     "[全部玩家插件](#插件与下载) · [可选示例](#可选插件和开发示例) · "
                     "[客户端源码](https://github.com/wxj881027/TeeWeave) · "
                     "[中文入门](https://wxj881027.github.io/TeeWeave-Docs/)", ""]
        intro += [f"1. [下载总包]({release(build_id, BUNDLE)})，或在下方直接下载一个独立包。"
                  "也可从 mods 文件夹只取所需的 .luau 文件。"]
    else:
        intro[0:0] = ["# TeeWeave 插件安装说明", ""]
        intro += ["1. 双击 index.html 搜索插件。从 single 文件夹里选独立包，或选 TeeWeave-Plugins.zip 总包。"]
    intro += [
        "2. 老用户请先阅读[迁移清单](migration.md)。" + BACKUP,
        "3. 将压缩包内的 TeeWeave 文件夹解压到 " + code("TeeWeave.exe") + " 所在目录。"
        "例如安装双击复读后，应能看到 " + code("TeeWeave/mods/qm.repeat.luau") + "。同一个 ID 只保留一份。",
        "4. 打开「设置 → TeeWeave」，点「刷新」。按 Ctrl+F 搜索名称、原配置或 ID。点「启用」并核对授权窗口。"
        "不需要的可选权限可以留空。已安装自定义管理页时可切回「内置管理」。",
        "5. 在「使用与设置」调整参数、绑定按键或填写内容。以 Qm 双击复读为例，授予绑定和公开聊天权限，"
        "给「双击复读」指定空闲键。收到可复读的公开消息后，在一秒内按下、松开、再按下。长按不会复读。",
        "6. 建议先在本地服逐个试用。已发送的聊天、换服和服务器操作无法撤回。练习时服务器时间仍在流逝，"
        "必要时可在 F1 输入 " + code("tw_practice_exit") + " 强制退出本地练习。", "",
        "## 更新与移除", "",
        "启用新版前请检查[迁移清单](migration.md)，停用被整合的旧插件，避免重复执行。"
        "兼容参数只在确认后导入，按键绑定和私人数据只允许同 ID 单独选择。新版本的权限需要重新确认。",
        "", "在「权限与数据」管理或撤销授权。禁用会停止运行。要卸载时，先退出客户端，再移走对应脚本。移出脚本不会清空旧存储。",
        "", "## 关于来源", "",
        "名称前缀表示参考客户端。这里的脚本通过 TeeWeave 接口独立实现，功能、参数与原项目可能不同。"
        "脚本可以读取公开游戏数据和自己的私有存储。公开聊天、操作角色、修改镜头等额外能力请按需授权。", ""]
    if public:
        if previews and "previews/qm.repeat.png" in previews:
            intro += ["## 在客户端里使用", "",
                      "下图是开发客户端中已完成 F8 绑定的双击复读。左侧搜索和筛选，右侧查看说明、调整参数或撤销权限。"
                      "测试目录中还安装了验证用插件，列表总数与玩家总包不同。", "",
                      "![双击复读的使用说明、按键和参数](previews/qm.repeat.png)", ""]
        intro += ["## 插件与下载", "", "下载本仓库后双击 index.html 可离线检索。"
                  "点击表中的名称查看用法、参数和权限，也可打开 [CSV 清单](catalog.csv)。", "",
                  "| 插件 | 分类 | 功能 | 单独安装 |", "| --- | --- | --- | --- |"]
        for p in items:
            name = f"[{p.name}](plugin-guides/{p.identifier}.md)"
            desc = p.summary.replace("|", r"\|")
            intro.append(f"| {name} | {p.category} | {desc} | [ZIP]({release(build_id, p.archive)}) |")
        intro += ["", *supplements]
    else:
        intro += ["## 可选插件和开发示例", "",
                  "optional/ 下另有插件中心、分身小窗、公开聊天气泡、星屑拖尾、掉水计数服务和 HUD、练习存点星芒。"
                  "总包为 " + code(SUPPLEMENT) + "，也可按 ID 取单个 ZIP。依赖和用法见各包内的 plugin-guides/。"
                  "两份以 -source.zip 结尾的原生示例需要使用 SDK 另行编译。", ""]
    return "\n".join(intro).encode("utf-8")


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


def read_previews(folder, items):
    # 只接受明确指定、以发布 ID 命名的演示图，不递归收集目录里的其他素材。
    previews = {}
    if folder is None:
        return previews
    if not folder.is_dir():
        raise ValueError("演示图目录不存在")
    for p in items:
        path = folder / (p.identifier + ".png")
        if not path.exists():
            continue
        if not path.is_file() or path.is_symlink() or path.stat().st_size > 8 * 1024 * 1024:
            raise ValueError(f"演示图必须是 8 MiB 以内的 PNG 文件 {path.name}")
        data = path.read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB\x60\x82"):
            raise ValueError(f"演示图格式错误 {path.name}")
        previews["previews/" + path.name] = data
    return previews


def publish_files(base, files):
    for name, payload in files.items():
        path = base / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as target:
            target.write(payload)


SUPPLEMENT = "TeeWeave-Examples.zip"
EXTRA_SCRIPTS = (
    "plugins/mod_center.luau", "plugins/practice_feedback.luau", "examples/bubbles.luau",
    "examples/comet.luau", "examples/mini_view.luau", "examples/freeze_stats.luau", "examples/freeze_hud.luau",
)
NATIVE_SOURCES = {
    "native-example": ("计数器和 Luau 调用示例", "TwCounter", ["plugin.cpp", "use_counter.luau"]),
    "map-example": ("分块地图渲染器", "tw_map_example", ["tiles.cpp"]),
}


def reviewed_file(root, relative):
    path = root / relative
    if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(root.resolve()):
        raise ValueError(f"缺少公开文件或路径不符合预期 {relative}")
    return path.read_bytes()


def optional_scripts(build_id):
    # 使用和 Windows 便携包一致的文件名与内容，避免重复安装同一 ID 或重置其设置。
    for path in EXTRA_SCRIPTS:
        text = reviewed_file(TW, path).decode("utf-8-sig").replace("\r\n", "\n")
        if path.startswith("examples/"):
            text = "-- default=0\n" + text
        fields = dict(re.findall(r"^-- (\w+)=(.+)$", text.split("\n\n", 1)[0], re.M))
        if fields.get("default") != "0" or len(re.findall(r"^-- default=", text, re.M)) != 1:
            raise ValueError(f"示例默认开关不正确 {path}")
        key = fields["id"]
        archive = f"TeeWeave-{key}-{fields['version']}.zip"
        guide = [f"# {fields['name']}", "", fields["description"], "", fields["usage"], "",
                 f"配套 Windows 构建 {code(build_id)}。将包里的 TeeWeave 文件夹解压到 TeeWeave.exe 所在目录，"
                 f"保留文件名 {code(Path(path).name)}。如已预装同名脚本，不需要重复安装。", "",
                 f"点「设置 → TeeWeave → 刷新」，搜索 {code(key)}，点「启用」。"
                 "参数在「使用与设置」调整，停用时点「禁用」。", ""]
        if fields.get("requires"):
            guide += [f"需另行安装并启用 {code(fields['requires'])}。依赖未就绪时本插件不会运行。", ""]
        if fields.get("parameters"):
            guide += ["可调项目包括" + fields["parameters"] + "。", ""]
        if key == "mod.center":
            guide += ["授权 ui.manager 后，插件可访问已安装插件及其公开参数，并响应点击调整参数和开关。"
                      "请核对来源后再同意。按 F1 输入 " + code("tw_settings original") + " 可以切回内置管理。", ""]
        elif fields.get("permissions"):
            raise ValueError(f"应补充示例权限说明 {key}")
        guide += [f"脚本 SHA-256 为 {code(sha256(text.encode()).hexdigest())}。", ""]
        yield fields, archive, {"mods/" + Path(path).name: text.encode(),
                                 f"plugin-guides/{key}.md": "\n".join(guide).encode()}


def native_source(folder, target, files, build_id):
    # 单独提供原生示例源码，不将可执行文件混入玩家脚本包。
    data = {name: reviewed_file(TW / folder, name) for name in ["CMakeLists.txt", "manifest.ini", *files]}
    usage = ["# " + NATIVE_SOURCES[folder][0], "",
             f"此示例用于 TeeWeave Windows x64 {code(build_id)}。需要该客户端的完整 SDK、MSVC 和 CMake。"
             f"将此文件夹放入 SDK 根目录，与 include 同层，在 SDK 根目录运行下面的命令。", "",
             "```bat", f"cmake-windows.cmd -S {folder} -B build-{folder} -A x64",
             f"cmake-windows.cmd --build build-{folder} --config Release", "```", "",
             f"从 {code('build-' + folder + '/Release/')} 取 {code(target + '.dll')} 和 manifest.ini。"
             f"放入客户端下的 {code('TeeWeave/mods/' + folder + '/')}，在设置页刷新。", "",
             "原生 DLL 拥有进程权限。核对来源、风险及 DLL 摘要后自行决定是否信任并启用。"
             "仅停用无法撤回已执行的操作。", ""]
    if folder == "native-example":
        usage += ["再把 use_counter.luau 单独放入 TeeWeave/mods/。它依赖 counter，"
                  "会在会话重置时调用计数服务，并核对事件返回值。", ""]
    else:
        usage += ["在「依赖与替换」选择 tw.tiles 接管地图绘制，切回原版可恢复。"
                  "这是演示用的简化地图渲染器，不保证完整还原地图美术或提高帧率。", ""]
    data["README.md"] = "\n".join(usage).encode()
    data["license.txt"] = reviewed_file(ROOT, "license.txt")
    return data


def extras(dest, records, build_id):
    folder = dest / "optional"
    folder.mkdir()
    ids = {p.identifier for p in records}
    samples = {}
    links = [("全部可选脚本", SUPPLEMENT, "七个默认关闭的选装示例。已预装的同名脚本不用重复安装。")]
    listing = ["## 可选插件和开发示例", "",
               "玩家总包只含上面的玩法、工具和世界特效。"
               "以下 7 个选装脚本可[整包下载](" + release(build_id, SUPPLEMENT) + ")，也可单独安装。"
               "已预装的同名脚本无需重复安装。", "",
               "| 插件 | 用途 | 另需启用 | 独立包 |", "| --- | --- | --- | --- |"]
    for fields, archive, source in optional_scripts(build_id):
        key = fields["id"]
        if not KEY.fullmatch(key) or key in ids or samples.keys() & source.keys():
            raise ValueError(f"示例路径或 ID 有冲突 {key}")
        ids.add(key)
        label = f"[{fields['name']}](optional/plugin-guides/{key}.md)"
        listing.append(f"| {label} | {fields['description']} | {fields.get('requires', '无')} | [ZIP]({release(build_id, archive)}) |")
        notice = " 另需启用 " + fields["requires"] if fields.get("requires") else ""
        links.append((fields["name"], archive, fields["description"] + notice))
        samples.update(source)
        write_and_verify(folder / archive, {"TeeWeave/" + k: v for k, v in source.items()})
    write_and_verify(folder / SUPPLEMENT, {"TeeWeave/" + k: v for k, v in samples.items()})
    public = {"optional/" + k: v for k, v in samples.items()}
    listing += ["", "### 原生开发示例", "", "这两个源码包需要自行编译，均不随脚本包安装。DLL 拥有进程权限。", ""]
    for name, (label, target, files) in NATIVE_SOURCES.items():
        native = native_source(name, target, files, build_id)
        archive = f"TeeWeave-{name}-source.zip"
        links.append((label + "源码", archive, "用配套 SDK 编译，DLL 需单独信任并拥有进程权限。"))
        write_and_verify(folder / archive, {name + "/" + k: v for k, v in native.items()})
        public.update({"native/" + name + "/" + k: v for k, v in native.items()})
        listing += [f"- [{label}](native/{name}/README.md) · [源码包]({release(build_id, archive)})"]
    listing.append("")
    return public, listing, links


def player_bundle(records, build_id, previews, singles=None):
    payload = {}
    for p in records:
        files = {p.filename: p.source, f"TeeWeave/plugin-guides/{p.identifier}.md": guide(p, build_id)}
        if singles:
            write_and_verify(singles / p.archive, files)
        payload.update(files)
    offline = {"catalog.csv": sheet(records), "migration.md": migration(records, build_id), **previews}
    for key, data in offline.items():
        payload["TeeWeave/plugin-guides/" + key] = data
    payload["TeeWeave/plugin-guides/index.html"] = index(records, build_id, "installed", previews)
    return payload, offline


def package(build, dest, repo=None, requested_id=None, preview_dir=None):
    build_id = (build / "teeweave/generated/build-id.txt").read_text(encoding="utf-8").strip()
    if (not re.fullmatch(r"tw-[0-9a-f]{24}", build_id) or (requested_id and requested_id != build_id)
            or build_id.encode() not in (build / "TeeWeave.exe").read_bytes()):
        raise ValueError("客户端和构建标识不匹配，请先构建当前 Windows 客户端")
    if repo is not None and (dest.is_relative_to(repo) or repo.is_relative_to(dest)):
        raise ValueError("公开仓库目录和安装包目录须相互独立")
    if dest.exists() or repo is not None and repo.exists():
        raise ValueError("为避免覆盖本地文件，请指定未使用的输出目录")
    records = collect()
    previews = read_previews(preview_dir, records)
    single = dest / "single"
    single.mkdir(parents=True)
    payload, offline = player_bundle(records, build_id, previews, single)

    extra_files, supplements, links = extras(dest, records, build_id)
    # 公开仓库只输出逐项列出的脚本、示例源码和文档。安装包由单独的 Release 分发。
    if repo is not None:
        repo.mkdir(parents=True)
        public = {key.removeprefix("TeeWeave/"): payload[key] for p in records
                  for key in (p.filename, f"TeeWeave/plugin-guides/{p.identifier}.md")}
        public.update({"README.md": readme(records, build_id, supplements, True, previews),
                       "index.html": index(records, build_id, "public", previews, links)})
        publish_files(repo, {**public, **offline, **extra_files})

    write_and_verify(dest / BUNDLE, payload)
    publish_files(dest, {**offline, "安装说明.md": readme(records, build_id, supplements),
                         "index.html": index(records, build_id, "offline", previews, links)})
    # GitHub Release 的所有 ZIP 都在同一级，另附可直接校验下载文件的清单。
    assets = sorted(dest.rglob("*.zip"), key=lambda p: p.name)
    if len({p.name.casefold() for p in assets}) != len(assets):
        raise ValueError("Release 文件重名")
    release_sums = "".join(f"{sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in assets)
    (dest / "SHA256SUMS-release.txt").write_text(release_sums, encoding="utf-8", newline="\n")
    checksums = "".join(f"{sha256(p.read_bytes()).hexdigest()}  {p.relative_to(dest).as_posix()}\n"
                        for p in sorted(dest.rglob("*")) if p.is_file())
    (dest / "SHA256SUMS.txt").write_text(checksums, encoding="utf-8", newline="\n")
    print(build_id, len(records), "independent archives + aggregate", Counter(p.brand for p in records))
    print(sum(len(p.options) for p in records), "adjustable options", sum(len(p.imports) for p in records),
          "legacy options", len(previews), "previews")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, default=ROOT / "build")
    parser.add_argument("--output", type=Path, required=True, help="新建独立包、总包和离线说明目录")
    parser.add_argument("--repo", type=Path, help="另生成可直接放进 TeeWeave-Mods 仓库的公开目录")
    parser.add_argument("--build-id", help="可选的期望构建标识，和本地客户端、Release 标签一致")
    parser.add_argument("--previews", type=Path, help="可选的已审查公开演示图目录，文件名为插件 ID.png")
    args = parser.parse_args()
    package(args.build.resolve(), args.output.resolve(), args.repo.resolve() if args.repo else None,
            args.build_id, args.previews)
