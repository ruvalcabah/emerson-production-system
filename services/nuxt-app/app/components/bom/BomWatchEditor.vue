<!-- Lista del visor de un número de parte final (solo admin): orden, nombre corto y quitar; guardar o descartar.
     La selección se hace en la tabla del BOM extendido; aquí se afina y se guarda. -->
<script setup lang="ts">
const items = defineModel<BomWatchItem[]>({ required: true })

defineProps<{
  endItem: string
  dirty: boolean
  saving: boolean
  error: EpsError | null
}>()
const emit = defineEmits<{ save: [], discard: [] }>()
const { t } = useI18n()

function move(index: number, offset: -1 | 1) {
  const next = [...items.value]
  const [item] = next.splice(index, 1)
  next.splice(index + offset, 0, item!)
  items.value = next
}

function remove(index: number) {
  items.value = items.value.filter((_, i) => i !== index)
}

function setLabel(index: number, label: string) {
  items.value = items.value.map((item, i) => (i === index ? { ...item, label: label.trim() || null } : item))
}
</script>

<template>
  <v-card variant="flat" class="border">
    <v-card-item prepend-icon="mdi-format-list-checks" :title="t('bom.editorTitle', { n: items.length })" :subtitle="t('bom.editorFor', { item: endItem })">
      <template #append>
        <v-chip v-if="dirty" size="small" color="warning" variant="tonal" label>
          {{ t('bom.unsaved') }}
        </v-chip>
      </template>
    </v-card-item>
    <v-divider />

    <div v-if="!items.length" class="pa-4 text-body-medium text-medium-emphasis">
      {{ t('bom.editorEmpty') }}
    </div>
    <v-list v-else density="compact" class="py-0">
      <v-list-item v-for="(item, index) in items" :key="item.componentItem" class="watch-item">
        <div class="d-flex align-center ga-2">
          <div class="d-flex flex-column">
            <v-btn v-tooltip:left="t('bom.moveUp')" icon="mdi-chevron-up" size="x-small" variant="text" :disabled="index === 0" :aria-label="t('bom.moveUp')" @click="move(index, -1)" />
            <v-btn v-tooltip:left="t('bom.moveDown')" icon="mdi-chevron-down" size="x-small" variant="text" :disabled="index === items.length - 1" :aria-label="t('bom.moveDown')" @click="move(index, 1)" />
          </div>
          <div class="flex-grow-1 min-w-0">
            <div class="text-body-small text-medium-emphasis">
              {{ item.componentItem }}
            </div>
            <v-text-field
              :model-value="item.label ?? ''"
              :placeholder="t('bom.labelPlaceholder')"
              density="compact"
              variant="underlined"
              hide-details
              @update:model-value="setLabel(index, $event)"
            />
          </div>
          <v-btn v-tooltip:left="t('bom.remove', { item: item.componentItem })" icon="mdi-close" size="small" variant="text" :aria-label="t('bom.remove', { item: item.componentItem })" @click="remove(index)" />
        </div>
      </v-list-item>
    </v-list>

    <EpsErrorAlert v-if="error" :error="error" class="ma-4" />
    <v-divider />
    <v-card-actions class="px-4">
      <v-spacer />
      <v-btn variant="text" :disabled="!dirty || saving" @click="emit('discard')">
        {{ t('common.discard') }}
      </v-btn>
      <v-btn color="primary" variant="flat" prepend-icon="mdi-content-save-outline" :loading="saving" :disabled="!dirty" @click="emit('save')">
        {{ t('common.save') }}
      </v-btn>
    </v-card-actions>
  </v-card>
</template>

<style scoped>
.watch-item {
  border-bottom: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
}
</style>
