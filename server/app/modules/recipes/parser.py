"""Parse basic Markdown once for both clients. Never infer portions from totals."""

import re
from typing import Literal
from urllib.parse import urlsplit

from markdown_it import MarkdownIt
from pydantic import BaseModel, Field

VERSION = "1"


class Issue(BaseModel):
    path: str = "markdown"
    code: str
    message: str
    severity: Literal["warning", "error"] = "error"
    line: int | None = None
    column: int | None = 1


class Ingredient(BaseModel):
    raw: str
    name: str
    amount: str | None


class Group(BaseModel):
    title: str
    items: list[Ingredient] = Field(default_factory=list)


class Amount(BaseModel):
    name: str
    amount: str


class Step(BaseModel):
    title: str | None
    text: str
    amounts: list[Amount] = Field(default_factory=list)


class Source(BaseModel):
    title: str | None
    url: str
    provider: str
    external_id: str | None = None


class Section(BaseModel):
    title: str | None
    markdown: str


class Content(BaseModel):
    ingredient_groups: list[Group] = Field(default_factory=list)
    preparation: list[Step] = Field(default_factory=list)
    steps: list[Step] = Field(default_factory=list)
    tips: list[str] = Field(default_factory=list)
    sources: list[Source] = Field(default_factory=list)
    extra_sections: list[Section] = Field(default_factory=list)


class Preview(BaseModel):
    name: str | None
    parser_version: str = VERSION
    content: Content
    issues: list[Issue]
    can_save: bool


def ingredient(raw):
    parts = re.split(r"\s+-\s*", raw, maxsplit=1)
    if len(parts) == 1:
        parts = raw.split(maxsplit=1)
    return Ingredient(
        raw=raw, name=parts[0], amount=parts[1] if len(parts) > 1 else None
    )


def source(title, url):
    try:
        parsed = urlsplit(url)
    except ValueError:
        return None
    if parsed.scheme not in ("https", "http") or not parsed.hostname:
        return None
    provider = "other"
    for domain, kind in (
        ("bilibili.com", "bilibili"),
        ("b23.tv", "bilibili"),
        ("xiaohongshu.com", "xiaohongshu"),
        ("xhslink.com", "xiaohongshu"),
        ("xiachufang.com", "xiachufang"),
    ):
        if parsed.hostname == domain or parsed.hostname.endswith("." + domain):
            provider = kind
    bv = re.search(r"BV[a-zA-Z0-9]+", parsed.path) if provider == "bilibili" else None
    return Source(
        title=title or None,
        url=url,
        provider=provider,
        external_id=bv[0] if bv else None,
    )


