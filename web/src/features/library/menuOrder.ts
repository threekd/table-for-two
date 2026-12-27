import { computed, ref, onBeforeUnmount, watch } from "vue";
import type { Taxon } from "../editor/types";
export interface Group {
  category_id: string | null;
  order_version: string;
  ids: string[];
}
export interface Workspace {
  categories: Taxon[];
  groups: Group[];
  items: {
    id: string;
    name: string;
    is_listed: boolean;
    cover_id: string | null;
    cutout_id: string | null;
  }[];
}
export function useOrder() {
  const undoStack = ref<Group[][]>([]),
    redoStack = ref<Group[][]>([]),
    base = ref<Group[]>([]),
    groups = ref<Group[]>([]);
  const changed = computed(() =>
    groups.value.filter((g, i) => g.ids.join() !== base.value[i]?.ids.join()),
  );
  const dirty = computed(() => !!changed.value.length);
  function reset(data: Group[]) {
    base.value = data;
    groups.value = data;
    undoStack.value = [];
    redoStack.value = [];
  }
  function apply(next: Group[]) {
    undoStack.value = [...undoStack.value.slice(-49), groups.value];
    groups.value = next;
    redoStack.value = [];
  }
  function move(index: number, id: string, to: number) {
    const ids = groups.value[index]?.ids.slice() ?? [],
      from = ids.indexOf(id);
    if (from < 0 || from === to || to < 0 || to >= ids.length) return;
    ids.splice(from, 1);
    ids.splice(to, 0, id);
    apply(groups.value.map((g, i) => (i === index ? { ...g, ids } : g)));
  }
  function step(redo = false) {
    const past = redo ? redoStack : undoStack,
      future = redo ? undoStack : redoStack;
    const next = past.value.pop();
    if (next) {
      future.value.push(groups.value);
      groups.value = next;
    }
  }
  function guard(e: BeforeUnloadEvent) {
    e.preventDefault();
    e.returnValue = true;
  }
  watch(dirty, (v) =>
    v
      ? window.addEventListener("beforeunload", guard)
      : window.removeEventListener("beforeunload", guard),
  );
  onBeforeUnmount(() => window.removeEventListener("beforeunload", guard));
  return {
    base,
    groups,
    dirty,
    changed,
    move,
    apply,
    reset,
    step,
    undoStack,
    redoStack,
  };
}
