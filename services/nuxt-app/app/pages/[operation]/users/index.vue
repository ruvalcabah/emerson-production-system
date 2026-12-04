<!-- Gestión de usuarios (docs/08): usuarios de la app (supervisores, gerentes…) con rol, líneas asignadas y estatus;
     roles con sus permisos. Requiere users.manage (gerente o admin). El admin del .env es del desarrollador y no
     aparece aquí. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const api = useUsersApi()
const session = useSessionStore()
const { t, te } = useI18n()
const { confirm, toast } = useAlert()

const canManage = computed(() => session.can('users.manage'))

const users = ref<AppUser[]>([])
const roles = ref<AppRole[]>([])
const lines = ref<CatalogLine[]>([])
const loading = ref(false)
const loadError = ref<EpsError | null>(null)

async function load() {
  if (!canManage.value) return
  loading.value = true
  loadError.value = null
  try {
    await api.seedSimulation()
    const [u, r, l] = await Promise.all([api.listUsers(), api.listRoles(), api.listLines()])
    users.value = u
    roles.value = r
    lines.value = l
  }
  catch (error) {
    loadError.value = toEpsError(error)
  }
  finally {
    loading.value = false
  }
}
watch(canManage, load, { immediate: true })

const tab = ref<'users' | 'roles'>('users')

// ─── Usuarios ────────────────────────────────────────────────────────────────
const search = ref('')
const roleFilter = ref<string | null>(null)
const showInactive = ref(false)
const lineName = computed(() => new Map(lines.value.map(l => [l.lineId, l.name])))

const roleLabel = (roleId: string, name?: string) =>
  (te(`users.roleNames.${roleId}`) ? t(`users.roleNames.${roleId}`) : name ?? roleId)

const filteredUsers = computed(() => {
  const q = search.value.trim().toLowerCase()
  return users.value
    .filter(u => showInactive.value || u.active)
    .filter(u => !roleFilter.value || u.roleId === roleFilter.value)
    .filter(u => !q || [u.username, u.displayName, u.employeeNumber ?? '', u.email ?? '', u.badgeId ?? '', ...u.lines.map(l => lineName.value.get(l) ?? l)]
      .some(v => v.toLowerCase().includes(q)))
})
/** Roles por nivel de escalación (del más cercano al operador a gerencia) */
const sortedRoles = computed(() => [...roles.value].sort((a, b) => a.escalationLevel - b.escalationLevel || a.name.localeCompare(b.name)))
const inactiveCount = computed(() => users.value.filter(u => !u.active).length)
const roleCounts = computed(() => sortedRoles.value.map(r => ({ ...r, n: users.value.filter(u => u.roleId === r.roleId && (showInactive.value || u.active)).length })))

/** Color por nivel de escalación: 1 piso, 2 supervisión, 3 ingeniería/calidad, 4+ gerencia */
const levelColor = (level: number) => (['success', 'primary', 'info', 'purple'][Math.min(level, 4) - 1] ?? 'primary')
const initials = (name: string) => name.split(/\s+/).filter(Boolean).map(p => p[0]).join('').slice(0, 2).toUpperCase()

const userHeaders = computed(() => [
  { title: t('users.col.user'), key: 'displayName' },
  { title: t('users.col.employee'), key: 'employeeNumber' },
  { title: t('users.col.role'), key: 'roleId' },
  { title: t('users.col.lines'), key: 'lines', sortable: false },
  { title: t('users.col.status'), key: 'active' },
  { title: t('users.col.lastLogin'), key: 'lastLoginAt' },
  { title: '', key: 'actions', sortable: false, align: 'end' as const, width: 80 },
])

function status(u: AppUser) {
  if (!u.active) return { label: t('users.status.inactive'), color: undefined, icon: 'mdi-account-off-outline' }
  if (u.locked) return { label: t('users.status.locked'), color: 'error', icon: 'mdi-lock-outline' }
  if (u.mustChangePassword) return { label: t('users.status.temporary'), color: 'warning', icon: 'mdi-key-alert-outline' }
  return { label: t('users.status.active'), color: 'success', icon: 'mdi-check-circle-outline' }
}

const editOpen = ref(false)
const editing = ref<AppUser | null>(null)
function openUser(user: AppUser | null) {
  editing.value = user
  editOpen.value = true
}
function onUserSaved(user: AppUser, created: boolean) {
  const index = users.value.findIndex(u => u.userId === user.userId)
  if (index >= 0) users.value[index] = user
  else users.value.push(user)
  toast(created ? t('users.created', { user: user.username }) : t('users.saved', { user: user.username }))
  api.listRoles().then((r) => { roles.value = r }).catch(() => {})
}

