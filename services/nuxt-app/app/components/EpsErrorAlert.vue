<!-- Aviso compacto de un error de la API (EpsError): mensaje en tamaño de texto normal y código EPS_* como dato
     secundario. La gravedad define el color: endpoint pendiente = informativo, Node-RED sin respuesta = advertencia,
     lo demás = error. -->
<script setup lang="ts">
const props = defineProps<{
  error: EpsError
  /** Texto de apoyo opcional (qué falta o qué hacer) */
  hint?: string
}>()

const type = computed(() => {
  if (props.error.code === 'EPS_ENDPOINT_MISSING') return 'info'
  if (props.error.code === 'EPS_NODE_RED_UNAVAILABLE') return 'warning'
  return 'error'
})
</script>

<template>
  <v-alert :type="type" variant="tonal" density="compact" class="eps-alert" border="start">
    <div class="d-flex flex-wrap align-center column-gap-3 row-gap-1">
      <span class="text-body-medium font-weight-medium">{{ error.message }}</span>
      <code class="eps-alert__code">{{ error.code }}</code>
    </div>
    <div v-if="hint" class="text-body-small text-medium-emphasis mt-1">
      {{ hint }}
    </div>
  </v-alert>
</template>

<style scoped>
.eps-alert__code {
  font-family: 'IBM Plex Mono', monospace;
  font-size: 0.75rem;
  padding: 1px 6px;
  border-radius: 4px;
  background: rgba(var(--v-theme-on-surface), 0.06);
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}
</style>
