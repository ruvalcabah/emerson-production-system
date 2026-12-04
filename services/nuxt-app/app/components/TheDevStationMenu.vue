<!-- Solo en modo desarrollo: simular otra estación (área, línea, operación, módulos) para ver cualquier módulo.
     Solo cambia la vista; Node-RED sigue respondiendo como la estación de su .env. -->
<script setup lang="ts">
import { useDevStationStore } from '~/stores/devStation'
import { useDevUsersStore } from '~/stores/devUsers'

const devStation = useDevStationStore()
const { public: config } = useRuntimeConfig()
const { isSimulated, operation } = useStation()

const open = ref(false)
const devUsers = useDevUsersStore()
// Borrador del formulario: se aplica al dar clic en "Simular"
const draft = reactive({ station: '', area: '', productionLine: '', operation: '', modules: [] as string[], simUser: '' })

const { t, te } = useI18n()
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
  draft.simUser = devStation.enabled ? devStation.simUser : ''
  // Usuarios simulados con las líneas simuladas de Scheduling (la línea de la estación y SIM-L2)
  devUsers.seed([draft.productionLine || 'SIM-L1', 'SIM-L2'])
})

// Usuario a simular: sin sesión, admin o uno de los usuarios simulados de la gestión de usuarios
const roleName = (id: string, name: string) => (te(`users.roleNames.${id}`) ? t(`users.roleNames.${id}`) : name)
const initialsOf = (name: string) => name.split(/\s+/).filter(Boolean).map(p => p[0]).join('').slice(0, 2).toUpperCase()
const userItems = computed(() => [
  { value: '', title: t('dev.noUser'), subtitle: t('session.operator'), initials: '', color: 'surface-variant' },
  { value: 'admin', title: 'admin', subtitle: t('session.admin'), initials: 'AD', color: 'warning' },
  ...devUsers.users.filter(u => u.active).map(u => ({
    value: u.username, title: u.displayName, initials: initialsOf(u.displayName), color: 'primary',
    subtitle: `${roleName(u.roleId, u.roleName)} · ${u.allLines ? t('users.allLines') : u.lines.join(', ') || t('users.noLines')}`,
  })),
])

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
  <v-menu v-model="open" :close-on-content-click="false" location="bottom end" offset="6">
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

    <v-card width="380" rounded="lg" class="dev">
      <div class="dev__head">
        <v-avatar color="warning" variant="tonal" size="32" rounded="lg">
          <v-icon icon="mdi-test-tube" size="18" />
        </v-avatar>
        <div class="min-w-0">
          <div class="dev__title">
            {{ t('dev.title') }}
          </div>
          <div class="dev__sub">
            {{ t('dev.subtitle') }}
          </div>
        </div>
      </div>
      <v-divider />

      <div class="dev__body">
        <div class="dev__section">
          {{ t('dev.station') }}
        </div>
        <div class="dev__grid">
          <v-text-field v-model.trim="draft.operation" label="EPS_OPERATION" :rules="[slugRule]" hide-details="auto" />
          <v-text-field v-model.trim="draft.area" :label="t('dev.area')" hide-details />
          <v-text-field v-model.trim="draft.station" label="EPS_STATION" :rules="[idRule]" hide-details="auto" class="dev__wide" />
          <v-text-field v-model.trim="draft.productionLine" :label="t('dev.line')" hide-details class="dev__wide" />
        </div>
        <v-select
          v-model="draft.modules"
          :items="moduleItems"
          :label="t('dev.modules')"
          multiple
          chips
          closable-chips
          clearable
          hide-details
        />

        <div class="dev__section">
          {{ t('dev.user') }}
        </div>
        <v-select v-model="draft.simUser" :items="userItems" :hint="t('dev.userHint')" persistent-hint>
          <template #selection="{ item }">
            <div class="dev__user">
              <v-avatar :color="item.color" size="22" class="dev__initials">
                <span v-if="item.initials">{{ item.initials }}</span>
                <v-icon v-else icon="mdi-account-outline" size="14" />
              </v-avatar>
              <span class="text-truncate">{{ item.title }}</span>
            </div>
          </template>
          <template #item="{ props: itemProps, item }">
            <v-list-item v-bind="itemProps" :subtitle="item.subtitle">
              <template #prepend>
                <v-avatar :color="item.color" size="26" class="dev__initials me-3">
                  <span v-if="item.initials">{{ item.initials }}</span>
                  <v-icon v-else icon="mdi-account-outline" size="16" />
                </v-avatar>
              </template>
            </v-list-item>
          </template>
        </v-select>
      </div>

      <v-divider />
      <div class="dev__actions">
        <v-btn v-if="isSimulated" variant="text" size="small" prepend-icon="mdi-restore" @click="reset">
          {{ t('dev.useEnv') }}
        </v-btn>
        <v-spacer />
        <v-btn color="primary" variant="flat" size="small" :disabled="!canApply" @click="apply">
          {{ t('dev.simulate') }}
        </v-btn>
      </div>
    </v-card>
  </v-menu>
</template>

<style scoped>
.dev__head {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 12px 16px;
}

.dev__title {
  font-size: 0.875rem;
  font-weight: 600;
}

.dev__sub {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.dev__body {
  display: flex;
  flex-direction: column;
  gap: 10px;
  padding: 4px 16px 14px;
}

.dev__section {
  margin-top: 8px;
  font-size: 0.6875rem;
  font-weight: 600;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.dev__grid {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 10px;
}

.dev__wide {
  grid-column: span 2;
}

.dev__user {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.dev__initials {
  font-size: 0.625rem;
  font-weight: 700;
}

.dev__actions {
  display: flex;
  align-items: center;
  padding: 8px 12px;
}
</style>