const passwordOpen = ref(false)
const passwordUser = ref<AppUser | null>(null)
function openPassword(user: AppUser) {
  passwordUser.value = user
  passwordOpen.value = true
}
function onPasswordReset(user: AppUser) {
  const index = users.value.findIndex(u => u.userId === user.userId)
  if (index >= 0) users.value[index] = user
}

async function toggleActive(user: AppUser) {
  if (user.active && !await confirm(t('users.deactivateTitle', { user: user.displayName }), t('users.deactivateText'))) return
  try {
    const saved = await api.saveUser({
      userId: user.userId, username: user.username, displayName: user.displayName, employeeNumber: user.employeeNumber, email: user.email, badgeId: user.badgeId,
      roleId: user.roleId, allLines: user.allLines, lines: user.lines, active: !user.active,
    })
    onUserSaved(saved, false)
  }
  catch (error) {
    loadError.value = toEpsError(error)
  }
}

// ─── Roles ───────────────────────────────────────────────────────────────────
const roleHeaders = computed(() => [
  { title: t('users.col.level'), key: 'escalationLevel', width: 90 },
  { title: t('users.col.role'), key: 'name' },
  { title: t('users.col.description'), key: 'description', sortable: false },
  { title: t('users.col.permissions'), key: 'permissions', sortable: false },
  { title: t('users.col.users'), key: 'userCount', align: 'end' as const },
  { title: '', key: 'actions', sortable: false, align: 'end' as const, width: 80 },
])
const roleOpen = ref(false)
const editingRole = ref<AppRole | null>(null)
function openRole(role: AppRole | null) {
  editingRole.value = role
  roleOpen.value = true
}
async function onRoleSaved(role: AppRole) {
  toast(t('users.roleSaved', { role: roleLabel(role.roleId, role.name) }))
  await load()
}
async function deleteRole(role: AppRole) {
  if (!await confirm(t('users.deleteRoleTitle', { role: roleLabel(role.roleId, role.name) }), t('users.deleteRoleText'))) return
  try {
    await api.deleteRole(role.roleId)
    roles.value = roles.value.filter(r => r.roleId !== role.roleId)
    toast(t('users.roleDeleted'))
  }
  catch (error) {
    loadError.value = toEpsError(error)
  }
}

const dateTime = (value: string | null) => (value ? formatDateTime(new Date(value)) : '—')
</script>

