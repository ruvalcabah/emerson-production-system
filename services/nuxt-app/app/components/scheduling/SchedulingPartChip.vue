<!-- Número de parte con un punto de color estable por parte: en el plan, las órdenes seguidas del mismo color corren sin
     cambio de modelo (setup). Texto plano (no chip) para que la fila se lea en una sola línea. -->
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
  <span class="part">
    <span class="part__dot" :style="{ background: color }" />
    <span class="part__text">{{ partNumber }}</span>
  </span>
</template>

<style scoped>
.part {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  min-width: 0;
}

.part__dot {
  flex: 0 0 8px;
  width: 8px;
  height: 8px;
  border-radius: 50%;
}

.part__text {
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
  font-variant-numeric: tabular-nums;
}
</style>
