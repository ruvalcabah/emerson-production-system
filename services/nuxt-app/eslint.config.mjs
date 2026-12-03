// Configuración de ESLint generada por el módulo @nuxt/eslint (se crea en .nuxt/ con nuxt prepare)
import withNuxt from './.nuxt/eslint.config.mjs'

export default withNuxt({
  rules: {
    // Clases de tipografía de Vuetify 3 que no existen en Vuetify 4 (el texto sale a 16 px): usar text-body-small,
    // text-label-small, text-title-*, etc. (escala compacta, CLAUDE.md)
    'vue/no-restricted-class': ['error', '/^text-(caption|overline|h[1-6]|subtitle-[12]|body-[12]|button)$/'],
  },
})
