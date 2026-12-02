<!-- Solo en modo desarrollo: simular otra estación (área, línea, operación, módulos) para ver cualquier módulo.
     Solo cambia la vista; Node-RED sigue respondiendo como la estación de su .env. -->
<script setup lang="ts">
import { useDevStationStore } from '~/stores/devStation'

const devStation = useDevStationStore()
const { public: config } = useRuntimeConfig()
const { isSimulated, operation } = useStation()

const open = ref(false)
// Borrador del formulario: se aplica al dar clic en "Simular"
const draft = reactive({ station: '', area: '', productionLine: '', operation: '', modules: [] as string[] })

const moduleItems = moduleDefinitions.map(definition => ({ title: definition.title, value: definition.id }))
const slugRule = (value: string) => !value || /^[a-z0-9]+(-[a-z0-9]+)*$/.test(value) || 'Minúsculas con guiones, p. ej. molding-press'
const idRule = (value: string) => !value || /^[A-Z0-9]+(-[A-Z0-9]+)*$/.test(value) || 'Mayúsculas con guiones, p. ej. COILS-M6-MOLDING-PRESS-1'

// Al abrir: parte de la simulación actual o, si no hay, de la estación real (.env)
watch(open, (isOpen) => {
  if (!isOpen) return
  const source = devStation.enabled ? devStation : config
  draft.station = String(source.station || '')
  draft.area = String(source.area || '')
  draft.productionLine = String(source.productionLine || '')
  draft.operation = String(source.operation || '')
  draft.modules = devStation.enabled ? [...devStation.modules] : []
})

const canApply = computed(() => slugRule(draft.operation) === true && idRule(draft.station) === true && Boolean(draft.operation))

async function apply() {
  devStation.$patch({ enabled: true, ...draft, modules: [...draft.modules] })
  open.value = false
  await navigateTo(operationPath(draft.operation))
}

async function reset() {
  devStation.$reset()
  open.value = false
  await navigateTo('/')
}
</script>

<template>
  <v-menu v-model="open" :close-on-content-click="false" location="bottom end" max-width="380">
    <template #activator="{ props: activator }">
      <v-btn
        v-bind="activator"
        :variant="isSimulated ? 'flat' : 'text'"
        :color="isSimulated ? 'warning' : undefined"
        size="small"
        class="me-3"
        prepend-icon="mdi-test-tube"
        :title="isSimulated ? `Simulando la operación ${operation}` : 'Simular otra estación (solo desarrollo)'"
      >
        {{ isSimulated ? `Simulando: ${operation}` : 'Dev' }}
      </v-btn>
    </template>

    <v-card title="Simular estación" subtitle="Solo en modo desarrollo; no afecta a Node-RED">
      <v-card-text class="d-flex flex-column ga-2">
        <v-text-field v-model.trim="draft.operation" label="Operación (EPS_OPERATION)" density="compact" :rules="[slugRule]" />
        <v-text-field v-model.trim="draft.station" label="Estación (EPS_STATION)" density="compact" :rules="[idRule]" />
        <div class="d-flex ga-2">
          <v-text-field v-model.trim="draft.area" label="Área" density="compact" />
          <v-text-field v-model.trim="draft.productionLine" label="Línea" density="compact" />
        </div>
        <v-select
          v-model="draft.modules"
          :items="moduleItems"
          label="Módulos (vacío = todos)"
          density="compact"
          multiple
          chips
          closable-chips
          clearable
        />
      </v-card-text>
      <v-card-actions>
        <v-btn v-if="isSimulated" variant="text" prepend-icon="mdi-restore" @click="reset">
          Usar la de .env
        </v-btn>
        <v-spacer />
        <v-btn color="primary" variant="flat" :disabled="!canApply" @click="apply">
          Simular
        </v-btn>
      </v-card-actions>
    </v-card>
  </v-menu>
</template>
