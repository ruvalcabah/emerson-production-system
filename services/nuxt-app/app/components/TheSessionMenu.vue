<!-- Sesión (barra superior). Sin sesión se trabaja como operador. Inician sesión los usuarios de la gestión de
     usuarios (supervisores, gerentes, leads, técnicos…) con usuario y contraseña o con su gafete RFID, y el admin del
     desarrollador. Con sesión: quién es, rol, líneas, gestión de usuarios (si tiene el permiso), cambiar contraseña y
     cerrar sesión. Con contraseña temporal se pide cambiarla antes de seguir. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const session = useSessionStore()
const { toast } = useAlert()
const { t, te } = useI18n()
const { public: config } = useRuntimeConfig()
const { operation } = useStation()

const menuOpen = ref(false)
const name = computed(() => session.displayName ?? '')
const initials = computed(() => name.value.replace(/[^\p{L}\p{N}]/gu, ' ').trim().split(/\s+/).map(part => part[0]).join('').slice(0, 2).toUpperCase() || 'A')
const roleText = computed(() => {
  if (session.isAdmin) return t('session.admin')
  const id = session.effective.roleId
  if (id && te(`users.roleNames.${id}`)) return t(`users.roleNames.${id}`)
  return session.effective.roleName ?? ''
})
/** Líneas de la sesión: null = todas */
const lines = computed(() => (session.isSignedIn && !session.isAdmin ? session.effective.lines : undefined))
const tooltip = computed(() => (session.isSignedIn ? t('session.tooltipUser', { user: name.value, role: roleText.value }) : t('session.tooltipOperator')))
const usersPath = computed(() => modulePath(operation.value || String(config.operation || ''), 'users'))

// Inicio de sesión: usuario y contraseña, o gafete RFID (el lector escribe el id y Enter, como un teclado)
const loginOpen = ref(false)
const mode = ref<'password' | 'badge'>('password')
const form = reactive({ user: '', password: '', badge: '' })
const showPassword = ref(false)
const loginError = ref<EpsError | null>(null)
const loggingIn = ref(false)
const badgeField = ref<{ focus: () => void } | null>(null)

function openLogin() {
  menuOpen.value = false
  Object.assign(form, { user: '', password: '', badge: '' })
  loginError.value = null
  showPassword.value = false
  loginOpen.value = true
}
watch(mode, (value) => {
  loginError.value = null
  if (value === 'badge') nextTick(() => badgeField.value?.focus())
})

const canSubmit = computed(() => (mode.value === 'badge' ? form.badge.trim().length >= 4 : Boolean(form.user.trim() && form.password)))

async function submitLogin() {
  loggingIn.value = true
  loginError.value = null
  try {
    if (mode.value === 'badge') await session.loginBadge(form.badge.trim())
    else await session.login(form.user.trim(), form.password)
    loginOpen.value = false
    toast(t('session.signedIn', { user: session.displayName }))
  }
  catch (err) {
    loginError.value = toEpsError(err)
    if (mode.value === 'badge') nextTick(() => badgeField.value?.focus())
  }
  finally {
    form.password = ''
    form.badge = ''
    loggingIn.value = false
  }
}

// Cambio de contraseña (obligatorio con contraseña temporal)
const passwordOpen = ref(false)
const forcedPassword = computed(() => session.info.role === 'user' && session.info.mustChangePassword)
watch(forcedPassword, (forced) => {
  if (forced) passwordOpen.value = true
}, { immediate: true })

async function logout() {
  menuOpen.value = false
  passwordOpen.value = false
  await session.logout()
  toast(t('session.signedOut'))
}
</script>

