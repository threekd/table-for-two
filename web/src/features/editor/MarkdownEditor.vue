<script setup lang="ts">
import { onMounted, onBeforeUnmount, ref, watch, nextTick } from "vue";
import {
  EditorView,
  lineNumbers,
  highlightActiveLine,
  highlightActiveLineGutter,
  keymap,
  drawSelection,
  Decoration,
} from "@codemirror/view";
import { Compartment, EditorState, Prec } from "@codemirror/state";
import {
  history,
  historyKeymap,
  defaultKeymap,
  undo,
  redo,
} from "@codemirror/commands";
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { tags } from "@lezer/highlight";
import {
  markdown,
  insertNewlineContinueMarkup,
} from "@codemirror/lang-markdown";
import { snippet } from "@codemirror/autocomplete";
import { searchKeymap, openSearchPanel } from "@codemirror/search";
import {
  Bold,
  List,
  ListOrdered,
  Link,
  Undo2,
  Redo2,
  Plus,
  ChevronDown,
  ListTree,
  Maximize,
  Minimize,
} from "@lucide/vue";
import Popup from "../library/Popup.vue";
import { outline, template } from "./document";
const props = defineProps<{
  initial: string;
  numbers: boolean;
  expanded: boolean;
  issues: { line: number | null; severity: string; message: string }[];
  current: number;
}>();
const emit = defineEmits<{
  change: [string, boolean, boolean];
  save: [];
  position: [number, boolean];
  expand: [];
}>();
const mount = ref<HTMLDivElement>(),
  menu = ref(""),
  anchor = ref<HTMLElement>(),
  title = ref(""),
  url = ref(""),
  error = ref("");
let view: EditorView;
const gutter = new Compartment(),
  alerts = new Compartment();
