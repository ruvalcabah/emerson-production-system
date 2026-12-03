<script setup lang="ts">
// Ruta de navegación sobre el contenido: cada nivel lleva a su página padre; el último es la página actual.
// En el inicio (un solo nivel) no se muestra.
const breadcrumbs = useBreadcrumbs()
</script>

<template>
  <nav v-if="breadcrumbs.length > 1" :aria-label="$t('nav.breadcrumbs')" class="breadcrumbs">
    <v-breadcrumbs :items="breadcrumbs" density="compact" class="pa-0">
      <!-- El ícono de inicio va dentro del enlace del primer nivel (toda la zona es clicable) -->
      <template #title="{ item, index }">
        <v-icon v-if="index === 0" icon="mdi-home-outline" size="18" class="breadcrumbs__home" />
        {{ item.title }}
      </template>
      <template #divider>
        <v-icon icon="mdi-chevron-right" size="16" />
      </template>
    </v-breadcrumbs>
  </nav>
</template>

<style scoped>
/* Un solo espacio hacia el título (--eps-header-gap, main.scss); el ul no suma márgenes ni alto mínimo */
.breadcrumbs {
  margin-bottom: var(--eps-header-gap);
}

.breadcrumbs :deep(.v-breadcrumbs) {
  margin: 0;
  min-height: 0;
}

.breadcrumbs__home {
  margin-inline-end: 4px;
  vertical-align: -3px;
}

.breadcrumbs :deep(.v-breadcrumbs-item) {
  font-size: 0.875rem;
  font-weight: 500;
  padding-inline: 4px;
}

/* Niveles anteriores: enlaces en gris; al pasar el cursor, color de marca y subrayado */
.breadcrumbs :deep(.v-breadcrumbs-item--link) {
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
  text-decoration: none;
}

.breadcrumbs :deep(.v-breadcrumbs-item--link:hover),
.breadcrumbs :deep(.v-breadcrumbs-item--link:focus-visible) {
  color: rgb(var(--v-theme-primary));
  text-decoration: underline;
}

/* Página actual: texto normal (Vuetify la atenúa al 38% por estar "disabled"; aquí se lee completa) */
.breadcrumbs :deep(.v-breadcrumbs-item--disabled) {
  opacity: 1;
  color: rgb(var(--v-theme-on-surface));
  font-weight: 600;
}
</style>