<template>
  <div>
    <PageHeader :title="t('modules.users.title')">
      <template v-if="canManage" #meta>
        <span class="text-body-large">{{ t('users.count', { n: users.length }) }}</span>
      </template>
      <template v-if="canManage" #actions>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="load" />
        <v-btn v-if="tab === 'users'" color="primary" variant="flat" prepend-icon="mdi-account-plus-outline" @click="openUser(null)">
          {{ t('users.newUser') }}
        </v-btn>
        <v-btn v-else color="primary" variant="flat" prepend-icon="mdi-shield-plus-outline" @click="openRole(null)">
          {{ t('users.newRole') }}
        </v-btn>
      </template>
    </PageHeader>

    <v-alert v-if="!canManage" type="info" variant="tonal" density="compact" icon="mdi-shield-lock-outline">
      {{ session.mustChangePassword ? t('users.mustChangeFirst') : t('users.needPermission') }}
    </v-alert>

    <template v-else>
      <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />

      <v-tabs v-model="tab" density="compact" color="primary" class="mb-3">
        <v-tab value="users" prepend-icon="mdi-account-multiple-outline">
          {{ t('users.tabUsers') }}
        </v-tab>
        <v-tab value="roles" prepend-icon="mdi-shield-account-outline">
          {{ t('users.tabRoles') }}
        </v-tab>
      </v-tabs>

      <v-window v-model="tab">
        <v-window-item value="users">
          <v-card>
            <div class="users__toolbar">
              <v-text-field
                v-model="search"
                :placeholder="t('users.search')"
                prepend-inner-icon="mdi-magnify"
                clearable
                class="users__search eps-slim-field"
                hide-details
                @click:clear="search = ''"
              />
              <v-chip-group v-model="roleFilter" selected-class="text-primary" class="users__roles">
                <v-chip v-for="r in roleCounts" :key="r.roleId" :value="r.roleId" variant="tonal" filter>
                  {{ roleLabel(r.roleId, r.name) }}
                  <strong class="ms-1">{{ r.n }}</strong>
                </v-chip>
              </v-chip-group>
              <v-spacer />
              <v-switch v-model="showInactive" :label="t('users.showInactive', { n: inactiveCount })" color="primary" hide-details density="compact" />
            </div>
            <v-divider />
            <v-data-table
              :headers="userHeaders"
              :items="filteredUsers"
              item-value="userId"
              :items-per-page="25"
              :loading="loading"
              :no-data-text="t('users.noUsers')"
              hover
              class="users__table"
            >
              <template #[`item.displayName`]="{ item }">
                <div class="users__who" :class="{ 'users__who--off': !item.active }">
                  <v-avatar size="26" :color="item.active ? 'primary' : 'surface-variant'" variant="tonal" class="users__avatar">
                    {{ initials(item.displayName) }}
                  </v-avatar>
                  <div class="min-w-0">
                    <div class="users__name text-truncate">
                      {{ item.displayName }}
                      <v-icon
                        v-if="item.badgeId"
                        v-tooltip:top="t('users.hasBadge', { badge: `••••${item.badgeId.slice(-4)}` })"
                        icon="mdi-card-account-details-outline"
                        size="14"
                        class="users__badge"
                      />
                    </div>
                    <div class="users__login text-truncate">
                      {{ item.username }}<template v-if="item.email">
                        · {{ item.email }}
                      </template>
                    </div>
                  </div>
                </div>
              </template>
              <template #[`item.employeeNumber`]="{ item }">
                <span :class="{ 'text-medium-emphasis': !item.employeeNumber }">{{ item.employeeNumber ?? '—' }}</span>
              </template>
              <template #[`item.roleId`]="{ item }">
                <v-chip v-tooltip:top="t('users.levelTip', { n: item.escalationLevel })" variant="tonal" :color="levelColor(item.escalationLevel)" label>
                  <span class="users__level">N{{ item.escalationLevel }}</span>{{ roleLabel(item.roleId, item.roleName) }}
                </v-chip>
              </template>
              <template #[`item.lines`]="{ item }">
                <span v-if="item.allLines" class="users__all-lines">
                  <v-icon icon="mdi-all-inclusive" size="14" />{{ t('users.allLines') }}
                </span>
                <span v-else-if="!item.lines.length" v-tooltip:top="t('users.noLinesHint')" class="text-medium-emphasis">
                  {{ t('users.noLines') }}
                </span>
                <div v-else class="users__lines">
                  <v-chip v-for="l in item.lines.slice(0, 2)" :key="l" variant="outlined" label>
                    {{ lineName.get(l) ?? l }}
                  </v-chip>
                  <v-chip
                    v-if="item.lines.length > 2"
                    v-tooltip:top="item.lines.slice(2).map(l => lineName.get(l) ?? l).join(', ')"
                    variant="text"
                    label
                  >
                    +{{ item.lines.length - 2 }}
                  </v-chip>
                </div>
              </template>
              <template #[`item.active`]="{ item }">
                <v-chip :color="status(item).color" :prepend-icon="status(item).icon" variant="tonal" label>
                  {{ status(item).label }}
                </v-chip>
              </template>
              <template #[`item.lastLoginAt`]="{ item }">
                <span class="text-medium-emphasis">{{ dateTime(item.lastLoginAt) }}</span>
              </template>
              <template #[`item.actions`]="{ item }">
                <div class="users__actions">
                  <v-btn v-tooltip:top="t('users.edit')" icon="mdi-pencil-outline" variant="text" size="small" :aria-label="t('users.edit')" @click="openUser(item)" />
                  <v-menu location="bottom end">
                    <template #activator="{ props: activator }">
                      <v-btn v-bind="activator" icon="mdi-dots-horizontal" variant="text" size="small" :aria-label="t('users.more')" />
                    </template>
                    <v-list density="compact" min-width="220" class="users__menu">
                      <v-list-subheader>{{ item.displayName }}</v-list-subheader>
                      <v-list-item prepend-icon="mdi-pencil-outline" :title="t('users.edit')" @click="openUser(item)" />
                      <v-list-item prepend-icon="mdi-lock-reset" :title="t('users.resetPassword')" :subtitle="item.locked ? t('users.unlocks') : undefined" @click="openPassword(item)" />
                      <v-divider class="my-1" />
                      <v-list-item
                        :prepend-icon="item.active ? 'mdi-account-off-outline' : 'mdi-account-check-outline'"
                        :title="item.active ? t('users.deactivate') : t('users.activate')"
                        :base-color="item.active ? 'error' : 'success'"
                        @click="toggleActive(item)"
                      />
                    </v-list>
                  </v-menu>
                </div>
              </template>
            </v-data-table>
          </v-card>
        </v-window-item>

        <v-window-item value="roles">
          <v-card>
            <v-data-table
              :headers="roleHeaders"
              :items="sortedRoles"
              item-value="roleId"
              :loading="loading"
              hide-default-footer
              :items-per-page="-1"
              hover
              class="users__table"
            >
              <template #[`item.escalationLevel`]="{ item }">
                <v-chip v-tooltip:top="t('users.levelTip', { n: item.escalationLevel })" :color="levelColor(item.escalationLevel)" variant="tonal" label>
                  {{ t('users.level', { n: item.escalationLevel }) }}
                </v-chip>
              </template>
              <template #[`item.name`]="{ item }">
                <div class="d-flex align-center ga-2">
                  <div>
                    <div class="users__name">
                      {{ roleLabel(item.roleId, item.name) }}
                    </div>
                    <div class="users__login">
                      {{ item.roleId }}
                    </div>
                  </div>
                  <v-icon v-if="item.system" v-tooltip:top="t('users.systemRole')" icon="mdi-lock-outline" size="14" class="text-medium-emphasis" />
                </div>
              </template>
              <template #[`item.description`]="{ item }">
                <span class="text-medium-emphasis">{{ te(`users.roleDescriptions.${item.roleId}`) ? t(`users.roleDescriptions.${item.roleId}`) : item.description ?? '—' }}</span>
              </template>
              <template #[`item.permissions`]="{ item }">
                <div class="users__lines">
                  <v-chip v-for="p in item.permissions" :key="p" v-tooltip:top="t(`users.permissions.${p.replace('.', '_')}.description`)" variant="tonal" label>
                    {{ t(`users.permissions.${p.replace('.', '_')}.title`) }}
                  </v-chip>
                  <span v-if="!item.permissions.length" class="text-medium-emphasis">{{ t('users.readOnlyRole') }}</span>
                </div>
              </template>
              <template #[`item.actions`]="{ item }">
                <div class="users__actions">
                  <v-btn v-tooltip:top="t('users.editRole')" icon="mdi-pencil-outline" variant="text" size="small" :aria-label="t('users.editRole')" @click="openRole(item)" />
                  <v-btn
                    v-tooltip:top="item.system ? t('users.systemRole') : item.userCount ? t('users.roleInUse') : t('users.deleteRole')"
                    icon="mdi-delete-outline"
                    variant="text"
                    size="small"
                    :disabled="item.system || item.userCount > 0"
                    :aria-label="t('users.deleteRole')"
                    @click="deleteRole(item)"
                  />
                </div>
              </template>
            </v-data-table>
          </v-card>
        </v-window-item>
      </v-window>
    </template>

    <UsersEditDialog v-model="editOpen" :user="editing" :roles="roles" :lines="lines" @saved="onUserSaved" />
    <UsersPasswordDialog v-model="passwordOpen" :user="passwordUser" @reset="onPasswordReset" />
    <UsersRoleDialog v-model="roleOpen" :role="editingRole" @saved="onRoleSaved" />
  </div>
</template>

<style scoped>
.users__toolbar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8px 12px;
  padding: 8px 12px;
}

.users__search {
  flex: 0 0 240px;
}

.users__roles :deep(.v-slide-group__content) {
  gap: 6px;
  padding: 0;
}

.users__roles :deep(.v-chip) {
  margin: 0;
}

.users__who {
  display: flex;
  align-items: center;
  gap: 10px;
  min-width: 0;
}

.users__who--off {
  opacity: 0.6;
}

.users__avatar {
  font-size: 0.6875rem;
  font-weight: 700;
}

.users__name {
  font-weight: 600;
  line-height: 1.25;
}

.users__login {
  font-size: 0.75rem;
  line-height: 1.25;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.users__level {
  margin-inline-end: 6px;
  font-weight: 700;
  opacity: 0.7;
}

.users__badge {
  margin-inline-start: 4px;
  vertical-align: -2px;
  color: rgba(var(--v-theme-on-surface), 0.45);
}

.users__lines {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
}

.users__all-lines {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-size: 0.8125rem;
}

.users__actions {
  display: flex;
  justify-content: flex-end;
}

.users__table :deep(td) {
  height: 44px !important;
}
</style>