function markers() {
  const doc = view.state.doc;
  const used = new Set<number>();
  const marks = props.issues.flatMap((issue) => {
    if (
      !issue.line ||
      issue.line > doc.lines ||
      issue.line < 1 ||
      used.has(issue.line)
    )
      return [];
    used.add(issue.line);
    return [
      Decoration.line({
        attributes: {
          class: issue.severity === "error" ? "invalid-line" : "hint-line",
          title: issue.message,
        },
      }).range(doc.line(issue.line).from),
    ];
  });
  return EditorView.decorations.of(Decoration.set(marks, true));
}
watch(
  () => props.issues,
  () => {
    if (view) view.dispatch({ effects: alerts.reconfigure(markers()) });
  },
  { flush: "post" },
);
watch(
  () => props.numbers,
  (show) =>
    view.dispatch({ effects: gutter.reconfigure(show ? lineNumbers() : []) }),
);
function popup(name: string, event?: Event) {
  anchor.value = event?.currentTarget as HTMLElement | undefined;
  menu.value = name;
}
function link(kind = "插入链接") {
  const { from, to } = view.state.selection.main;
  const selected = view.state.sliceDoc(from, to);
  url.value = /^https?:\/\//i.test(selected) ? selected : "";
  title.value =
    (!url.value && selected) ||
    (kind === "视频链接" ? "视频" : kind === "原文链接" ? "原文" : "");
  error.value = "";
  popup(kind);
}
function commitLink() {
  let target: URL;
  try {
    target = new URL(url.value.trim());
    if (!["http:", "https:"].includes(target.protocol)) throw Error();
  } catch {
    error.value = "请填写有效的 HTTP 或 HTTPS 链接";
    return;
  }
  const label = (title.value.trim() || target.hostname).replace(
    /[\[\]\\]/g,
    "\\$&",
  );
  const raw =
    "[" +
    label +
    "](" +
    target.href.replaceAll("(", "%28").replaceAll(")", "%29") +
    ")";
  const doc = view.state.doc;
  const { from, to } = view.state.selection.main;
  if (menu.value === "插入链接") insert(raw, from, to);
  else {
    const headings = outline(doc.toString());
    const h = headings.find((h) =>
      /^(参考资料|来源|参考链接|视频|参考来源)[：:]?$/.test(h.title),
    );
    const next = h && headings.find((n) => n.line > h.line);
    const at = next ? doc.line(next.line).from : doc.length;
    const before = doc.sliceString(0, at);
    const empty = h ? before.match(/\n[ \t]*[-*+]\s*$/) : null;
    const start = empty
      ? before.length - empty[0].length
      : before.trimEnd().length;
    insert(
      (h ? "" : "\n\n## 参考资料\n") + "\n- " + raw + (next ? "\n\n" : ""),
      start,
      at,
    );
  }
}
function insert(
  value: string,
  from: number,
  to: number,
  selection?: { anchor: number; head: number },
) {
  menu.value = "";
  view.dispatch({
    changes: { from, to, insert: value },
    selection: selection ?? { anchor: from + value.length },
    scrollIntoView: true,
    userEvent: "input",
  });
  nextTick(() => view.focus());
}
function bold() {
  const { from, to } = view.state.selection.main;
  const value = view.state.sliceDoc(from, to) || "文字";
  insert("**" + value + "**", from, to, {
    anchor: from + 2,
    head: from + 2 + value.length,
  });
  return true;
}
function prefix(kind: string) {
  const { from, to } = view.state.selection.main,
    doc = view.state.doc;
  const first = doc.lineAt(from),
    last = doc.lineAt(to > from && doc.lineAt(to).from === to ? to - 1 : to);
  const result = doc
    .sliceString(first.from, last.to)
    .split("\n")
    .map(
      (line, i) =>
        (kind === "1." ? i + 1 + "." : kind) +
        " " +
        line.replace(/^\s*(?:#{1,6}|[-+*]|\d+[.)])\s+/, ""),
    )
    .join("\n");
  insert(result, first.from, last.to);
}
const sections = ["食材", "食材分组", "备菜", "做法", "小贴士", "参考资料"];
function add(name: string) {
  if (name.endsWith("链接")) return link(name);
  const { from } = view.state.selection.main,
    doc = view.state.doc;
  const line = doc.lineAt(from);
  const replace = /^\s*(?:[-*+]|\d+[.)])?\s*$/.test(line.text);
  const prev = line.number > 1 ? doc.line(line.number - 1).text : "";
  const n =
    Number((replace ? prev : line.text).match(/^\s*(\d+)[.)]/)?.[1] ?? 0) + 1;
  const text =
    name === "添加食材"
      ? "- ${食材名称} ${用量}"
      : name === "添加烹饪步骤"
        ? n + ". **${步骤名称}** ${步骤说明}"
        : name === "食材分组"
          ? "### ${分组名称}\n\n- ${食材名称} ${用量}"
          : "## " + name + "\n\n" + (name === "做法" ? "1. " : "- ") + "${}";
  const start = replace ? line.from : line.to;
  const end = line.to;
  menu.value = "";
  snippet((start === line.from ? "" : "\n") + text)(view, null, start, end);
  nextTick(() => view.focus());
}
function go(line: number) {
  menu.value = "";
  const at = view.state.doc.line(
    Math.min(view.state.doc.lines, Math.max(1, line)),
  ).from;
  view.dispatch({
    selection: { anchor: at },
    effects: EditorView.scrollIntoView(at, { y: "center" }),
  });
  view.focus();
  emit("position", line, true);
}
defineExpose({ go });
let frame = 0,
  composing = false;
