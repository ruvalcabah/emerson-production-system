<!-- Configuración de la interfaz (barra superior): preferencias de este navegador, p. ej. el tema -->
<script setup lang="ts">
const { isDark } = useThemeMode()

const theme = computed({
  get: () => (isDark.value ? 'dark' : 'light'),
  set: (value: string) => { isDark.value = value === 'dark' },
})
</script>

<template>
  <v-menu location="bottom end" :close-on-content-click="false">
    <template #activator="{ props: activator }">
      <v-btn v-bind="activator" icon variant="text" title="Configuración" aria-label="Configuración">
        <v-icon icon="mdi-cog-outline" />
      </v-btn>
    </template>
    <v-card min-width="300" rounded="lg">
      <v-card-item title="Configuración" subtitle="Se guarda en este navegador" prepend-icon="mdi-cog-outline" />
      <v-divider />
      <v-card-text>
        <div class="text-body-medium font-weight-medium mb-2">
          Tema
        </div>
        <v-btn-toggle v-model="theme" mandatory divided variant="outlined" density="comfortable" color="primary" class="w-100">
          <v-btn value="light" prepend-icon="mdi-white-balance-sunny" class="flex-grow-1">
            Claro
          </v-btn>
          <v-btn value="dark" prepend-icon="mdi-moon-waning-crescent" class="flex-grow-1">
            Oscuro
          </v-btn>
        </v-btn-toggle>
      </v-card-text>
    </v-card>
  </v-menu>
</template>
