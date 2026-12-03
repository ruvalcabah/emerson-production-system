<!-- Número de parte con un color estable por parte: en el plan, las órdenes seguidas del mismo color corren sin
     cambio de modelo (setup). -->
<script setup lang="ts">
const props = defineProps<{ partNumber: string }>()

// Paleta de colores distinguibles en tema claro y oscuro
const palette = ['#1E88E5', '#43A047', '#8E24AA', '#F4511E', '#00897B', '#C0CA33', '#6D4C41', '#D81B60', '#3949AB', '#FB8C00']
const color = computed(() => {
  let hash = 0
  for (const char of props.partNumber) hash = (hash * 31 + char.charCodeAt(0)) >>> 0
  return palette[hash % palette.length]
})
</script>

<template>
  <v-chip size="x-small" :color="color" variant="tonal" label class="part-chip">
    {{ partNumber }}
  </v-chip>
</template>

<style scoped>
.part-chip {
  font-family: 'IBM Plex Mono', Consolas, monospace;
  font-weight: 500;
}
</style>
