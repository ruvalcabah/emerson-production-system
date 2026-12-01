<script setup lang="ts">
// Menú lateral: oculto por defecto en cualquier pantalla; el botón de menú de la barra lo abre encima del
// contenido. Se cierra al elegir una opción, al dar clic fuera o con el mismo botón.
const open = defineModel<boolean>({ default: false })

const { operation, operationTitle, enabledModules } = useStation()

// Índice de módulos de la operación + módulos activos en esta PC
const items = computed<NavItem[]>(() => {
  if (!operation.value) return []
  return [
    { title: operationTitle.value, icon: 'mdi-view-module-outline', to: operationPath(operation.value) },
    ...enabledModules.value.map(definition => ({
      title: definition.title,
      icon: definition.icon,
      to: modulePath(operation.value, definition.id),
    })),
  ]
})
const homePath = computed(() => (operation.value ? operationPath(operation.value) : '/'))
</script>

<template>
  <v-navigation-drawer v-model="open" temporary>
    <v-list nav density="comfortable">
      <v-list-item
        v-for="item in items"
        :key="item.to"
        :to="item.to"
        :prepend-icon="item.icon"
        :title="item.title"
        :exact="item.to === homePath"
        @click="open = false"
      />
      <v-divider class="my-2" />
      <v-list-item :to="helpPath" prepend-icon="mdi-help-circle-outline" title="Ayuda" @click="open = false" />
    </v-list>
  </v-navigation-drawer>
</template>
