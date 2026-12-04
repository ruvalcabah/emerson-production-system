<!-- Detalle colapsable de una orden (Scheduling): pares etiqueta / valor en una rejilla compacta, debajo de la fila.
     Solo se muestran los que tienen valor. -->
<script setup lang="ts">
defineProps<{ entries: { label: string, value: string | number | null | undefined, tone?: 'error' | 'info' }[] }>()
</script>

<template>
  <dl class="detail">
    <template v-for="e in entries.filter(x => x.value !== null && x.value !== undefined && x.value !== '')" :key="e.label">
      <div class="detail__item">
        <dt>{{ e.label }}</dt>
        <dd :class="e.tone ? `text-${e.tone}` : undefined" :title="String(e.value)">
          {{ e.value }}
        </dd>
      </div>
    </template>
  </dl>
</template>

<style scoped>
.detail {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(120px, 1fr));
  gap: 6px 16px;
  margin: 2px 0 4px;
  padding: 6px 10px;
  border-radius: 4px;
  background: rgba(var(--v-theme-on-surface), 0.03);
}

.detail__item dt {
  font-size: 0.6875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.detail__item {
  min-width: 0;
}

.detail__item dd {
  margin: 0;
  overflow: hidden;
  white-space: nowrap;
  text-overflow: ellipsis;
  font-size: 0.8125rem;
  font-variant-numeric: tabular-nums;
}
</style>
