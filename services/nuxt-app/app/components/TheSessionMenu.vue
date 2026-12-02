<!-- Sesión (barra superior): sin sesión se trabaja como operador; el ícono abre el inicio de sesión.
     Con sesión de admin muestra quién es, hasta cuándo dura sin actividad y la opción de cerrar sesión. -->
<script setup lang="ts">
import { useSessionStore } from '~/stores/session'

const session = useSessionStore()
const { toast } = useAlert()

// Inicio de sesión
const loginOpen = ref(false)
const form = reactive({ user: '', password: '' })
const showPassword = ref(false)
const loginError = ref<EpsError | null>(null)
const loggingIn = ref(false)

function openLogin() {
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
    toast(`Sesión iniciada: ${session.user}`)
  }
  catch (err) {
    loginError.value = toEpsError(err)
  }
  finally {
    form.password = ''
    loggingIn.value = false
  }
}

// Sesión de admin
const menuOpen = ref(false)
const expiresText = computed(() => (session.expiresAt ? formatShortTime(new Date(session.expiresAt)) : ''))
async function logout() {
  menuOpen.value = false
  await session.logout()
  toast('Sesión cerrada')
}
</script>

<template>
  <v-btn
    v-if="!session.isAdmin"
    icon
    variant="text"
    title="Iniciar sesión (operador)"
    aria-label="Iniciar sesión"
    @click="openLogin"
  >
    <v-icon icon="mdi-account-circle-outline" />
  </v-btn>

  <v-menu v-else v-model="menuOpen" location="bottom end" :close-on-content-click="false">
    <template #activator="{ props: activator }">
      <v-btn v-bind="activator" icon variant="text" title="Sesión de administrador" aria-label="Sesión de administrador">
        <v-badge dot color="warning" offset-x="2" offset-y="2">
          <v-icon icon="mdi-shield-account-outline" />
        </v-badge>
      </v-btn>
    </template>
    <v-card min-width="280" rounded="lg">
      <v-list density="comfortable">
        <v-list-item :title="session.user ?? ''" subtitle="Administrador" prepend-icon="mdi-shield-account-outline" />
      </v-list>
      <v-divider />
      <v-card-text class="text-body-small text-medium-emphasis">
        Se cierra a las {{ expiresText }} si no hay actividad (4 h); cada interacción la extiende.
      </v-card-text>
      <v-divider />
      <v-card-actions>
        <v-spacer />
        <v-btn color="error" variant="text" prepend-icon="mdi-logout" @click="logout">
          Cerrar sesión
        </v-btn>
      </v-card-actions>
    </v-card>
  </v-menu>

  <AppFormDialog
    v-model="loginOpen"
    title="Iniciar sesión"
    subtitle="Sin sesión se trabaja como operador"
    icon="mdi-account-circle-outline"
    confirm-text="Entrar"
    :confirm-disabled="!form.user.trim() || !form.password"
    :loading="loggingIn"
    :error="loginError"
    max-width="420"
    @confirm="submitLogin"
  >
    <div class="d-flex flex-column ga-4">
      <v-text-field
        v-model="form.user"
        label="Usuario"
        prepend-inner-icon="mdi-account-outline"
        variant="outlined"
        autocomplete="username"
        hide-details
        autofocus
      />
      <v-text-field
        v-model="form.password"
        label="Contraseña"
        prepend-inner-icon="mdi-lock-outline"
        :append-inner-icon="showPassword ? 'mdi-eye-off-outline' : 'mdi-eye-outline'"
        :type="showPassword ? 'text' : 'password'"
        variant="outlined"
        autocomplete="current-password"
        hide-details
        @click:append-inner="showPassword = !showPassword"
      />
    </div>
  </AppFormDialog>
</template>
