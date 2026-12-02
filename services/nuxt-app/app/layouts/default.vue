<script setup lang="ts">
// Barra superior a todo lo ancho (menú, marca, estación), menú lateral debajo, ruta de navegación, contenido y pie
const { theme } = useThemeMode()
const { closeOnMobile } = useAppNav()
const route = useRoute()

watch(() => route.fullPath, closeOnMobile)
useScalarColorMode(theme)
</script>

<template>
  <v-app :theme="theme">
    <TheAppBar />
    <TheSidebar />
    <v-main>
      <v-container fluid class="pa-3 pa-sm-4 pa-md-6 pt-2 pt-sm-2 pt-md-3">
        <TheBreadcrumbs />
        <slot />
      </v-container>
    </v-main>
    <TheFooter />
  </v-app>
</template>
