<script setup lang="ts">
import { useAppStore } from '~/stores/app'

const appStore = useAppStore()

// Menú lateral: cerrado por defecto; el botón de menú de la barra lo abre y lo cierra
const sidebarOpen = ref(false)
</script>

<template>
  <v-app :theme="appStore.theme">
    <TheAppBar title="Emerson Production System" short-title="EPS" @toggle-nav="sidebarOpen = !sidebarOpen" />
    <TheSidebar v-model="sidebarOpen" />
    <v-main>
      <v-container fluid class="pa-2 pa-sm-4 pa-md-6">
        <slot />
      </v-container>
    </v-main>
    <TheFooter />
  </v-app>
</template>
