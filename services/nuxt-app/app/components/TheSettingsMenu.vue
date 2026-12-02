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

    <v-card width="300" rounded="lg" class="settings">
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
/* Escala de menú de panel de administración: opciones 14 px, textos secundarios 12 px, íconos 20 px */
.settings__title {
  padding: 12px 16px 4px;
  font-size: 0.6875rem;
  font-weight: 600;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.settings :deep(.v-list-item) {
  min-height: 40px;
  padding-inline: 16px 12px;
}

.settings :deep(.v-list-item-title) {
  font-size: 0.875rem;
  font-weight: 400;
}

.settings :deep(.v-list-item__prepend .v-icon) {
  font-size: 20px;
}

.settings :deep(.v-list-item__spacer) {
  width: 12px;
}

.settings__select {
  width: 104px;
}

.settings__select :deep(.v-select__selection-text),
.settings__select :deep(input) {
  font-size: 0.875rem;
}

.settings__select :deep(.v-field__input) {
  justify-content: flex-end;
  padding-top: 0;
  padding-bottom: 0;
  min-height: 28px;
}

.settings__toggle {
  height: 28px;
}

.settings__toggle .v-btn {
  min-width: 34px;
  padding: 0;
}

.settings__toggle .v-icon {
  font-size: 16px !important;
}

/* Switch esbelto (riel 36 × 20 px, botón 14 px) en lugar del inset de formularios (52 × 32 px) */
.settings__switch :deep(.v-selection-control) {
  min-height: 28px;
}

.settings__switch :deep(.v-switch__track) {
  height: 20px;
  min-width: 36px;
  width: 36px;
  border-radius: 10px;
}

.settings__switch :deep(.v-switch__thumb) {
  height: 14px;
  width: 14px;
}

.settings__switch :deep(.v-switch__thumb .v-icon) {
  font-size: 10px;
}

/* Recorrido del botón ajustado al riel más corto */
.settings__switch :deep(.v-selection-control .v-selection-control__input) {
  transform: translateX(-8px);
}

.settings__switch :deep(.v-selection-control--dirty .v-selection-control__input) {
  transform: translateX(8px);
}

.settings__switch {
  flex: 0 0 auto;
}

.settings__footer {
  padding: 6px 16px 8px;
  font-size: 0.6875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-disabled-opacity));
  border-top: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
</style>
