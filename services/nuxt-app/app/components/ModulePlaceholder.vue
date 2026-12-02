<!-- Página provisional de un módulo registrado que aún no se construye: qué hará y en qué estado está.
     <ModulePlaceholder module-id="site-map" icon="mdi-floor-plan" status-key="placeholders.siteMap.status" :features="[...]" /> -->
<script setup lang="ts">
defineProps<{
  moduleId: string
  icon: string
  /** Clave i18n del estado (p. ej. "Propuesta pendiente de aprobación") */
  statusKey: string
  /** Claves i18n de lo que hará el módulo */
  features: string[]
}>()

const { t } = useI18n()
</script>

<template>
  <div>
    <PageHeader :title="t(`modules.${moduleId}.title`)">
      <template #meta>
        <v-chip size="small" color="warning" variant="tonal" label prepend-icon="mdi-progress-wrench">
          {{ t('placeholders.inDesign') }}
        </v-chip>
      </template>
    </PageHeader>

    <v-card variant="flat" class="border placeholder">
      <div class="placeholder__body">
        <v-avatar color="primary" variant="tonal" size="64" rounded="lg">
          <v-icon :icon="icon" size="34" />
        </v-avatar>
        <div class="placeholder__text">
          <div class="text-title-medium font-weight-bold mb-1">
            {{ t(`modules.${moduleId}.description`) }}
          </div>
          <div class="text-body-medium text-medium-emphasis">
            {{ t(statusKey) }}
          </div>
        </div>
      </div>
      <v-divider />
      <v-list density="compact" class="py-2">
        <v-list-subheader>{{ t('placeholders.willDo') }}</v-list-subheader>
        <v-list-item v-for="feature in features" :key="feature" prepend-icon="mdi-check-circle-outline" :title="t(feature)" />
      </v-list>
    </v-card>
  </div>
</template>

<style scoped>
.placeholder__body {
  display: flex;
  align-items: center;
  gap: 20px;
  padding: 24px;
}

.placeholder__text {
  min-width: 0;
  max-width: 720px;
}

.placeholder :deep(.v-list-item-title) {
  font-size: 0.875rem;
  white-space: normal;
}
</style>
