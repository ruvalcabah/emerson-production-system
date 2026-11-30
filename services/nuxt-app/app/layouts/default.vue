<script setup lang="ts">
import { useAppStore } from '~/stores/app'

const appStore = useAppStore()
</script>

<template>
  <v-app :theme="appStore.theme">
    <TheAppBar />
    <v-main>
      <slot />
    </v-main>
  </v-app>
</template>
