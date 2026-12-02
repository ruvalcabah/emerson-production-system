import type { createVuetify } from 'vuetify'
import { useAppStore, type LocaleCode } from '~/stores/app'

// Idioma de la interfaz: aplica el guardado en las preferencias (Configuración) y cada cambio, en @nuxtjs/i18n y en
// los textos internos de Vuetify. Espera a que ambos plugins estén registrados.
// No bloquea el arranque: setLocale espera al router, que a su vez espera a que terminen los plugins (con await
// aquí la app nunca montaba). La app arranca en español (por defecto) y cambia al idioma guardado al montar.
export default defineNuxtPlugin({
  name: 'eps:locale',
  dependsOn: ['i18n:plugin', 'eps:vuetify'],
  setup(nuxtApp) {
    const appStore = useAppStore()
    const { $i18n } = nuxtApp
    // Instancia que entrega plugins/vuetify.ts (provide: vuetify)
    const $vuetify = nuxtApp.$vuetify as ReturnType<typeof createVuetify>

    function apply(locale: LocaleCode) {
      $vuetify.locale.current.value = locale
      if ($i18n.locale.value !== locale) $i18n.setLocale(locale)
    }

    nuxtApp.hook('app:mounted', () => apply(appStore.locale))
    watch(() => appStore.locale, apply)
  },
})
