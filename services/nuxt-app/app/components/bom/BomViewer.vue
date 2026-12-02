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
  title: 'Visor de BOM',
  embedded: false,
})

const rows = computed(() => consolidateBom(props.lines, props.watch, props.qtyOrdered))
const missing = computed(() => rows.value.filter(row => !row.found).length)
</script>

<template>
  <v-card variant="flat" :class="embedded ? 'bg-transparent' : 'border'">
    <v-card-item v-if="!embedded" prepend-icon="mdi-file-eye-outline" :title="title">
      <template #subtitle>
        <span v-if="endItem">{{ endItem }}</span>
        <span v-if="qtyOrdered"> · {{ formatQty(qtyOrdered) }} piezas</span>
      </template>
    </v-card-item>

    <div v-if="!watch.length" class="pa-4">
      <v-alert
        type="info"
        variant="tonal"
        density="compact"
        :text="`Sin componentes configurados${endItem ? ` para ${endItem}` : ''}. El admin los marca en el módulo BOM.`"
      />
    </div>

    <template v-else>
      <v-table density="compact" class="viewer-table">
        <thead>
          <tr>
            <th>Componente</th>
            <th class="text-end">
              Por pieza
            </th>
            <th v-if="qtyOrdered" class="text-end">
              Total orden
            </th>
            <th>UdM</th>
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
                <span v-if="row.occurrences > 1"> · {{ row.occurrences }} apariciones sumadas</span>
                <span v-if="!row.found" class="text-warning"> · no está en este BOM</span>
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
        {{ missing }} componente(s) configurado(s) no aparecen en el BOM de esta orden.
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
