<!-- Visor de BOM consolidado (vista previa reutilizable en cualquier módulo o pantalla): solo los componentes que el
     admin marcó para el número de parte final, sumando las apariciones de cada uno.
     <BomViewer :lines="bom.lines" :watch="watch.items" :qty-ordered="600" :end-item="bom.endItem" /> -->
<script setup lang="ts">
const props = withDefaults(defineProps<{
  lines: BomLine[]
  watch: BomWatchItem[]
  endItem?: string | null
  qtyOrdered?: number | null
  title?: string
  /** Sin borde ni encabezado (para incrustar dentro de otra tarjeta) */
  embedded?: boolean
}>(), {
  endItem: null,
  qtyOrdered: null,
  title: undefined,
  embedded: false,
})

const { t } = useI18n()
const rows = computed(() => consolidateBom(props.lines, props.watch, props.qtyOrdered))
const missing = computed(() => rows.value.filter(row => !row.found).length)
</script>

<template>
  <v-card variant="flat" :class="embedded ? 'bg-transparent' : 'border'">
    <v-card-item v-if="!embedded" prepend-icon="mdi-file-eye-outline" :title="title ?? t('bom.viewerTitle')">
      <template #subtitle>
        <span v-if="endItem">{{ endItem }}</span>
        <span v-if="qtyOrdered"> · {{ t('common.pieces', { n: formatQty(qtyOrdered) }) }}</span>
      </template>
    </v-card-item>

    <div v-if="!watch.length" class="pa-4">
      <v-alert
        type="info"
        variant="tonal"
        density="compact"
        :text="endItem ? t('bom.viewerEmptyFor', { item: endItem }) : t('bom.viewerEmpty')"
      />
    </div>

    <template v-else>
      <v-table density="compact" class="viewer-table">
        <thead>
          <tr>
            <th>{{ t('bom.colComponent') }}</th>
            <th class="text-end">
              {{ t('bom.perUnit') }}
            </th>
            <th v-if="qtyOrdered" class="text-end">
              {{ t('bom.total') }}
            </th>
            <th>{{ t('bom.colUom') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="row in rows" :key="row.componentItem" :class="{ 'viewer-table__missing': !row.found }">
            <td>
              <div class="font-weight-medium">
                {{ row.label || row.description || row.componentItem }}
              </div>
              <div class="text-body-small text-medium-emphasis">
                {{ row.componentItem }}
                <span v-if="row.occurrences > 1"> · {{ t('bom.occurrences', { n: row.occurrences }) }}</span>
                <span v-if="!row.found" class="text-warning"> · {{ t('bom.notInBom') }}</span>
              </div>
            </td>
            <td class="text-end">
              {{ formatQty(row.qtyPerUnit) }}
            </td>
            <td v-if="qtyOrdered" class="text-end font-weight-bold">
              {{ formatQty(row.qtyTotal) }}
            </td>
            <td>{{ row.uom ?? '' }}</td>
          </tr>
        </tbody>
      </v-table>
      <div v-if="missing" class="text-body-small text-medium-emphasis px-4 py-2">
        {{ t('bom.missing', { n: missing }) }}
      </div>
    </template>
  </v-card>
</template>

<style scoped>
.viewer-table {
  font-variant-numeric: tabular-nums;
}

.viewer-table__missing td {
  opacity: 0.6;
}
</style>
