<script setup lang="ts">
import { useDisplay } from 'vuetify'

const { mdAndUp } = useDisplay()
const { open: navOpen, toggle: toggleNav } = useAppNav()
const { isDark } = useThemeMode()
const { time, date, weekday } = useClock()
const { stationName, area } = useStation()
const isDev = import.meta.dev
</script>

<template>
  <!-- Azul Emerson a todo lo ancho: menú, marca, estación, reloj y tema (la página actual va en la ruta de navegación) -->
  <v-app-bar color="header" flat height="64">
    <v-btn
      icon
      variant="text"
      class="menu-btn ms-1"
      :aria-label="navOpen ? 'Ocultar menú' : 'Mostrar menú'"
      :aria-expanded="navOpen"
      @click="toggleNav"
    >
      <v-icon icon="mdi-menu" />
    </v-btn>

    <!-- Marca: emblema sobre placa blanca (los listones azules se pierden sobre el azul de la barra) -->
    <NuxtLink :to="'/'" class="brand ms-1" aria-label="Inicio">
      <span class="brand__plate">
        <NuxtImg src="/img/emerson-emblem.png" alt="" height="36" class="brand__emblem" />
      </span>
      <span v-if="mdAndUp" class="brand__text">
        <span class="brand__name">Emerson</span>
        <span class="brand__product">Production System</span>
      </span>
    </NuxtLink>

    <v-spacer />

    <!-- Estado de dispositivos (lo agregan los módulos); estación y reloj en dos líneas (desde escritorio) -->
    <slot name="status" />
    <!-- Selector de estación simulada: solo en modo desarrollo (no existe en el build de producción) -->
    <TheDevStationMenu v-if="isDev" />
    <template v-if="mdAndUp">
      <div class="info-block info-block--end station">
        <span class="info-block__main text-truncate">{{ stationName }}</span>
        <span v-if="area" class="info-block__sub">Área {{ area }}</span>
      </div>
      <v-divider vertical class="mx-4 my-3 border-opacity-25" />
      <div class="info-block info-block--end me-4">
        <time class="info-block__main clock">{{ time }}</time>
        <span class="info-block__sub">{{ weekday }} {{ date }}</span>
      </div>
    </template>
    <v-switch
      v-model="isDark"
      class="theme-switch me-3"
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
/* El botón de menú no se encoge ni se desplaza: siempre en la barra, a la izquierda */
.menu-btn {
  flex: 0 0 auto;
}

.brand {
  display: flex;
  align-items: center;
  gap: 12px;
  color: inherit;
  text-decoration: none;
  flex: 0 0 auto;
}

.brand:focus-visible {
  outline: 2px solid rgb(var(--v-theme-on-header));
  outline-offset: 4px;
  border-radius: 8px;
}

.brand__plate {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 44px;
  height: 44px;
  border-radius: 8px;
  background: #fff;
}

.brand__emblem {
  display: block;
  height: 36px;
  width: auto;
}

.brand__text {
  display: flex;
  flex-direction: column;
  line-height: 1.15;
  white-space: nowrap;
}

.brand__name {
  font-size: 1.375rem;
  font-weight: 700;
}

.brand__product {
  font-size: 1.0625rem;
  font-weight: 500;
  opacity: 0.8;
}

/* Bloques de dos líneas a la derecha: dato principal arriba, detalle abajo, alineados a la derecha */
.info-block {
  display: flex;
  flex-direction: column;
  justify-content: center;
  min-width: 0;
  line-height: 1.2;
}

.info-block--end {
  align-items: flex-end;
  text-align: end;
}

.info-block__main {
  font-size: 1rem;
  font-weight: 600;
  white-space: nowrap;
}

.info-block__sub {
  font-size: 0.8125rem;
  font-weight: 500;
  opacity: 0.75;
  white-space: nowrap;
}

.station {
  max-width: 320px;
}

/* Reloj con cifras de ancho fijo: no "baila" al cambiar los segundos */
.clock {
  font-size: 1.125rem;
  font-variant-numeric: tabular-nums;
}

/* Switch de tema compacto sobre el azul de la barra */
.theme-switch {
  flex: 0 0 auto;
}

.theme-switch :deep(.v-switch__track) {
  background-color: rgba(255, 255, 255, 0.25);
  opacity: 1;
}

.theme-switch :deep(.v-selection-control--dirty .v-switch__track) {
  background-color: rgba(255, 255, 255, 0.45);
}

/* Círculo blanco: sol ámbar en tema claro, luna azul en tema oscuro */
.theme-switch :deep(.v-switch__thumb) {
  background-color: #fff;
  color: rgb(var(--v-theme-warning));
  box-shadow: none;
}

.theme-switch :deep(.v-selection-control--dirty .v-switch__thumb) {
  color: rgb(var(--v-theme-header));
}
</style>
