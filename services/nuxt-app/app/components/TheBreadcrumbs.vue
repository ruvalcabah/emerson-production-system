<script setup lang="ts">
// Ruta de navegación sobre el contenido: cada nivel lleva a su página padre; el último es la página actual.
// En el inicio (un solo nivel) no se muestra.
const breadcrumbs = useBreadcrumbs()
</script>

<template>
  <nav v-if="breadcrumbs.length > 1" :aria-label="$t('nav.breadcrumbs')" class="breadcrumbs mb-2 mb-md-3">
    <v-breadcrumbs :items="breadcrumbs" density="compact" class="pa-0">
      <template #prepend>
        <v-icon icon="mdi-home-outline" size="20" class="me-1 text-medium-emphasis" />
      </template>
      <template #divider>
        <v-icon icon="mdi-chevron-right" size="18" />
      </template>
    </v-breadcrumbs>
  </nav>
</template>

<style scoped>
.breadcrumbs :deep(.v-breadcrumbs-item) {
  font-size: 0.9375rem;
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
