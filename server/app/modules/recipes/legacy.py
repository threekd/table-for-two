"""Convert legacy presentation extensions without changing the archived bytes."""

import re
from pathlib import Path

import yaml
from pydantic import BaseModel

from app.modules.recipes.parser import Issue, parse


class History(BaseModel):
    version: str | None
    date_text: str | None
    kind: str | None
    raw: str


class MetadataLoader(yaml.BaseLoader):
    # Preserve date-like values as strings. Reject aliases and ambiguous keys.
    depth = 0

    def compose_node(self, parent, index):
        if self.depth >= 64:
            raise ValueError("元数据嵌套过深")
        if self.check_event(yaml.AliasEvent):
            raise ValueError("元数据不支持 YAML 引用")
        self.depth += 1
        try:
            return super().compose_node(parent, index)
        finally:
            self.depth -= 1

    def construct_mapping(self, node, deep=False):
        mapping = super().construct_mapping(node, deep)
        if len(mapping) != len(node.value):
            raise ValueError("元数据有重复字段")
        return mapping


def frontmatter(lines):
    if not lines or lines[0].rstrip() != "---":
        return {}, lines
    end = next((i for i, s in enumerate(lines[1:], 1) if s.rstrip() == "---"), None)
    if end is None:
        raise ValueError("请用 --- 结束文件开头的元数据")
    raw = "\n".join(lines[1:end])
    try:
        meta = yaml.load(raw, Loader=MetadataLoader)
    except (yaml.YAMLError, RecursionError) as e:
        raise ValueError("无法读取 YAML，请检查缩进和标点") from e
    if not isinstance(meta, dict) or any(
        not isinstance(meta.get(k, ""), str) for k in ("title", "permalink")
    ):
        raise ValueError("请检查元数据、菜名和永久链接格式")
    tags = meta.get("tags", [])
    if isinstance(tags, str):
        tags = [tags]
    if not isinstance(tags, list) or any(
        not isinstance(t, str) or len(t) > 100 for t in tags
    ):
        raise ValueError("标签应为文字列表，单个标签最多 100 字")
    return meta, lines[end + 1 :]


def tag_names(meta):
    tags = meta.get("tags", [])
    return [t.strip() for t in ([tags] if isinstance(tags, str) else tags) if t.strip()]


def notes(lines):
    for block in re.split(r"(?m)(?=^[-*+] +)", "\n".join(lines)):
        if not block.strip():
            continue
        version = re.match(r"[-*+] +([^\n]+)", block)
        attrs = dict(re.findall(r"(?:^|\s)(time|type)=([^\s]+)", block))
        yield History(
            version=version[1].strip() if version else None,
            date_text=attrs.get("time"),
            kind=attrs.get("type"),
            raw=block.strip("\n"),
        )


def convert(lines):
    body = []
    history = []
    section = ""
    timeline = None
    card = False
    fenced = None
    for line in lines:
        stripped = line.strip()
        if timeline is not None:
            if stripped == ":::":
                history.extend(notes(timeline))
                timeline = None
            else:
                timeline.append(line)
            continue
        if fenced:
            body.append(line)
            if stripped.startswith(fenced):
                fenced = None
            continue
        if stripped.startswith(("~~~", "```")):
            fenced = stripped[:3]
        heading = re.match(r"^#{2,6}\s+(.+)", line)
        if heading:
            section = heading[1].strip().rstrip("：:")
            if section == "历史记录":
                continue
        if stripped == "::: timeline":
            timeline = []
            continue
        if section == "历史记录" and stripped:
            history.extend(notes([line]))
            continue
        if section in ("参考资料", "来源", "参考链接", "视频", "参考来源"):
            if stripped.startswith("::: card"):
                card = True
                continue
            if card and stripped == ":::":
                card = False
                continue
            video = re.fullmatch(r"@\[bilibili\]\((BV\w+)\)", stripped)
            if video:
                line = f"- [B 站视频](https://www.bilibili.com/video/{video[1]})"
        if section in ("小贴士", "专业贴士", "提示", "贴士") and stripped.startswith(
            "💡"
        ):
            line = "- " + stripped[1:].strip()
        body.append(line)
    if timeline is not None or card:
        raise ValueError("请用 ::: 结束时间线或卡片")
    return body, history


def prepare(filename, data, rename=None):
    try:
        text = data.decode("utf-8-sig")
    except UnicodeError as e:
        raise ValueError("请将文件另存为 UTF-8") from e
    if "\x00" in text or not text.strip():
        raise ValueError("文件为空或包含二进制内容")
    meta, lines = frontmatter(text.splitlines())
    body, history = convert(lines)
    warnings = []
    first = next((i for i, s in enumerate(body) if s.strip()), len(body))
    title = re.match(r"^#\s+(.+)", body[first]) if first < len(body) else None
    name = (meta.get("title") or (title[1] if title else "")).strip()
    if not name and not rename:
        warnings.append(
            Issue(
                code="confirm_name",
                severity="warning",
                message="未找到菜名，请确认文件名",
            )
        )
    name = (rename or name or Path(filename).stem).strip()
    if not name or "\n" in name or "\r" in name or len(name) > 100:
        raise ValueError("请填写 1～100 字的单行菜名")
    if title and name == title[1].strip() and not meta and lines == body:
        markdown = text
    else:
        if title:
            body.pop(first)
        markdown = ("# " + name + "\n\n" + "\n".join(body).strip("\n")).rstrip(
            "\n"
        ) + "\n"
    preview = parse(markdown)
    if preview.name != name:
        raise ValueError("菜名与一级标题不一致，请检查标题格式")
    for i, line in enumerate(markdown.splitlines(), 1):
        if re.search(r"约\s*\d\s*-\s*\d{3,}", line):
            warnings.append(
                Issue(
                    code="check_amount",
                    severity="warning",
                    message="请核对用量，已保留原文",
                    line=i,
                )
            )
    return meta, history, markdown, preview, warnings
