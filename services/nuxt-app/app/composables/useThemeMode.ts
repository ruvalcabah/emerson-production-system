import { useAppStore } from '~/stores/app'

// Tema claro / oscuro de la app (se recuerda en el store persistido)
export function useThemeMode() {
  const appStore = useAppStore()

  const theme = computed(() => appStore.theme)
  const isDark = computed({
    get: () => appStore.theme === 'dark',
    set: (value: boolean) => { appStore.theme = value ? 'dark' : 'light' },
  })

  function toggle() {
    isDark.value = !isDark.value
  }

  return { theme, isDark, toggle }
}
