import { useDisplay } from 'vuetify'
import { useAppStore } from '~/stores/app'

// Menú lateral, compartido por el layout, la barra superior y el propio menú.
// - Escritorio (lg+, 1280 px): se muestra junto al contenido; el estado se recuerda (store persistido).
// - Tablet y celular: se abre encima del contenido; siempre inicia cerrado.
export function useAppNav() {
  const appStore = useAppStore()
  const { lgAndUp: isDesktop } = useDisplay()
  const mobileOpen = useState('app-nav-mobile-open', () => false)

  const open = computed({
    get: () => (isDesktop.value ? appStore.navOpen : mobileOpen.value),
    set: (value: boolean) => {
      if (isDesktop.value) appStore.navOpen = value
      else mobileOpen.value = value
    },
  })

  function toggle() {
    open.value = !open.value
  }

  /** En tablet y celular el menú se cierra al navegar */
  function closeOnMobile() {
    if (!isDesktop.value) mobileOpen.value = false
  }

  return { open, isDesktop, toggle, closeOnMobile }
}
