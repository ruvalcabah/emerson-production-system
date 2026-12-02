<!-- BOM extendido (todas las líneas normalizadas) con la casilla "Mostrar en visor" por componente.
     Marcar un componente lo marca en todas sus apariciones. Solo el admin puede cambiar la selección. -->
<script setup lang="ts">
const props = defineProps<{
  lines: BomLine[]
  selected: string[]
  editable: boolean
}>()
const emit = defineEmits<{ toggle: [componentItem: string] }>()

const search = ref('')
const onlySelected = ref(false)

const headers = [
  { title: 'Visor', key: 'watch', sortable: false, width: 72 },
  { title: 'Nivel', key: 'level', width: 80 },
  { title: 'Componente', key: 'componentItem' },
  { title: 'Descripción', key: 'description' },
  { title: 'Padre', key: 'parentItem' },
  { title: 'Cant. por padre', key: 'qtyPer', align: 'end' as const },
  { title: 'Cant. por pieza', key: 'qtyExtended', align: 'end' as const },
  { title: 'UdM', key: 'uom', width: 72 },
]

const items = computed(() => {
  const set = new Set(props.selected)
  const rows = props.lines.map((line, index) => ({ ...line, id: index, watched: set.has(line.componentItem.trim()) }))
  return onlySelected.value ? rows.filter(row => row.watched) : rows
})
</script>

<template>
  <v-card variant="flat" class="border">
    <v-card-item prepend-icon="mdi-file-tree-outline" :title="`BOM extendido (${lines.length} líneas)`">
      <template #subtitle>
        {{ editable ? 'Marque los componentes que se muestran en el visor' : 'Solo el admin puede cambiar qué se muestra en el visor' }}
      </template>
    </v-card-item>
    <div class="d-flex flex-wrap align-center ga-3 px-4 pb-3">
      <v-text-field
        v-model="search"
        prepend-inner-icon="mdi-magnify"
        placeholder="Buscar componente o descripción..."
        density="compact"
        variant="outlined"
        hide-details
        clearable
        class="search-field"
      />
      <v-switch v-model="onlySelected" label="Solo los del visor" color="primary" density="compact" hide-details inset />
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
    >
      <template #[`item.watch`]="{ item }">
        <v-checkbox-btn
          :model-value="item.watched"
          :disabled="!editable"
          color="primary"
          density="compact"
          :aria-label="`Mostrar ${item.componentItem} en el visor`"
          @update:model-value="emit('toggle', item.componentItem.trim())"
        />
      </template>
      <template #[`item.level`]="{ item }">
        <span class="level" :style="{ paddingInlineStart: `${Math.max(0, item.level - 1) * 10}px` }">{{ item.level }}</span>
      </template>
      <template #[`item.componentItem`]="{ item }">
        <span class="font-weight-medium">{{ item.componentItem }}</span>
      </template>
      <template #[`item.qtyPer`]="{ item }">
        {{ formatQty(item.qtyPer) }}
      </template>
      <template #[`item.qtyExtended`]="{ item }">
        {{ formatQty(item.qtyExtended ?? null) }}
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
</style>
