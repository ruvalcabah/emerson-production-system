<!-- Encabezado de página: título, información secundaria y acciones, con la misma altura y posición en todas las
     vistas (fila de 40 px, sin el margen por defecto del h1; las acciones no agrandan la fila).
     <PageHeader title="Andon">
       <template #meta>texto o chips junto al título</template>
       <template #actions>botones a la derecha</template>
     </PageHeader> -->
<script setup lang="ts">
defineProps<{ title: string }>()
</script>

<template>
  <header class="page-header">
    <h1 class="page-header__title">
      {{ title }}
    </h1>
    <div v-if="$slots.meta" class="page-header__meta">
      <slot name="meta" />
    </div>
    <div v-if="$slots.actions" class="page-header__actions">
      <slot name="actions" />
    </div>
  </header>
</template>

<style scoped>
.page-header {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  column-gap: 12px;
  row-gap: 8px;
  min-height: 40px;
  margin-bottom: var(--eps-header-gap);
}

.page-header__title {
  margin: 0;
  font-size: 1.5rem;
  font-weight: 700;
  line-height: 2rem;
}

.page-header__meta {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

/* Acciones a la derecha; margen negativo para que botones de 40-48 px no cambien la altura de la fila */
.page-header__actions {
  display: flex;
  align-items: center;
  gap: 8px;
  margin-inline-start: auto;
  margin-block: -4px;
}
</style>
