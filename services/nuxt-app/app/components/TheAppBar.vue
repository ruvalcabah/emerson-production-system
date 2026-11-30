<script setup lang="ts">
import { useAppStore } from '~/stores/app'

const appStore = useAppStore()
</script>

<template>
  <v-app-bar density="comfortable">
    <v-app-bar-title>Emerson Production System</v-app-bar-title>
    <v-btn
      :icon="appStore.theme === 'dark' ? 'mdi-weather-sunny' : 'mdi-weather-night'"
      @click="appStore.toggleTheme()"
    />
  </v-app-bar>
</template>
