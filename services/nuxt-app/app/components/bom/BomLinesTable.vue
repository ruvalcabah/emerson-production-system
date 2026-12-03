<!-- BOM extendido (todas las líneas normalizadas) con la casilla "Mostrar en visor" por componente.
     Marcar un componente lo marca en todas sus apariciones. Solo el admin puede cambiar la selección.
     Cantidad por pieza final calculada por interpretBom; las filas que no se consumen en piso salen atenuadas con el
     motivo (padre comprado o documento, padre en 0, cantidad 0) y se pueden ocultar. -->
<script setup lang="ts">
const props = defineProps<{
  lines: BomLine[]
  selected: string[]
  editable: boolean
}>()
const emit = defineEmits<{ toggle: [componentItem: string] }>()

const { t } = useI18n()
const search = ref('')
const onlySelected = ref(false)
const onlyConsumed = ref(true)

const headers = computed(() => [
  { title: t('bom.colWatch'), key: 'watch', sortable: false, width: 72 },
  { title: t('bom.colLevel'), key: 'level', width: 80 },
  { title: t('bom.colComponent'), key: 'componentItem' },
  { title: t('bom.colType'), key: 'itemType' },
  { title: t('bom.colOperation'), key: 'operation', align: 'end' as const, width: 64 },
  { title: t('bom.colDescription'), key: 'description' },
  { title: t('bom.colParent'), key: 'parentItem' },
  { title: t('bom.colQtyPer'), key: 'qtyPer', align: 'end' as const },
  { title: t('bom.colQtyExtended'), key: 'qtyExtended', align: 'end' as const },
  { title: t('bom.colUom'), key: 'uom', width: 72 },
])

const items = computed(() => {
  const set = new Set(props.selected)
  const rows = interpretBom(props.lines).map((line, index) => ({ ...line, id: index, watched: set.has(line.componentItem.trim()) }))
  return rows.filter(row => (!onlySelected.value || row.watched) && (!onlyConsumed.value || row.consumed))
})
</script>

<template>
  <v-card variant="flat" class="border">
    <v-card-item prepend-icon="mdi-file-tree-outline" :title="t('bom.linesTitle', { n: lines.length })">
      <template #subtitle>
        {{ editable ? t('bom.linesSubtitleAdmin') : t('bom.linesSubtitleOperator') }}
      </template>
    </v-card-item>
    <div class="d-flex flex-wrap align-center ga-3 px-4 pb-3">
      <v-text-field
        v-model="search"
        prepend-inner-icon="mdi-magnify"
        :placeholder="t('bom.linesSearch')"
        clearable
        class="search-field"
      />
      <v-switch v-model="onlySelected" :label="t('bom.onlyWatched')" />
      <v-switch v-model="onlyConsumed" :label="t('bom.onlyConsumed')" />
    </div>
    <v-data-table
      :headers="headers"
      :items="items"
      item-value="id"
      :search="search"
      :items-per-page="50"
      density="compact"
      fixed-header
      height="60vh"
      class="lines-table"
      :row-props="({ item }: { item: { consumed: boolean } }) => ({ class: item.consumed ? '' : 'lines-table__skip' })"
    >
      <template #[`item.watch`]="{ item }">
        <!-- El tooltip va en un contenedor: una casilla deshabilitada no recibe el cursor -->
        <span v-tooltip:right="editable ? t('bom.showInViewer', { item: item.componentItem }) : t('bom.adminOnly')" class="d-inline-flex">
          <v-checkbox-btn
            :model-value="item.watched"
            :disabled="!editable"
            color="primary"
            density="compact"
            :aria-label="t('bom.showInViewer', { item: item.componentItem })"
            @update:model-value="emit('toggle', item.componentItem.trim())"
          />
        </span>
      </template>
      <template #[`item.level`]="{ item }">
        <span class="level" :style="{ paddingInlineStart: `${Math.max(0, item.level - 1) * 10}px` }">{{ item.level }}</span>
      </template>
      <template #[`item.componentItem`]="{ item }">
        <span class="font-weight-medium">{{ item.componentItem }}</span>
        <v-icon v-if="item.skipReason" v-tooltip:top="t(`bom.skip.${item.skipReason}`)" icon="mdi-information-outline" size="14" class="ms-1" />
      </template>
      <template #[`item.itemType`]="{ item }">
        <span class="text-body-small">{{ item.itemType ?? '—' }}</span>
      </template>
      <template #[`item.qtyPer`]="{ item }">
        {{ formatQty(item.qtyPer) }}
      </template>
      <template #[`item.qtyExtended`]="{ item }">
        {{ item.consumed ? formatQty(item.qtyExtended) : '—' }}
      </template>
    </v-data-table>
  </v-card>
</template>

<style scoped>
.search-field {
  flex: 1 1 260px;
  max-width: 360px;
}

.lines-table {
  font-variant-numeric: tabular-nums;
}

.lines-table :deep(td) {
  white-space: nowrap;
}

/* No se consume en piso (estructura de proveedor, kit en 0…) */
.lines-table :deep(.lines-table__skip) {
  color: rgba(var(--v-theme-on-surface), var(--v-disabled-opacity));
}
</style>
