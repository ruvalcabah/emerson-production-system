<script setup lang="ts">
import { useDisplay } from 'vuetify'

const { stationName } = useStation()
const { smAndUp } = useDisplay()
const year = new Date().getFullYear()
</script>

<template>
  <v-footer app color="primary" class="text-body-medium px-4 py-2">
    <span v-if="smAndUp">{{ stationName || 'Emerson Production System' }}</span>
    <v-spacer />
    <span>&copy; {{ year }} Manufacturing Execution System</span>
  </v-footer>
</template>
