<script setup lang="ts">
import { picture } from "../editor/settings";
defineProps<{ id: string; preset?: string | null; photo?: string | null }>();
</script>
<template>
  <div
    class="member-avatar"
    :class="{ rose: Number(id) % 2 === 0 }"
    aria-hidden="true"
  >
    <img v-if="photo" :src="picture(photo)" alt="" />
    <img
      v-else-if="preset && /^rice-(smile|shy|happy|sleepy)$/.test(preset)"
      :src="'/' + preset + '.svg'"
      alt=""
    />
    <svg
      v-else
      viewBox="0 0 100 100"
      stroke="#492817"
      stroke-width="3"
      stroke-linecap="round"
      fill="#fffdf5"
    >
      <path
        d="M39 23q-4-4 0-9m11 9q-4-4 0-9m11 9q-4-4 0-9"
        fill="none"
        stroke-width="2"
      />
      <path
        d="M17 51Q17 42 24 42Q26 33 35 35Q40 25 50 30Q60 25 65 35Q74 33 76 42Q83 42 83 51Z"
      />
      <path d="M16 51H84Q82 76 62 81V85Q50 88 38 85V81Q18 76 16 51Z" />
      <path
        d="M35 78Q50 83 65 78"
        stroke="currentColor"
        stroke-width="4"
        fill="none"
      />
      <path d="M29 65h4m34 0h4" stroke="#ffb297" stroke-width="5" />
      <path
        :d="
          Number(id) % 2 === 0
            ? 'M32 60q4-5 8 0m20 0q4-5 8 0'
            : 'M36 59v1m28-1v1'
        "
        fill="none"
      />
      <path d="M43 65q7 8 14 0" fill="none" />
    </svg>
  </div>
</template>
