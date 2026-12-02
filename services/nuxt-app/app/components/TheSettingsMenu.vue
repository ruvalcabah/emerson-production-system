<!-- Configuración de la interfaz (barra superior): idioma, tema, vista del índice de módulos y pantalla completa.
     Lista compacta: una fila por preferencia con su control a la derecha. -->
<script setup lang="ts">
import { useFullscreen } from '@vueuse/core'
import { useAppStore, type LocaleCode } from '~/stores/app'

const appStore = useAppStore()
const { isDark } = useThemeMode()
const { isFullscreen, isSupported: fullscreenSupported, toggle: toggleFullscreen } = useFullscreen()
const { public: config } = useRuntimeConfig()
const { t, locales } = useI18n()

// Tooltip del ícono oculto mientras el panel está abierto (si no, queda encima del panel)
const open = ref(false)
const languages = computed(() => locales.value.map(locale => ({ title: locale.name ?? locale.code, value: locale.code as LocaleCode })))
</script>

<template>
  <v-menu v-model="open" location="bottom end" :close-on-content-click="false" offset="4">
    <template #activator="{ props: activator }">
      <v-btn v-tooltip:bottom="{ text: t('settings.title'), disabled: open }" v-bind="activator" icon variant="text" :aria-label="t('settings.title')">
        <v-icon icon="mdi-cog-outline" />
      </v-btn>
    </template>

    <v-card width="320" rounded="lg" class="settings">
      <div class="settings__title">
        {{ t('settings.title') }}
      </div>
      <v-list density="compact" class="py-0" :lines="false">
        <v-list-item prepend-icon="mdi-translate" :title="t('settings.language')">
          <template #append>
            <v-select
              v-model="appStore.locale"
              :items="languages"
              density="compact"
              variant="plain"
              hide-details
              class="settings__select"
              :aria-label="t('settings.language')"
            />
          </template>
        </v-list-item>

        <v-list-item prepend-icon="mdi-theme-light-dark" :title="t('settings.darkTheme')">
          <template #append>
            <v-switch
              v-model="isDark"
              inset
              hide-details
              density="compact"
              color="primary"
              false-icon="mdi-white-balance-sunny"
              true-icon="mdi-moon-waning-crescent"
              class="settings__switch"
              :aria-label="t('settings.darkTheme')"
            />
          </template>
        </v-list-item>

        <v-list-item prepend-icon="mdi-view-grid-outline" :title="t('settings.modulesView')">
          <template #append>
            <v-btn-toggle v-model="appStore.modulesView" mandatory variant="outlined" color="primary" divided class="settings__toggle">
              <v-btn v-tooltip:bottom="t('settings.cards')" value="cards" :aria-label="t('settings.cards')">
                <v-icon icon="mdi-view-grid-outline" size="18" />
              </v-btn>
              <v-btn v-tooltip:bottom="t('settings.list')" value="list" :aria-label="t('settings.list')">
                <v-icon icon="mdi-view-list-outline" size="18" />
              </v-btn>
            </v-btn-toggle>
          </template>
        </v-list-item>

        <v-list-item v-if="fullscreenSupported" prepend-icon="mdi-fullscreen" :title="t('settings.fullscreen')">
          <template #append>
            <v-switch
              :model-value="isFullscreen"
              inset
              hide-details
              density="compact"
              color="primary"
              class="settings__switch"
              :aria-label="t('settings.fullscreen')"
              @update:model-value="toggleFullscreen()"
            />
          </template>
        </v-list-item>
      </v-list>
      <div class="settings__footer">
        {{ t('settings.version', { version: config.appVersion }) }}
      </div>
    </v-card>
  </v-menu>
</template>

<style scoped>
.settings__title {
  padding: 14px 16px 6px;
  font-size: 0.8125rem;
  font-weight: 600;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.settings :deep(.v-list-item) {
  min-height: 48px;
}

.settings :deep(.v-list-item__spacer) {
  width: 16px;
}

.settings__select {
  width: 110px;
}

.settings__select :deep(.v-field__input) {
  justify-content: flex-end;
  padding-top: 0;
  padding-bottom: 0;
  min-height: 32px;
}

.settings__toggle {
  height: 32px;
}

.settings__toggle .v-btn {
  min-width: 40px;
  padding: 0;
}

.settings__switch {
  flex: 0 0 auto;
}

.settings__footer {
  padding: 8px 16px 12px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-disabled-opacity));
  border-top: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
</style>