<template>
  <v-menu v-model="menuOpen" location="bottom end" offset="6">
    <template #activator="{ props: activator }">
      <v-btn v-tooltip:bottom="{ text: tooltip, disabled: menuOpen }" v-bind="activator" icon variant="text" :aria-label="tooltip">
        <v-avatar v-if="session.isSignedIn" :color="session.isAdmin ? 'warning' : 'surface'" size="30" class="session__initials">
          {{ initials }}
        </v-avatar>
        <v-icon v-else icon="mdi-account-circle-outline" />
      </v-btn>
    </template>

    <v-card width="288" rounded="lg" class="session">
      <div class="session__head">
        <v-avatar :color="session.isSignedIn ? (session.isAdmin ? 'warning' : 'primary') : 'surface-variant'" size="40" class="session__initials">
          <span v-if="session.isSignedIn">{{ initials }}</span>
          <v-icon v-else icon="mdi-account-outline" size="22" />
        </v-avatar>
        <div class="min-w-0 flex-grow-1">
          <div class="session__name text-truncate">
            {{ session.isSignedIn ? name : t('session.operator') }}
          </div>
          <div class="session__sub text-truncate">
            {{ session.isSignedIn ? session.user : t('session.operatorHint') }}
          </div>
        </div>
        <v-chip v-if="session.isSignedIn" :color="session.isAdmin ? 'warning' : 'primary'" variant="tonal" label class="flex-shrink-0">
          {{ roleText }}
        </v-chip>
      </div>

      <div v-if="lines !== undefined" class="session__lines">
        <v-icon icon="mdi-factory" size="14" />
        <span v-if="lines === null">{{ t('users.allLines') }}</span>
        <span v-else-if="!lines.length">{{ t('users.noLines') }}</span>
        <template v-else>
          <v-chip v-for="l in lines.slice(0, 3)" :key="l" variant="outlined" label>
            {{ l }}
          </v-chip>
          <span v-if="lines.length > 3" v-tooltip:top="lines.slice(3).join(', ')">+{{ lines.length - 3 }}</span>
        </template>
      </div>

      <v-divider />
      <v-list density="compact" nav class="session__list">
        <template v-if="session.isSignedIn">
          <v-list-item v-if="session.can('users.manage')" prepend-icon="mdi-account-group-outline" :title="t('modules.users.title')" :to="usersPath" @click="menuOpen = false" />
          <v-list-item v-if="session.info.role === 'user'" prepend-icon="mdi-key-outline" :title="t('session.changePassword')" @click="menuOpen = false; passwordOpen = true" />
          <v-list-item prepend-icon="mdi-logout" :title="t('session.signOut')" base-color="error" @click="logout" />
        </template>
        <v-list-item v-else prepend-icon="mdi-login" :title="t('session.signIn')" @click="openLogin" />
      </v-list>
      <div v-if="session.isSignedIn" class="session__notice">
        <v-icon icon="mdi-timer-sand" size="13" />
        <span>{{ t('session.idleNotice') }}</span>
      </div>
    </v-card>
  </v-menu>

  <AppFormDialog
    v-model="loginOpen"
    :title="t('session.signIn')"
    :subtitle="t('session.dialogSubtitle')"
    icon="mdi-shield-account-outline"
    :confirm-text="t('session.enter')"
    :confirm-disabled="!canSubmit"
    :loading="loggingIn"
    :error="loginError"
    max-width="400"
    @confirm="submitLogin"
  >
    <v-btn-toggle v-model="mode" mandatory divided density="compact" variant="outlined" color="primary" class="login__modes">
      <v-btn value="password" prepend-icon="mdi-form-textbox-password">
        {{ t('session.modePassword') }}
      </v-btn>
      <v-btn value="badge" prepend-icon="mdi-card-account-details-outline">
        {{ t('session.modeBadge') }}
      </v-btn>
    </v-btn-toggle>

    <div v-if="mode === 'password'" class="d-flex flex-column ga-4">
      <v-text-field
        v-model="form.user"
        :label="t('session.user')"
        prepend-inner-icon="mdi-account-outline"
        autocomplete="username"
        hide-details
        autofocus
      />
      <v-text-field
        v-model="form.password"
        :label="t('session.password')"
        prepend-inner-icon="mdi-lock-outline"
        :type="showPassword ? 'text' : 'password'"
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

    <div v-else class="login__badge">
      <v-avatar color="primary" variant="tonal" size="56">
        <v-icon icon="mdi-contactless-payment-circle-outline" size="32" />
      </v-avatar>
      <div class="login__badge-text">
        {{ t('session.badgeHint') }}
      </div>
      <v-text-field
        ref="badgeField"
        v-model="form.badge"
        :label="t('session.badge')"
        prepend-inner-icon="mdi-card-account-details-outline"
        type="password"
        autocomplete="off"
        hide-details
        autofocus
        class="login__badge-field"
      />
    </div>
  </AppFormDialog>

  <SessionPasswordDialog v-model="passwordOpen" :forced="forcedPassword" @sign-out="logout" />
</template>

<style scoped>
/* Escala de menú de panel de administración: nombre 14 px, textos secundarios 12 px, íconos 20 px */
.session__head {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 14px 14px 12px 16px;
}

.session__name {
  font-size: 0.875rem;
  font-weight: 600;
  line-height: 1.3;
}

.session__sub {
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.session__initials {
  font-size: 0.8125rem;
  font-weight: 700;
  letter-spacing: 0.02em;
}

.session__lines {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 4px;
  margin: -2px 16px 12px 68px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.session__list {
  padding: 6px;
}

.session__list :deep(.v-list-item) {
  min-height: 34px;
  border-radius: 6px;
}

.session__list :deep(.v-list-item-title) {
  font-size: 0.875rem;
}

.session__list :deep(.v-list-item__prepend .v-icon) {
  font-size: 18px;
}

.session__list :deep(.v-list-item__spacer) {
  width: 12px;
}

.session__notice {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 8px 16px;
  border-top: thin solid rgba(var(--v-border-color), var(--v-border-opacity));
  font-size: 0.6875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.login__modes {
  display: flex;
  width: 100%;
  margin-bottom: 16px;
}

.login__modes > .v-btn {
  flex: 1 1 0;
}

.login__badge {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 10px;
  padding: 4px 0 2px;
}

.login__badge-text {
  font-size: 0.8125rem;
  text-align: center;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.login__badge-field {
  width: 100%;
}
</style>
