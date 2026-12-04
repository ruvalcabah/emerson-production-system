<!-- Alta o cambio de un usuario: nombre, usuario (solo al crear), número de empleado, rol, líneas asignadas
     (o todas) y, al crear, la contraseña temporal que el usuario cambia al entrar. -->
<script setup lang="ts">
import { useClipboard } from '@vueuse/core'

const open = defineModel<boolean>({ required: true })
const props = defineProps<{ user: AppUser | null, roles: AppRole[], lines: CatalogLine[] }>()
const emit = defineEmits<{ saved: [user: AppUser, created: boolean] }>()

const api = useUsersApi()
const { t, te } = useI18n()

const form = reactive({ username: '', displayName: '', employeeNumber: '', email: '', badgeId: '', roleId: '', allLines: false, lines: [] as string[], active: true, password: '' })
const saving = ref(false)
const error = ref<EpsError | null>(null)
const isNew = computed(() => !props.user)

watch(open, (isOpen) => {
  if (!isOpen) return
  error.value = null
  const u = props.user
  Object.assign(form, u
    ? { username: u.username, displayName: u.displayName, employeeNumber: u.employeeNumber ?? '', email: u.email ?? '', badgeId: u.badgeId ?? '', roleId: u.roleId, allLines: u.allLines, lines: [...u.lines], active: u.active, password: '' }
    : { username: '', displayName: '', employeeNumber: '', email: '', badgeId: '', roleId: props.roles.find(r => r.roleId === 'SUPERVISOR')?.roleId ?? props.roles[0]?.roleId ?? '', allLines: false, lines: [], active: true, password: temporaryPassword() })
})

// Usuario sugerido a partir del nombre (n.apellido) mientras no se escriba uno
const suggested = computed(() => {
  const parts = form.displayName.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9 ]/g, '').split(/\s+/).filter(Boolean)
  return parts.length > 1 ? `${parts[0]![0]}.${parts[1]}` : parts[0] ?? ''
})
const usernameTouched = ref(false)
watch(suggested, (value) => {
  if (isNew.value && !usernameTouched.value) form.username = value
})
watch(open, () => { usernameTouched.value = false })

const roleLabel = (r: AppRole) => (te(`users.roleNames.${r.roleId}`) ? t(`users.roleNames.${r.roleId}`) : r.name)
const roleItems = computed(() => [...props.roles].sort((a, b) => a.escalationLevel - b.escalationLevel).map(r => ({
  value: r.roleId, title: roleLabel(r),
  subtitle: `${t('users.level', { n: r.escalationLevel })} · ` + (r.permissions.map(p => t(`users.permissions.${p.replace('.', '_')}.title`)).join(' · ') || t('users.readOnlyRole')),
})))
const lineItems = computed(() => [...props.lines]
  .sort((a, b) => a.areaId.localeCompare(b.areaId) || a.name.localeCompare(b.name))
  .map(l => ({ value: l.lineId, title: l.name, subtitle: l.areaId })))

const usernameRule = (v: string) => USERNAME_PATTERN.test(v) || t('users.rules.username')
const passwordRule = (v: string) => v.length >= PASSWORD_MIN || t('users.rules.password', { n: PASSWORD_MIN })
const emailRule = (v: string) => !v || EMAIL_PATTERN.test(v) || t('users.rules.email')
const badgeRule = (v: string) => !v || BADGE_PATTERN.test(v) || t('users.rules.badge')
const valid = computed(() => form.displayName.trim() && form.roleId && badgeRule(form.badgeId) === true && emailRule(form.email) === true
  && (!isNew.value || (usernameRule(form.username) === true && passwordRule(form.password) === true)))

const { copy, copied } = useClipboard({ legacy: true })

async function save() {
  saving.value = true
  error.value = null
  try {
    const saved = await api.saveUser({
      userId: props.user?.userId, username: form.username.trim().toLowerCase(), displayName: form.displayName,
      employeeNumber: form.employeeNumber || null, email: form.email || null, badgeId: form.badgeId || null, roleId: form.roleId, allLines: form.allLines,
      lines: form.allLines ? [] : form.lines, active: form.active, password: isNew.value ? form.password : undefined,
    })
    emit('saved', saved, isNew.value)
    open.value = false
  }
  catch (err) {
    error.value = toEpsError(err)
  }
  finally {
    saving.value = false
  }
}
</script>

