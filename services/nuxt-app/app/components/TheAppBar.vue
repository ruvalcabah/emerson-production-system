<script setup lang="ts">
import { useDisplay } from 'vuetify'
import { useAppStore } from '~/stores/app'

defineProps<{ title: string }>()
const emit = defineEmits<{ toggleNav: [] }>()

const appStore = useAppStore()
const { smAndUp, mdAndUp } = useDisplay()
const { formatted } = useClock()
</script>

<template>
  <v-app-bar color="primary" :height="mdAndUp ? 72 : 56" flat>
    <v-app-bar-nav-icon @click="emit('toggleNav')" />

    <!-- Logo sobre fondo blanco, como en las apps ANDON -->
    <div v-if="smAndUp" class="logo-box mx-2">
      <img src="/img/emerson-logo.svg" alt="Emerson" class="logo">
    </div>
    <v-divider v-if="smAndUp" vertical class="mx-3 my-4 border-opacity-25" />

    <v-app-bar-title class="font-weight-bold" :class="mdAndUp ? 'text-h6' : 'text-subtitle-1'">
      {{ title }}
    </v-app-bar-title>

    <!-- Estado de dispositivos, reloj y tema -->
    <slot name="status" />
    <v-chip
      v-if="smAndUp"
      class="font-mono mx-2"
      variant="tonal"
      label
      :size="mdAndUp ? 'large' : 'small'"
    >
      {{ formatted }}
    </v-chip>
    <v-btn
      :icon="appStore.theme === 'dark' ? 'mdi-weather-sunny' : 'mdi-weather-night'"
      @click="appStore.toggleTheme()"
    />
  </v-app-bar>
</template>

<style scoped>
.logo-box {
  background: #fff;
  border-radius: 4px;
  padding: 4px 12px;
  display: flex;
  align-items: center;
}

.logo {
  height: 28px;
}

.font-mono {
  font-family: 'Roboto Mono', Consolas, monospace;
}
</style>
