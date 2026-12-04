<!-- Alta o cambio de un rol: clave (solo al crear), nombre, descripción y permisos de la interfaz. -->
<script setup lang="ts">
const open = defineModel<boolean>({ required: true })
const props = defineProps<{ role: AppRole | null }>()
const emit = defineEmits<{ saved: [role: AppRole] }>()

const api = useUsersApi()
const { t } = useI18n()

const form = reactive({ roleId: '', name: '', description: '', permissions: [] as Permission[], escalationLevel: 1 })
const saving = ref(false)
const error = ref<EpsError | null>(null)
const isNew = computed(() => !props.role)

watch(open, (isOpen) => {
  if (!isOpen) return
  error.value = null
  const r = props.role
  Object.assign(form, r
    ? {
        roleId: r.roleId,
        name: r.name,
        description: r.description ?? '',
        permissions: [...r.permissions],
        escalationLevel: r.escalationLevel,
      }
    : { roleId: '', name: '', description: '', permissions: [], escalationLevel: 1 })
})

const roleIdRule = (v: string) => ROLE_ID_PATTERN.test(v) || t('users.rules.roleId')
const valid = computed(() => form.name.trim() && (!isNew.value || roleIdRule(form.roleId) === true))

function toggle(p: Permission) {
  form.permissions = form.permissions.includes(p) ? form.permissions.filter(x => x !== p) : ALL_PERMISSIONS.filter(x => x === p || form.permissions.includes(x))
}

async function save() {
  saving.value = true
  error.value = null
  try {
    const saved = await api.saveRole({ roleId: form.roleId.trim().toUpperCase(), name: form.name, description: form.description || null, permissions: form.permissions, escalationLevel: form.escalationLevel })
    emit('saved', saved)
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
    :title="isNew ? t('users.newRole') : t('users.editRole')"
    :subtitle="isNew ? t('users.newRoleHint') : role?.roleId"
    icon="mdi-shield-account-outline"
    :confirm-text="isNew ? t('users.create') : t('common.save')"
    :confirm-disabled="!valid"
    :loading="saving"
    :error="error"
    max-width="480"
    @confirm="save"
  >
    <div class="role-form">
      <div class="role-form__row">
        <v-text-field
          v-if="isNew"
          :model-value="form.roleId"
          :label="t('users.field.roleId')"
          :rules="[roleIdRule]"
          hide-details="auto"
          autofocus
          @update:model-value="(v: string) => form.roleId = v.toUpperCase().replace(/[^A-Z0-9_]/g, '_')"
        />
        <v-text-field v-model="form.name" :label="t('users.field.roleName')" hide-details :autofocus="!isNew" />
      </div>
      <v-text-field v-model="form.description" :label="t('common.optional', { label: t('users.col.description') })" hide-details />

      <div>
        <div class="role-form__label">
          {{ t('users.field.level') }}
        </div>
        <v-btn-toggle v-model="form.escalationLevel" mandatory divided density="compact" variant="outlined" color="primary" class="role-form__levels">
          <v-btn v-for="n in 4" :key="n" :value="n">
            {{ t(`users.levels.${n}`) }}
          </v-btn>
        </v-btn-toggle>
        <div class="role-form__hint mt-1">
          {{ t('users.levelHint') }}
        </div>
      </div>

      <div>
        <div class="role-form__label">
          {{ t('users.col.permissions') }}
        </div>
        <v-list density="compact" class="role-form__perms" lines="two">
          <v-list-item
            v-for="p in ALL_PERMISSIONS"
            :key="p"
            :title="t(`users.permissions.${p.replace('.', '_')}.title`)"
            :subtitle="t(`users.permissions.${p.replace('.', '_')}.description`)"
            @click="toggle(p)"
          >
            <template #prepend>
              <v-checkbox-btn :model-value="form.permissions.includes(p)" density="compact" color="primary" />
            </template>
          </v-list-item>
        </v-list>
        <div v-if="!form.permissions.length" class="role-form__hint">
          {{ t('users.readOnlyRoleHint') }}
        </div>
      </div>
    </div>
  </AppFormDialog>
</template>

<style scoped>
.role-form {
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.role-form__row {
  display: flex;
  gap: 12px;
}

.role-form__row > * {
  flex: 1 1 0;
}

.role-form__label,
.role-form__hint {
  margin-bottom: 4px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.role-form__levels {
  display: flex;
  width: 100%;
}

.role-form__levels > .v-btn {
  flex: 1 1 0;
  font-size: 0.75rem;
}

.role-form__perms {
  padding: 0;
  border: thin solid rgba(var(--v-border-color), var(--v-border-opacity));
  border-radius: 6px;
}

.role-form__perms :deep(.v-list-item) {
  min-height: 44px;
}
</style>
