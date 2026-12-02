<!-- Sesión (barra superior). Sin sesión se trabaja como operador; desde el panel se inicia sesión de admin.
     Con sesión de admin: quién es, aviso de cierre por inactividad (4 h) y cerrar sesión. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const session = useSessionStore()
const { toast } = useAlert()
const { t } = useI18n()

const menuOpen = ref(false)
const initials = computed(() => (session.user ?? '').replace(/[^A-Za-z0-9]/g, ' ').trim().split(/\s+/).map(part => part[0]).join('').slice(0, 2).toUpperCase() || 'A')
const tooltip = computed(() => (session.isAdmin ? t('session.tooltipAdmin', { user: session.user }) : t('session.tooltipOperator')))

// Inicio de sesión
const loginOpen = ref(false)
const form = reactive({ user: '', password: '' })
const showPassword = ref(false)
const loginError = ref<EpsError | null>(null)
const loggingIn = ref(false)

function openLogin() {
  menuOpen.value = false
  Object.assign(form, { user: '', password: '' })
  loginError.value = null
  showPassword.value = false
  loginOpen.value = true
}

async function submitLogin() {
  loggingIn.value = true
  loginError.value = null
  try {
    await session.login(form.user.trim(), form.password)
    loginOpen.value = false
    toast(t('session.signedIn', { user: session.user }))
  }
  catch (err) {
    loginError.value = toEpsError(err)
  }
  finally {
    form.password = ''
    loggingIn.value = false
  }
}

async function logout() {
  menuOpen.value = false
  await session.logout()
  toast(t('session.signedOut'))
}
</script>

<template>
  <v-menu v-model="menuOpen" location="bottom end" offset="4">
    <template #activator="{ props: activator }">
      <v-btn v-tooltip:bottom="{ text: tooltip, disabled: menuOpen }" v-bind="activator" icon variant="text" :aria-label="tooltip">
        <v-avatar v-if="session.isAdmin" color="warning" size="30" class="session__initials">
          {{ initials }}
        </v-avatar>
        <v-icon v-else icon="mdi-account-circle-outline" />
      </v-btn>
    </template>

    <v-card width="260" rounded="lg" class="session">
      <div class="session__head">
        <v-avatar :color="session.isAdmin ? 'warning' : 'surface-variant'" size="34" :class="{ session__initials: session.isAdmin }">
          <span v-if="session.isAdmin">{{ initials }}</span>
          <v-icon v-else icon="mdi-account-outline" />
        </v-avatar>
        <div class="min-w-0">
          <div class="session__name text-truncate">
            {{ session.isAdmin ? session.user : t('session.operator') }}
          </div>
          <div class="session__role">
            {{ session.isAdmin ? t('session.admin') : t('session.operatorHint') }}
          </div>
        </div>
      </div>

      <div v-if="session.isAdmin" class="session__notice">
        <v-icon icon="mdi-timer-sand" size="16" />
        <span>{{ t('session.idleNotice') }}</span>
      </div>

      <v-divider />
      <v-list density="compact" class="py-1">
        <v-list-item v-if="session.isAdmin" prepend-icon="mdi-logout" :title="t('session.signOut')" base-color="error" @click="logout" />
        <v-list-item v-else prepend-icon="mdi-login" :title="t('session.signInAdmin')" @click="openLogin" />
      </v-list>
    </v-card>
  </v-menu>

  <AppFormDialog
    v-model="loginOpen"
    :title="t('session.signIn')"
    :subtitle="t('session.dialogSubtitle')"
    icon="mdi-shield-account-outline"
    :confirm-text="t('session.enter')"
    :confirm-disabled="!form.user.trim() || !form.password"
    :loading="loggingIn"
    :error="loginError"
    max-width="420"
    @confirm="submitLogin"
  >
    <div class="d-flex flex-column ga-4">
      <v-text-field
        v-model="form.user"
        :label="t('session.user')"
        prepend-inner-icon="mdi-account-outline"
        variant="outlined"
        autocomplete="username"
        hide-details
        autofocus
      />
      <v-text-field
        v-model="form.password"
        :label="t('session.password')"
        prepend-inner-icon="mdi-lock-outline"
        :type="showPassword ? 'text' : 'password'"
        variant="outlined"
        autocomplete="current-password"
        hide-details
      >
        <template #append-inner>
          <v-icon
            v-tooltip:top="showPassword ? t('session.hidePassword') : t('session.showPassword')"
            :icon="showPassword ? 'mdi-eye-off-outline' : 'mdi-eye-outline'"
            :aria-label="showPassword ? t('session.hidePassword') : t('session.showPassword')"
            @click="showPassword = !showPassword"
          />
        </template>
      </v-text-field>
    </div>
  </AppFormDialog>
</template>

<style scoped>
/* Escala de menú de panel de administración: nombre 14 px, textos secundarios 12 px, íconos 20 px */
.session__head {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 12px 16px;
}

.session__name {
  font-size: 0.875rem;
  font-weight: 600;
  line-height: 1.3;
}

.session__role {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.session :deep(.v-list-item) {
  min-height: 36px;
}

.session :deep(.v-list-item-title) {
  font-size: 0.875rem;
}

.session :deep(.v-list-item__prepend .v-icon) {
  font-size: 20px;
}

.session :deep(.v-list-item__spacer) {
  width: 12px;
}

.session__initials {
  font-size: 0.8125rem;
  font-weight: 700;
  color: rgb(var(--v-theme-on-warning));
}

.session__notice {
  display: flex;
  align-items: center;
  gap: 6px;
  margin: 0 16px 10px;
  font-size: 0.6875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}
</style>
