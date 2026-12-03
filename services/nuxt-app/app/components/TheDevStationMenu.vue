<!-- Solo en modo desarrollo: simular otra estación (área, línea, operación, módulos) para ver cualquier módulo.
     Solo cambia la vista; Node-RED sigue respondiendo como la estación de su .env. -->
<script setup lang="ts">
import { useDevStationStore } from '~/stores/devStation'

const devStation = useDevStationStore()
const { public: config } = useRuntimeConfig()
const { isSimulated, operation } = useStation()

const open = ref(false)
// Borrador del formulario: se aplica al dar clic en "Simular"
const draft = reactive({ station: '', area: '', productionLine: '', operation: '', modules: [] as string[], admin: false })

const { t } = useI18n()
const { allModules } = useStation()
const moduleItems = computed(() => allModules.value.map(definition => ({ title: definition.title, value: definition.id })))
const slugRule = (value: string) => !value || /^[a-z0-9]+(-[a-z0-9]+)*$/.test(value) || t('dev.ruleSlug')
const idRule = (value: string) => !value || /^[A-Z0-9]+(-[A-Z0-9]+)*$/.test(value) || t('dev.ruleId')

// Al abrir: parte de la simulación actual o, si no hay, de la estación real (.env)
watch(open, (isOpen) => {
  if (!isOpen) return
  const source = devStation.enabled ? devStation : config
  draft.station = String(source.station || '')
  draft.area = String(source.area || '')
  draft.productionLine = String(source.productionLine || '')
  draft.operation = String(source.operation || '')
  draft.modules = devStation.enabled ? [...devStation.modules] : []
  draft.admin = devStation.enabled && devStation.admin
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
        v-tooltip:bottom="t('dev.tooltip')"
        v-bind="activator"
        :variant="isSimulated ? 'flat' : 'text'"
        :color="isSimulated ? 'warning' : undefined"
        size="small"
        class="me-3"
        prepend-icon="mdi-test-tube"
      >
        {{ isSimulated ? t('dev.simulating', { operation }) : t('dev.button') }}
      </v-btn>
    </template>

    <v-card :title="t('dev.title')" :subtitle="t('dev.subtitle')">
      <v-card-text class="d-flex flex-column ga-2">
        <v-text-field v-model.trim="draft.operation" label="EPS_OPERATION" density="compact" :rules="[slugRule]" />
        <v-text-field v-model.trim="draft.station" label="EPS_STATION" density="compact" :rules="[idRule]" />
        <div class="d-flex ga-2">
          <v-text-field v-model.trim="draft.area" :label="t('dev.area')" density="compact" />
          <v-text-field v-model.trim="draft.productionLine" :label="t('dev.line')" density="compact" />
        </div>
        <v-select
          v-model="draft.modules"
          :items="moduleItems"
          :label="t('dev.modules')"
          density="compact"
          multiple
          chips
          closable-chips
          clearable
        />
        <v-checkbox v-model="draft.admin" :label="t('dev.admin')" :hint="t('dev.adminHint')" persistent-hint density="compact" />
      </v-card-text>
      <v-card-actions>
        <v-btn v-if="isSimulated" variant="text" prepend-icon="mdi-restore" @click="reset">
          {{ t('dev.useEnv') }}
        </v-btn>
        <v-spacer />
        <v-btn color="primary" variant="flat" :disabled="!canApply" @click="apply">
          {{ t('dev.simulate') }}
        </v-btn>
      </v-card-actions>
    </v-card>
  </v-menu>
</template>