<template>
  <AppFormDialog
    v-model="open"
    :title="isNew ? t('users.newUser') : t('users.editUser')"
    :subtitle="isNew ? t('users.newUserHint') : user?.username"
    :icon="isNew ? 'mdi-account-plus-outline' : 'mdi-account-edit-outline'"
    :confirm-text="isNew ? t('users.create') : t('common.save')"
    :confirm-disabled="!valid"
    :loading="saving"
    :error="error"
    max-width="520"
    @confirm="save"
  >
    <div class="user-form">
      <v-text-field v-model="form.displayName" :label="t('users.field.displayName')" autofocus hide-details="auto" />
      <div class="user-form__row">
        <v-text-field
          v-if="isNew"
          v-model.trim="form.username"
          :label="t('users.field.username')"
          :rules="[usernameRule]"
          prepend-inner-icon="mdi-at"
          autocomplete="off"
          hide-details="auto"
          @update:model-value="usernameTouched = true"
        />
        <v-text-field v-model.trim="form.employeeNumber" :label="t('common.optional', { label: t('users.field.employee') })" hide-details />
      </div>

      <v-text-field
        v-model.trim="form.email"
        :label="t('common.optional', { label: t('users.field.email') })"
        :rules="[emailRule]"
        type="email"
        prepend-inner-icon="mdi-email-outline"
        autocomplete="off"
        hide-details="auto"
      />

      <!-- El lector RFID escribe el id y Enter: Enter aquí no envía el formulario -->
      <v-text-field
        v-model.trim="form.badgeId"
        :label="t('common.optional', { label: t('users.field.badge') })"
        :rules="[badgeRule]"
        :hint="t('users.badgeHint')"
        persistent-hint
        prepend-inner-icon="mdi-card-account-details-outline"
        clearable
        autocomplete="off"
        class="user-form__mono"
        @keydown.enter.prevent.stop
      />

      <v-select v-model="form.roleId" :items="roleItems" :label="t('users.field.role')" hide-details>
        <template #item="{ props: itemProps, item }">
          <v-list-item v-bind="itemProps" :subtitle="item.subtitle" />
        </template>
      </v-select>

      <div class="user-form__lines">
        <div class="user-form__label">
          {{ t('users.field.lines') }}
          <v-switch v-model="form.allLines" :label="t('users.allLines')" color="primary" density="compact" hide-details />
        </div>
        <v-autocomplete
          v-if="!form.allLines"
          v-model="form.lines"
          :items="lineItems"
          :placeholder="t('users.field.linesPlaceholder')"
          :hint="form.lines.length ? undefined : t('users.noLinesHint')"
          persistent-hint
          multiple
          chips
          closable-chips
          clearable
        >
          <template #item="{ props: itemProps, item }">
            <v-list-item v-bind="itemProps" :subtitle="item.subtitle">
              <template #prepend="{ isSelected }">
                <v-checkbox-btn :model-value="isSelected" density="compact" />
              </template>
            </v-list-item>
          </template>
        </v-autocomplete>
      </div>

      <v-text-field
        v-if="isNew"
        v-model="form.password"
        :label="t('users.field.tempPassword')"
        :rules="[passwordRule]"
        :hint="t('users.tempPasswordHint')"
        persistent-hint
        prepend-inner-icon="mdi-key-outline"
        class="user-form__password"
        autocomplete="new-password"
      >
        <template #append-inner>
          <v-icon v-tooltip:top="t('users.generate')" icon="mdi-refresh" size="18" :aria-label="t('users.generate')" @click="form.password = temporaryPassword()" />
          <v-icon v-tooltip:top="copied ? t('users.copied') : t('users.copy')" :icon="copied ? 'mdi-check' : 'mdi-content-copy'" size="18" class="ms-2" :aria-label="t('users.copy')" @click="copy(form.password)" />
        </template>
      </v-text-field>

      <v-switch v-if="!isNew" v-model="form.active" :label="t('users.status.active')" color="success" density="compact" hide-details />
    </div>
  </AppFormDialog>
</template>

<style scoped>
.user-form {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.user-form__row {
  display: flex;
  gap: 12px;
}

.user-form__row > * {
  flex: 1 1 0;
}

.user-form__label {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 4px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.user-form__label :deep(.v-switch) {
  flex: 0 0 auto;
}

.user-form__label :deep(.v-selection-control) {
  min-height: 24px;
}

.user-form__password :deep(input),
.user-form__mono :deep(input) {
  font-family: ui-monospace, monospace;
  letter-spacing: 0.04em;
}
</style>
