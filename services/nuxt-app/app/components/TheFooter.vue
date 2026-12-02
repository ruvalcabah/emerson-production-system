<script setup lang="ts">
import { useIntervalFn, useNow } from '@vueuse/core'

// Año en curso: se revisa cada minuto (cambia solo en Año Nuevo aunque la pantalla siga abierta)
const now = useNow({ scheduler: callback => useIntervalFn(callback, 60_000) })
const year = computed(() => now.value.getFullYear())
</script>

<template>
  <!-- Pie en gris Emerson claro con texto oscuro -->
  <v-footer app color="footer" height="36" class="footer px-4">
    <span class="text-truncate">Emerson Manufacturing Engineering - Mexicali</span>
    <v-spacer />
    <span class="text-no-wrap ms-2">&copy; {{ year }}, made by HMRE</span>
  </v-footer>
</template>

<style scoped>
.footer {
  font-size: 0.8125rem;
  font-weight: 500;
}
</style>
