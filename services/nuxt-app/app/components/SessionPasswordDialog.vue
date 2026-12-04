<!-- Cambiar la contraseña propia (usuarios de la base). Con contraseña temporal es obligatorio: cerrar el diálogo
     cierra la sesión. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const open = defineModel<boolean>({ required: true })
const props = defineProps<{ forced: boolean }>()
const emit = defineEmits<{ signOut: [] }>()

const session = useSessionStore()
const { t } = useI18n()
const { toast } = useAlert()

const form = reactive({ current: '', password: '', confirm: '' })
const show = ref(false)
const saving = ref(false)
const error = ref<EpsError | null>(null)

watch(open, (isOpen, wasOpen) => {
  if (isOpen) {
    Object.assign(form, { current: '', password: '', confirm: '' })
    error.value = null
    show.value = false
  }
  else if (wasOpen && props.forced && !saving.value) {
    emit('signOut')
  }
})

const lengthRule = (v: string) => v.length >= PASSWORD_MIN || t('users.rules.password', { n: PASSWORD_MIN })
const matchRule = (v: string) => v === form.password || t('session.passwordMismatch')
const valid = computed(() => form.current && lengthRule(form.password) === true && matchRule(form.confirm) === true)

async function save() {
  saving.value = true
  error.value = null
  try {
    await session.changePassword(form.current, form.password)
    open.value = false
    toast(t('session.passwordChanged'))
  }
  catch (err) {
    error.value = toEpsError(err)
  }
  finally {
    saving.value = false
    form.current = ''
  }
}
</script>

<template>
  <AppFormDialog
    v-model="open"
    :title="t('session.changePassword')"
    :subtitle="forced ? t('session.mustChangeHint') : session.displayName ?? undefined"
    icon="mdi-key-outline"
    :confirm-text="t('common.save')"
    :confirm-disabled="!valid"
    :loading="saving"
    :error="error"
    max-width="420"
    @confirm="save"
  >
    <div class="d-flex flex-column ga-4">
      <v-text-field
        v-model="form.current"
        :label="forced ? t('session.tempPassword') : t('session.currentPassword')"
        :type="show ? 'text' : 'password'"
        prepend-inner-icon="mdi-lock-outline"
        autocomplete="current-password"
        hide-details
        autofocus
      />
      <v-text-field
        v-model="form.password"
        :label="t('session.newPassword')"
        :type="show ? 'text' : 'password'"
        :rules="[lengthRule]"
        prepend-inner-icon="mdi-lock-plus-outline"
        autocomplete="new-password"
        hide-details="auto"
      >
        <template #append-inner>
          <v-icon
            v-tooltip:top="show ? t('session.hidePassword') : t('session.showPassword')"
            :icon="show ? 'mdi-eye-off-outline' : 'mdi-eye-outline'"
            :aria-label="show ? t('session.hidePassword') : t('session.showPassword')"
            @click="show = !show"
          />
        </template>
      </v-text-field>
      <v-text-field
        v-model="form.confirm"
        :label="t('session.confirmPassword')"
        :type="show ? 'text' : 'password'"
        :rules="[matchRule]"
        prepend-inner-icon="mdi-lock-check-outline"
        autocomplete="new-password"
        hide-details="auto"
      />
    </div>
  </AppFormDialog>
</template>
