import { defineCollection, defineContentConfig } from '@nuxt/content'

// Documentación de EPS: cada archivo .md de content/ es una página bajo /help
// (content/runbook/respaldo.md → /help/runbook/respaldo). El orden lo da el prefijo numérico del nombre (1.xxx.md).
export default defineContentConfig({
  collections: {
    docs: defineCollection({
      type: 'page',
      source: { include: '**/*.md', prefix: '/help' },
    }),
  },
})