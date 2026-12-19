<script setup>
import { computed } from 'vue'
import { withBase } from 'vitepress'
import { data as shots } from './shots.data.mjs'

const props = defineProps({ file: { type: String, required: true }, alt: { type: String, required: true } })
const ready = computed(() => shots.includes(props.file))
</script>

<template>
  <figure class="shot">
    <img v-if="ready" :src="withBase(`/shots/${file}`)" :alt="alt" loading="lazy">
    <div v-else class="shot__todo" role="img" :aria-label="alt">截圖準備中</div>
    <figcaption>{{ alt }}</figcaption>
  </figure>
</template>