def parse(markdown: str, lines: dict[str, int] | None = None) -> Preview:
    """Optionally record 1-based source positions for the live editor only."""

    def locate(key, line):
        if lines is not None:
            lines.setdefault(key, line)

    tokens = MarkdownIt("commonmark", {"html": False}).parse(markdown)

    content = Content()
    issues = []
    name = None
    section = ""
    group = None
    extra = None
    previous_item = None
    active_item = None

    for i, t in enumerate(tokens):
        if t.type == "list_item_open" and t.level == 1:
            active_item = i
        if t.type == "list_item_close" and t.level == 1:
            active_item = None
        if t.type == "heading_open":
            heading = tokens[i + 1].content.strip()
            line = t.map[0] + 1
            label = heading.rstrip("：:").strip()
            group = None
            extra = None
            if t.tag == "h1":
                if name is not None or not heading or len(heading) > 100:
                    issues.append(
                        Issue(
                            code="invalid_title",
                            message="只保留一个一级标题，菜名为 1～100 个字符",
                            line=line,
                        )
                    )
                locate("title", line)
                name = heading
                section = ""
                continue

            if label in (
                "食材",
                "材料",
                "食材清单",
                "用料",
                "主料",
                "主材料",
                "配料",
                "辅料",
                "调味料",
                "调料",
            ) or (t.tag == "h3" and section == "ingredients"):
                section = "ingredients"
                group = Group(title=label)
            elif label in ("备菜", "准备工作", "准备"):
                section = "preparation"
            elif label in ("做法", "步骤", "烹饪步骤", "烹饪过程", "炒制过程"):
                section = "steps"
            elif label in ("小贴士", "贴士", "专业贴士", "提示"):
                section = "tips"
            elif label in ("来源", "参考资料", "参考链接", "视频", "参考来源"):
                section = "sources"
            else:
                section = "extra"
                extra = Section(title=heading, markdown="")
                locate(f"extra-{len(content.extra_sections)}", line)
                content.extra_sections.append(extra)
            locate(section, line)
            continue
        if t.type not in ("inline", "fence", "code_block") or (
            i and tokens[i - 1].type == "heading_open"
        ):
            continue
        raw = t.content.strip()
        if not raw:
            continue

        start = t.map[0] + 1
        if section == "ingredients":
            if not group.items:
                locate(f"group-{len(content.ingredient_groups)}", line)
                content.ingredient_groups.append(group)
            locate(
                f"item-{len(content.ingredient_groups) - 1}-{len(group.items)}", start
            )
            group.items.append(ingredient(raw))
        elif section in ("steps", "preparation"):
            target = getattr(content, section)
            if active_item is not None and active_item == previous_item and target:
                target[-1].text += "\n" + raw
            else:
                title = re.match(r"^\*\*(.+?)\*\*\s*", raw)
                locate(f"{section}-{len(target)}", start)
                target.append(
                    Step(
                        title=title[1] if title else None,
                        text=raw[title.end() :] if title else raw,
                    )
                )
            previous_item = active_item
        elif section == "tips":
            locate(f"tips-{len(content.tips)}", start)
            content.tips.append(raw)
        elif section == "sources":
            children = t.children or []
            found = False
            for pos, child in enumerate(children):
                if child.type == "link_open":
                    url = child.attrGet("href")
                    title = children[pos + 1].content
                    link = source(title, url)
                    if link:
                        locate(f"sources-{len(content.sources)}", start)
                        content.sources.append(link)
                        found = True
            if not found:
                link = source(None, raw) if not re.search(r"\s", raw) else None
                if link:
                    locate(f"sources-{len(content.sources)}", start)
                    content.sources.append(link)
                else:
                    issues.append(
                        Issue(
                            code="invalid_source",
                            message="来源请使用 HTTP(S) 链接",
                            line=t.map[0] + 1,
                        )
                    )
        else:
            if extra is None:
                locate(f"extra-{len(content.extra_sections)}", start)
                extra = Section(title=None, markdown="")
                content.extra_sections.append(extra)
            extra.markdown = (extra.markdown + "\n" + raw).strip()
    if not name:
        issues.append(
            Issue(code="missing_title", message="请用 # 加空格填写菜名", line=1)
        )
    # Match adjacent names and explicit quantities in the step, never copy the list amount.
    names = {item.name for g in content.ingredient_groups for item in g.items}
    if names:
        pattern = re.compile(
            "(?:"
            + "|".join(re.escape(n) for n in sorted(names, key=len, reverse=True))
            + r")\s*(\d+(?:[./+～-]\d+)*\s*(?:毫升|千克|公斤|茶匙|汤匙|大勺|小勺|kg|ml|cm|g|克|斤|两|升|个|粒|滴|勺|片|根|瓣|枚|杯|碗|块|把|颗|只|条))",
            re.IGNORECASE,
        )
        for step in content.preparation + content.steps:
            for match in pattern.finditer(step.text):
                step.amounts.append(
                    Amount(
                        name=step.text[match.start() : match.start(1)].strip(),
                        amount=match[1],
                    )
                )
    if not content.steps:
        issues.append(
            Issue(
                code="no_steps",
                severity="warning",
                message="未填写做法，保存后标为待补充",
            )
        )
    return Preview(
        name=name,
        content=content,
        issues=issues,
        can_save=not any(e.severity == "error" for e in issues),
    )
