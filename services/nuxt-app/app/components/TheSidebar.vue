<script setup lang="ts">
import { useDisplay } from 'vuetify'
import { useAppStore } from '~/stores/app'

// En pantallas chicas el sidebar se abre encima del contenido (v-model desde el layout);
// en pantallas grandes queda fijo y se colapsa a solo íconos (estado guardado en el store)
const open = defineModel<boolean>({ default: false })

const appStore = useAppStore()
const { mdAndUp } = useDisplay()
const { isModuleEnabled } = useStation()

// Entradas fijas + módulos activos en esta PC
const items = computed<NavItem[]>(() => [
  ...coreNavItems,
  ...moduleNavItems.filter(item => isModuleEnabled(item.module)),
])
</script>

<template>
  <v-navigation-drawer
    v-model="open"
    :permanent="mdAndUp"
    :temporary="!mdAndUp"
    :rail="mdAndUp && appStore.sidebarRail"
  >
    <v-list nav density="comfortable">
      <v-list-item
        v-for="item in items"
        :key="item.to"
        :to="item.to"
        :prepend-icon="item.icon"
        :title="item.title"
        :exact="item.to === '/'"
        @click="!mdAndUp && (open = false)"
      />
    </v-list>

    <template v-if="mdAndUp" #append>
      <v-list nav density="comfortable">
        <v-list-item
          :prepend-icon="appStore.sidebarRail ? 'mdi-chevron-right' : 'mdi-chevron-left'"
          :title="appStore.sidebarRail ? '' : 'Colapsar'"
          @click="appStore.toggleSidebarRail()"
        />
      </v-list>
    </template>
  </v-navigation-drawer>
</template>
