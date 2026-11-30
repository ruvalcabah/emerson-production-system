<script setup lang="ts">
import { useDisplay } from 'vuetify'

const { public: config } = useRuntimeConfig()
const { smAndUp } = useDisplay()
const year = new Date().getFullYear()
</script>

<template>
  <v-footer app color="primary" class="text-body-2 px-4 py-2">
    <span v-if="smAndUp">{{ config.stationName || 'Emerson Production System' }}</span>
    <v-spacer />
    <span>&copy; {{ year }} Manufacturing Execution System</span>
  </v-footer>
</template>
