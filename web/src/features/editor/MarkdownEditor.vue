<script setup lang="ts">
import { onMounted, onBeforeUnmount, ref } from "vue";
import {
  EditorView,
  lineNumbers,
  highlightActiveLine,
  keymap,
  drawSelection,
} from "@codemirror/view";
import { history, historyKeymap, defaultKeymap } from "@codemirror/commands";
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language";
import { tags } from "@lezer/highlight";
import { markdown } from "@codemirror/lang-markdown";
import { Bold, Heading2, List, Link as LinkIcon } from "@lucide/vue";
const props = defineProps<{ initial: string }>();
const emit = defineEmits<{ change: [value: string]; save: [] }>();
const mount = ref<HTMLDivElement>();
let view: EditorView;
onMounted(() => {
  view = new EditorView({
    parent: mount.value,
    doc: props.initial,
    extensions: [
      lineNumbers(),
      highlightActiveLine(),
      drawSelection(),
      history(),
      keymap.of([...defaultKeymap, ...historyKeymap]),
      syntaxHighlighting(
        HighlightStyle.define([
          {
            tag: tags.heading1,
            color: "#b73c11",
            fontWeight: "bold",
            fontSize: "1.18em",
          },
          {
            tag: tags.heading2,
            color: "#245287",
            fontWeight: "bold",
            fontSize: "1.1em",
          },
          { tag: tags.heading3, color: "#805526", fontWeight: "bold" },
          { tag: tags.strong, color: "#ae4419", fontWeight: "bold" },
          { tag: tags.url, color: "#276451", textDecoration: "underline" },
        ]),
      ),
      markdown(),
      EditorView.lineWrapping,
      EditorView.contentAttributes.of({
        "aria-label": "Markdown 正文",
        spellcheck: "false",
      }),
      EditorView.updateListener.of((u) => {
        if (u.docChanged) emit("change", u.state.doc.toString());
      }),
      EditorView.domEventHandlers({
        keydown: (event) => {
          if (
            (event.ctrlKey || event.metaKey) &&
            event.key.toLowerCase() === "s"
          ) {
            event.preventDefault();
            emit("save");
            return true;
          }
          return false;
        },
      }),
    ],
  });
});
onBeforeUnmount(() => view.destroy());
function insert(prefix: string, placeholder: string, suffix = "") {
  const { from, to } = view.state.selection.main;
  const text = view.state.sliceDoc(from, to) || placeholder;
  const anchor = from + prefix.length;
  view.dispatch({
    changes: { from, to, insert: prefix + text + suffix },
    selection: { anchor, head: anchor + text.length },
  });
  view.focus();
}
</script>
<template>
  <div class="source">
    <div class="tools">
      <strong>Markdown</strong>
      <button title="二级标题" @click="insert('## ', '标题')">
        <Heading2 />
      </button>
      <button title="粗体" @click="insert('**', '文字', '**')"><Bold /></button>
      <button title="列表" @click="insert('- ', '食材 用量')"><List /></button>
      <button title="链接" @click="insert('[', '来源', '](https://)')">
        <LinkIcon />
      </button>
    </div>
    <div ref="mount" class="code"></div>
  </div>
</template>