function scroll() {
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(() => {
    const top = view.scrollDOM.getBoundingClientRect().top - view.documentTop;
    if (view.scrollDOM.clientHeight)
      emit(
        "position",
        view.state.doc.lineAt(
          view.lineBlockAtHeight(Math.max(0, top + 12)).from,
        ).number,
        false,
      );
  });
}
onMounted(() => {
  const selectName = props.initial === template;
  view = new EditorView({
    parent: mount.value,
    doc: props.initial,
    selection: selectName ? { anchor: 2, head: 4 } : undefined,
    extensions: [
      gutter.of(props.numbers ? lineNumbers() : []),
      alerts.of([]),
      highlightActiveLine(),
      highlightActiveLineGutter(),
      drawSelection(),
      history(),
      EditorState.phrases.of({
        Find: "查找",
        Replace: "替换",
        next: "下一个",
        previous: "上一个",
        all: "全部",
        "match case": "区分大小写",
        "by word": "全词匹配",
        regexp: "正则表达式",
        replace: "替换",
        "replace all": "全部替换",
        close: "关闭",
      }),
      Prec.high(
        keymap.of([
          { key: "Mod-b", run: bold },
          {
            key: "Mod-k",
            run: () => {
              link();
              return true;
            },
          },
          {
            key: "Mod-s",
            run: () => {
              emit("save");
              return true;
            },
          },
          { key: "Mod-f", run: openSearchPanel },
          {
            key: "Enter",
            run: (v) => !composing && insertNewlineContinueMarkup(v),
          },
        ]),
      ),
      keymap.of([...defaultKeymap, ...historyKeymap, ...searchKeymap]),
      syntaxHighlighting(
        HighlightStyle.define([
          {
            tag: tags.heading1,
            color: "#36251c",
            fontWeight: "700",
            fontSize: "1.36em",
          },
          {
            tag: tags.heading2,
            color: "#bc481e",
            fontWeight: "bold",
            fontSize: "1.18em",
          },
          { tag: tags.heading3, color: "#65752b", fontWeight: "bold" },
          { tag: tags.strong, fontWeight: "bold" },
          { tag: tags.url, color: "#457283", textDecoration: "underline" },
          { tag: tags.processingInstruction, color: "#a59787" },
        ]),
      ),
      markdown({ addKeymap: false }),
      EditorView.lineWrapping,
      EditorView.contentAttributes.of({
        "aria-label": "Markdown 正文",
        spellcheck: "false",
      }),
      EditorView.updateListener.of((u) => {
        if (u.docChanged)
          emit("change", u.state.doc.toString(), false, composing);
        if ((u.docChanged || u.selectionSet) && !composing)
          emit(
            "position",
            u.state.doc.lineAt(u.state.selection.main.head).number,
            true,
          );
      }),
      EditorView.domEventHandlers({
        compositionstart() {
          composing = true;
        },
        compositionend() {
          composing = false;
          emit("change", view.state.doc.toString(), false, false);
        },
      }),
    ],
  });
  view.dispatch({ effects: alerts.reconfigure(markers()) });
  view.scrollDOM.addEventListener("scroll", scroll);
  if (selectName) view.focus();
});
onBeforeUnmount(() => {
  cancelAnimationFrame(frame);
  view.scrollDOM.removeEventListener("scroll", scroll);
  view.destroy();
});
</script>
<template>
  <div class="source">
    <div class="tools">
      <button title="菜谱大纲" @click="popup('菜谱大纲', $event)">
        <ListTree />大纲<ChevronDown />
      </button>
      <button title="标题" @click="popup('标题', $event)">
        H<ChevronDown />
      </button>
      <button title="加粗 Ctrl+B" @click="bold"><Bold /></button>
      <button title="无序列表" @click="prefix('-')"><List /></button>
      <button title="有序列表" @click="prefix('1.')"><ListOrdered /></button>
      <button title="插入链接 Ctrl+K" @click="link()"><Link /></button>
      <button title="快捷插入" @click="popup('快捷插入', $event)">
        <Plus />插入<ChevronDown />
      </button>
      <button title="撤销" @click="undo(view)"><Undo2 /></button>
      <button title="重做" @click="redo(view)"><Redo2 /></button>
      <button
        class="expand"
        :title="expanded ? '恢复双栏' : '专注编辑'"
        @click="emit('expand')"
      >
        <Minimize v-if="expanded" /><Maximize v-else />
      </button>
    </div>
    <div ref="mount" class="code"></div>
    <Popup
      v-if="menu"
      :key="menu"
      :title="menu"
      :anchor="anchor"
      @close="
        menu = '';
        view.focus();
      "
    >
      <template v-if="menu === '菜谱大纲'">
        <p v-if="!outline(initial).length">暂无标题</p>
        <button
          v-for="h in outline(initial)"
          :key="h.line"
          :style="{ paddingLeft: h.level * 13 + 'px' }"
          :class="{ highlight: h.line === current }"
          @click="go(h.line)"
        >
          {{ h.title }}
        </button>
      </template>
      <template v-else-if="menu === '标题'"
        ><button
          v-for="(s, i) in ['一级标题', '二级标题', '三级标题']"
          :key="s"
          @click="prefix('#'.repeat(i + 1))"
        >
          {{ s }}
        </button></template
      >
      <template v-else-if="menu === '快捷插入'"
        ><button
          v-for="s in [
            ...sections,
            '添加食材',
            '添加烹饪步骤',
            '视频链接',
            '原文链接',
          ]"
          :key="s"
          @click="add(s)"
        >
          {{ s }}
        </button></template
      >
      <form v-else class="link-form" @submit.prevent="commitLink">
        <label
          >链接名称<input
            autofocus
            v-model="title"
            placeholder="来源名称" /></label
        ><label
          >链接地址<input v-model="url" placeholder="https://" required
        /></label>
        <p role="alert" v-if="error">{{ error }}</p>
        <div class="actions">
          <button
            type="button"
            @click="
              menu = '';
              view.focus();
            "
          >
            取消</button
          ><button class="accent">确认插入</button>
        </div>
      </form>
    </Popup>
  </div>
</template>
