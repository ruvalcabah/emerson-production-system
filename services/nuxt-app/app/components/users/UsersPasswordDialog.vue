<!-- Restablecer contraseña: el gestor da una contraseña temporal (generada) que el usuario cambia al entrar.
     También quita el bloqueo por intentos fallidos. -->
<script setup lang="ts">
import { useClipboard } from '@vueuse/core'

const open = defineModel<boolean>({ required: true })
const props = defineProps<{ user: AppUser | null }>()
const emit = defineEmits<{ reset: [user: AppUser] }>()

const api = useUsersApi()
const { t } = useI18n()
const { toast } = useAlert()
const { copy, copied } = useClipboard({ legacy: true })

const password = ref('')
const saving = ref(false)
const error = ref<EpsError | null>(null)
watch(open, (isOpen) => {
  if (!isOpen) return
  password.value = temporaryPassword()
  error.value = null
})
const passwordRule = (v: string) => v.length >= PASSWORD_MIN || t('users.rules.password', { n: PASSWORD_MIN })

async function save() {
  if (!props.user) return
  saving.value = true
  error.value = null
  try {
    const user = await api.resetPassword(props.user.userId, password.value)
    emit('reset', user)
    open.value = false
    toast(t('users.passwordReset', { user: user.username }))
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
    :title="t('users.resetPassword')"
    :subtitle="user ? `${user.displayName} · ${user.username}` : undefined"
    icon="mdi-lock-reset"
    color="warning"
    :confirm-text="t('users.reset')"
    :confirm-disabled="passwordRule(password) !== true"
    :loading="saving"
    :error="error"
    max-width="440"
    @confirm="save"
  >
    <v-text-field
      v-model="password"
      :label="t('users.field.tempPassword')"
      :rules="[passwordRule]"
      :hint="t('users.resetHint')"
      persistent-hint
      prepend-inner-icon="mdi-key-outline"
      class="reset__password"
      autocomplete="new-password"
    >
      <template #append-inner>
        <v-icon v-tooltip:top="t('users.generate')" icon="mdi-refresh" size="18" :aria-label="t('users.generate')" @click="password = temporaryPassword()" />
        <v-icon v-tooltip:top="copied ? t('users.copied') : t('users.copy')" :icon="copied ? 'mdi-check' : 'mdi-content-copy'" size="18" class="ms-2" :aria-label="t('users.copy')" @click="copy(password)" />
      </template>
    </v-text-field>
  </AppFormDialog>
</template>

<style scoped>
.reset__password :deep(input) {
  font-family: ui-monospace, monospace;
  letter-spacing: 0.04em;
}
</style>
