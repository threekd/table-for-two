<script setup lang="ts">
import Bowls from "../../BrandBowls.vue";
import "./auth.css";
defineProps<{ offline?: boolean }>();
const host = location.host;
</script>
<template>
  <main class="auth">
    <div class="auth-card">
      <div class="auth-brand">
        <Bowls /><strong>Table for Two</strong>
        <div class="auth-art" aria-hidden="true"></div>
        <span>一日三餐，两人四季。</span>
      </div>
      <div class="auth-content"><slot /></div>
    </div>
    <div class="auth-server">
      <i :class="{ connected: !offline }"></i>{{ host }}
    </div>
  </main>
</template>
