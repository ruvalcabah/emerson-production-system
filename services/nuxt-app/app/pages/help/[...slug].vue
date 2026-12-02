<!-- Documentación (/help/**): páginas Markdown de content/, con su índice a la izquierda -->
<script setup lang="ts">
import type { ContentNavigationItem } from '@nuxt/content'
import { useDisplay } from 'vuetify'

const route = useRoute()
const { mdAndUp } = useDisplay()

// Índice de la documentación (árbol de carpetas y páginas de content/)
const { data: navigation } = await useAsyncData('help-navigation', () => queryCollectionNavigation('docs'))

// Página actual; /help/ y /help son la misma
const path = computed(() => route.path.replace(/\/$/, '') || helpPath)
const { data: page } = await useAsyncData(() => `help-page:${path.value}`, () => queryCollection('docs').path(path.value).first(), { watch: [path] })

// Árbol aplanado para el índice (con sangría por nivel)
interface FlatItem { title: string, path: string, depth: number, isFolder: boolean }
function flatten(items: ContentNavigationItem[] = [], depth = 0): FlatItem[] {
  return items.flatMap(item => [
    { title: item.title, path: item.path, depth, isFolder: !!item.children?.length },
    ...flatten(item.children, depth + 1),
  ])
}
// La raíz /help es el propio índice: se muestran sus hijos. Una sola entrada por ruta: la página índice de una
// carpeta (p. ej. 2.runbook/1.index.md) comparte ruta con la carpeta, y la portada (/help) ya es la primera entrada
// "Ayuda"; sin esto aparecían duplicadas y ambas marcadas como activas.
const items = computed(() => {
  const seen = new Set<string>([helpPath])
  return flatten(navigation.value?.[0]?.children ?? navigation.value ?? []).filter((item) => {
    if (seen.has(item.path)) return false
    seen.add(item.path)
    return true
  })
})
</script>

<template>
  <v-row>
    <v-col v-if="mdAndUp" cols="12" md="3" lg="2">
      <v-list nav density="compact" class="help-nav">
        <v-list-item :to="helpPath" exact prepend-icon="mdi-book-open-variant-outline" :title="$t('nav.help')" />
        <v-list-item
          v-for="item in items"
          :key="item.path"
          :to="item.path"
          exact
          :title="item.title"
          :style="{ paddingInlineStart: `${16 + item.depth * 16}px` }"
          :class="{ 'font-weight-bold': item.isFolder }"
        />
        <v-list-item :to="`${helpPath}/api`" prepend-icon="mdi-api" :title="$t('nav.apiDocs')" />
      </v-list>
    </v-col>

    <v-col cols="12" md="9" lg="10">
      <v-card variant="flat" class="border pa-4 pa-md-6">
        <ContentRenderer v-if="page" :value="page" class="help-body" />
        <v-alert v-else type="warning" variant="tonal" :title="$t('help.notFound')">
          {{ $t('help.notFoundText') }} <code>{{ path }}</code>.
          <NuxtLink :to="helpPath">
            {{ $t('help.back') }}
          </NuxtLink>
        </v-alert>
      </v-card>
    </v-col>
  </v-row>
</template>

<style scoped>
.help-nav {
  position: sticky;
  top: 88px;
  background: transparent;
}

/* Vuetify quita los estilos base de HTML: se reponen para el texto Markdown */
.help-body {
  line-height: 1.6;
  max-width: 960px;
}

.help-body :deep(h1) { font-size: 1.75rem; font-weight: 700; margin: 0 0 1rem; }
.help-body :deep(h2) { font-size: 1.375rem; font-weight: 700; margin: 2rem 0 0.75rem; }
.help-body :deep(h3) { font-size: 1.125rem; font-weight: 600; margin: 1.5rem 0 0.5rem; }
.help-body :deep(h2 a), .help-body :deep(h3 a) { color: inherit; text-decoration: none; }
.help-body :deep(p), .help-body :deep(ul), .help-body :deep(ol), .help-body :deep(pre), .help-body :deep(table) { margin-bottom: 1rem; }
.help-body :deep(ul), .help-body :deep(ol) { padding-inline-start: 1.5rem; }
.help-body :deep(a) { color: rgb(var(--v-theme-primary)); }

.help-body :deep(code) {
  font-family: 'IBM Plex Mono', Consolas, monospace;
  font-size: 0.875em;
  background: rgba(var(--v-theme-on-surface), 0.06);
  border-radius: 4px;
  padding: 0.1em 0.35em;
}

.help-body :deep(pre) {
  background: rgba(var(--v-theme-on-surface), 0.06);
  border-radius: 6px;
  padding: 0.75rem 1rem;
  overflow-x: auto;
}

.help-body :deep(pre code) { background: none; padding: 0; }
.help-body :deep(table) { border-collapse: collapse; display: block; overflow-x: auto; }
.help-body :deep(th), .help-body :deep(td) { border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity)); padding: 0.4rem 0.75rem; text-align: start; }
.help-body :deep(blockquote) { border-inline-start: 4px solid rgb(var(--v-theme-primary)); padding-inline-start: 1rem; opacity: 0.85; }
</style>