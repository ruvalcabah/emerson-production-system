<script setup lang="ts">
import { useDisplay } from 'vuetify'
import { useAppStore } from '~/stores/app'

const appStore = useAppStore()
const { mdAndUp } = useDisplay()

// Sidebar en pantallas chicas: abierto/cerrado (no se guarda)
const sidebarOpen = ref(false)

// El botón de menú abre el sidebar en pantallas chicas y lo colapsa en las grandes
function toggleNav() {
  if (mdAndUp.value) appStore.toggleSidebarRail()
  else sidebarOpen.value = !sidebarOpen.value
}
</script>

<template>
  <v-app :theme="appStore.theme">
    <TheAppBar title="Emerson Production System" @toggle-nav="toggleNav" />
    <TheSidebar v-model="sidebarOpen" />
    <v-main>
      <v-container fluid class="pa-2 pa-sm-4 pa-md-6">
        <slot />
      </v-container>
    </v-main>
    <TheFooter />
  </v-app>
</template>
