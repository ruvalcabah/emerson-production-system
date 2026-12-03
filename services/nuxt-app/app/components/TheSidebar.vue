<script setup lang="ts">
// Menú lateral, oculto por defecto: el botón de menú de la barra lo muestra.
// Escritorio: junto al contenido. Tablet y celular: encima del contenido (se cierra al navegar o al dar clic fuera).
const { open, isDesktop } = useAppNav()
const { operation, enabledModules } = useStation()
const { t } = useI18n()

// Inicio, índice de módulos y módulos activos en esta PC
const items = computed<NavItem[]>(() => {
  const home: NavItem = { title: t('nav.home'), icon: 'mdi-home-outline', to: '/' }
  if (!operation.value) return [home]
  return [
    home,
    { title: t('nav.modules'), icon: 'mdi-view-dashboard-outline', to: operationPath(operation.value) },
    ...enabledModules.value.map(definition => ({
      title: definition.title,
      icon: definition.icon,
      to: modulePath(operation.value, definition.id),
    })),
  ]
})
// Inicio e índice de módulos se marcan solo en su ruta exacta (no en las páginas debajo de ellos)
const exactPaths = computed(() => ['/', ...(operation.value ? [operationPath(operation.value)] : [])])
</script>

<template>
  <v-navigation-drawer v-model="open" :temporary="!isDesktop" width="256" class="sidebar">
    <v-list nav density="compact" color="primary" class="pa-2">
      <v-list-item
        v-for="item in items"
        :key="item.to"
        :to="item.to"
        :prepend-icon="item.icon"
        :title="item.title"
        :exact="exactPaths.includes(item.to)"
        rounded="lg"
      />
    </v-list>

    <template #append>
      <v-list nav density="compact" color="primary" class="pa-2">
        <v-list-item :to="helpPath" prepend-icon="mdi-help-circle-outline" :title="$t('nav.help')" rounded="lg" />
      </v-list>
    </template>
  </v-navigation-drawer>
</template>

<style scoped>
.sidebar {
  border-inline-end: thin solid rgba(var(--v-border-color), var(--v-border-opacity));
}

/* Opciones del menú: texto legible y el ícono cerca de su texto */
.sidebar :deep(.v-list-item-title) {
  font-size: 0.8125rem;
  font-weight: 500;
}

.sidebar :deep(.v-list-item) {
  min-height: 36px;
}

.sidebar :deep(.v-list-item__prepend .v-icon) {
  font-size: 20px;
}

.sidebar :deep(.v-list-item__spacer) {
  width: 12px;
}
</style>
