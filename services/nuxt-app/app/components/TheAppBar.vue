<script setup lang="ts">
import { useDisplay } from 'vuetify'
import { useAppStore } from '~/stores/app'

const props = defineProps<{ title: string, shortTitle?: string }>()
const emit = defineEmits<{ toggleNav: [] }>()

const appStore = useAppStore()
const { width, smAndUp, mdAndUp } = useDisplay()

// Alto de la barra: 72px escritorio, 64px tablet, 56px celular (el logo se ajusta en el CSS)
const barHeight = computed(() => (mdAndUp.value ? 72 : smAndUp.value ? 64 : 56))
const { formatted } = useClock()

// En celulares muy angostos el título completo no cabe: se usa la versión corta
const displayTitle = computed(() => (width.value < 400 && props.shortTitle ? props.shortTitle : props.title))

// Switch de tema: activado = oscuro
const isDark = computed({
  get: () => appStore.theme === 'dark',
  set: (value: boolean) => appStore.setTheme(value ? 'dark' : 'light'),
})
</script>

<template>
  <v-app-bar color="primary" :height="barHeight" flat>
    <v-app-bar-nav-icon @click="emit('toggleNav')" />

    <!-- Logo en su proporción natural sobre fondo blanco, como en las apps ANDON.
         ?v= fuerza a recargarlo cuando cambia el archivo (el navegador lo guarda en caché) -->
    <div v-if="smAndUp" class="logo-box mx-2">
      <img src="/img/emerson-logo.svg?v=2" alt="Emerson" class="logo">
    </div>
    <v-divider v-if="smAndUp" vertical class="mx-3 my-3 border-opacity-25" />

    <v-app-bar-title>
      <span class="app-title" :title="title">{{ displayTitle }}</span>
    </v-app-bar-title>

    <!-- Estado de dispositivos (lo agregan los módulos), reloj (desde escritorio) y tema -->
    <slot name="status" />
    <v-chip
      v-if="mdAndUp"
      class="font-mono mx-2"
      variant="tonal"
      label
      size="large"
    >
      {{ formatted }}
    </v-chip>
    <v-switch
      v-model="isDark"
      class="theme-switch mx-2"
      inset
      size="x-small"
      hide-details
      density="compact"
      false-icon="mdi-white-balance-sunny"
      true-icon="mdi-moon-waning-crescent"
      :aria-label="isDark ? 'Cambiar a tema claro' : 'Cambiar a tema oscuro'"
    />
  </v-app-bar>
</template>

<style scoped>
/* Caja blanca ajustada al logo (no cuadrada) */
.logo-box {
  flex: 0 0 auto;
  background: #fff;
  border-radius: 6px;
  padding: 6px 12px;
  display: flex;
  align-items: center;
}

/* Logo en su proporción natural (1901 x 856, ~2.2:1): el ancho se calcula a partir del alto.
   48px de alto en escritorio (barra de 72px) y 36px en tablet (barra de 64px). */
.logo {
  display: block;
  height: 48px;
  width: auto;
  aspect-ratio: 1901 / 856;
}

@media (max-width: 959px) {
  .logo {
    height: 36px;
  }
}

/* Tamaño fluido según el ancho de pantalla: 1rem en celular, hasta 1.625rem en escritorio.
   Si aun así no cabe, se corta con "…" */
.app-title {
  display: block;
  font-size: clamp(1rem, 0.5rem + 1.35vw, 1.625rem);
  font-weight: 700;
  line-height: 1.2;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.font-mono {
  font-family: 'Roboto Mono', Consolas, monospace;
}

/* Switch de tema compacto, con colores de la app sobre el azul de la barra */
.theme-switch {
  flex: 0 0 auto;
}

/* Riel: blanco translúcido; un poco más visible cuando está activo (tema oscuro) */
.theme-switch :deep(.v-switch__track) {
  background-color: rgba(255, 255, 255, 0.22);
  opacity: 1;
}

.theme-switch :deep(.v-selection-control--dirty .v-switch__track) {
  background-color: rgba(255, 255, 255, 0.4);
}

/* Círculo blanco: sol ámbar en tema claro, luna azul de la app en tema oscuro */
.theme-switch :deep(.v-switch__thumb) {
  background-color: #fff;
  color: rgb(var(--v-theme-warning));
  box-shadow: none;
}

.theme-switch :deep(.v-selection-control--dirty .v-switch__thumb) {
  color: rgb(var(--v-theme-primary));
}
</style>
