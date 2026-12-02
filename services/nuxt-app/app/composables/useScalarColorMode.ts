import type { ThemeName } from '~/stores/app'

// La referencia de la API (Scalar, /help/api) sigue el tema de la app; su propio switch está oculto (nuxt.config.ts).
// Scalar toma el modo de las clases light-mode / dark-mode del <body> y lo recuerda en localStorage "colorMode".
export function useScalarColorMode(theme: Ref<ThemeName>) {
  watch(theme, (value) => {
    try {
      localStorage.setItem('colorMode', value)
    }
    catch {
      // Sin localStorage (modo privado): basta con las clases del body
    }
    document.body.classList.toggle('dark-mode', value === 'dark')
    document.body.classList.toggle('light-mode', value === 'light')
  }, { immediate: true })
}
