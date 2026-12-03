<!-- Plano 2D del almacén de moldes: cada rack es una cuadrícula de niveles (arriba el más alto) × posiciones.
     Con coordenadas (x, y en metros) los racks se acomodan como en el almacén; sin ellas, en fila.
     - Posición con molde: su número con el color de estatus, alerta de mantenimiento y marca si está fuera de su lugar.
     - Posición vacía reservada: lugar habitual de un molde que está montado, en mantenimiento, etc. (punteada).
     - mode="pick": para elegir una posición libre al almacenar (se ofrecen las libres y la habitual del molde). -->
<script setup lang="ts">
const props = withDefaults(defineProps<{
  racks: MoldRack[]
  occupancy: { stored: Map<string, MoldInventoryItem>, reserved: Map<string, MoldInventoryItem> }
  /** Molde resaltado (búsqueda o seleccionado) */
  highlight?: string | null
  mode?: 'view' | 'pick'
  /** pick: molde que se va a almacenar (su lugar habitual se puede elegir) */
  pickFor?: string | null
  /** pick: posición elegida */
  picked?: string | null
}>(), { highlight: null, mode: 'view', pickFor: null, picked: null })

const emit = defineEmits<{
  select: [mold: MoldInventoryItem]
  pick: [rackId: string, level: number, position: number]
}>()

const { t } = useI18n()
const CELL_W = 64
const CELL_H = 44
const GAP = 24 // px mínimos entre racks

const placed = computed(() => props.racks.every(r => r.x !== null && r.y !== null))
const rackWidth = (rack: MoldRack) => rack.positions * CELL_W + 16
const rackHeight = (rack: MoldRack) => rack.levels * CELL_H + 44
/** px por metro: el menor que evita que dos racks se encimen (respetando sus coordenadas relativas) */
const meter = computed(() => {
  let scale = 20
  const list = props.racks
  for (const a of list) {
    for (const b of list) {
      if (a === b) continue
      const dx = (b.x ?? 0) - (a.x ?? 0)
      const dy = (b.y ?? 0) - (a.y ?? 0)
      // b a la derecha de a y en la misma franja vertical: necesita el ancho de a
      if (dx > 0 && Math.abs(dy) * scale < rackHeight(a)) scale = Math.max(scale, (rackWidth(a) + GAP) / dx)
      // b debajo de a y en la misma franja horizontal: necesita el alto de a
      if (dy > 0 && Math.abs(dx) * scale < rackWidth(a)) scale = Math.max(scale, (rackHeight(a) + GAP) / dy)
    }
  }
  return scale
})
const planSize = computed(() => ({
  width: Math.max(...props.racks.map(r => (r.x ?? 0) * meter.value + rackWidth(r)), 0),
  height: Math.max(...props.racks.map(r => (r.y ?? 0) * meter.value + rackHeight(r)), 0),
}))

const levelsDesc = (rack: MoldRack) => Array.from({ length: rack.levels }, (_, i) => rack.levels - i)
const positions = (rack: MoldRack) => Array.from({ length: rack.positions }, (_, i) => i + 1)

interface Cell { key: string, stored?: MoldInventoryItem, reserved?: MoldInventoryItem, free: boolean }
function cell(rack: MoldRack, level: number, position: number): Cell {
  const key = slotKey(rack.rackId, level, position)
  const stored = props.occupancy.stored.get(key)
  const reserved = props.occupancy.reserved.get(key)
  // Libre para almacenar: sin molde; si es lugar habitual de otro molde, solo cuando ese molde no está guardado ahí
  const free = !stored || stored.moldId === props.pickFor
  return { key, stored, reserved, free }
}

const shortId = (id: string) => id.split('-').at(-1) ?? id

function onCell(rack: MoldRack, level: number, position: number) {
  const c = cell(rack, level, position)
  if (props.mode === 'pick') {
    if (c.free) emit('pick', rack.rackId, level, position)
    return
  }
  const mold = c.stored ?? c.reserved
  if (mold) emit('select', mold)
}
</script>

<template>
  <div class="plan" :class="{ 'plan--placed': placed }" :style="placed ? { width: `${planSize.width}px`, height: `${planSize.height}px` } : undefined">
    <div
      v-for="rack in racks"
      :key="rack.rackId"
      class="rack"
      :style="placed ? { left: `${rack.x! * meter}px`, top: `${rack.y! * meter}px` } : undefined"
    >
      <div class="rack__title">
        <v-icon icon="mdi-view-grid-outline" size="16" />
        {{ rack.name }}
      </div>
      <div v-for="level in levelsDesc(rack)" :key="level" class="rack__level">
        <span class="rack__level-no">{{ level }}</span>
        <template v-for="position in positions(rack)" :key="position">
          <button
            v-for="c in [cell(rack, level, position)]"
            :key="c.key"
            type="button"
            class="slot"
            :class="{
              'slot--stored': c.stored,
              'slot--reserved': !c.stored && c.reserved,
              'slot--highlight': highlight && (c.stored?.moldId === highlight || (!c.stored && c.reserved?.moldId === highlight)),
              'slot--pickable': mode === 'pick' && c.free,
              'slot--picked': picked === c.key,
              'slot--blocked': mode === 'pick' && !c.free,
            }"
            :style="c.stored ? { '--slot-color': `rgb(var(--v-theme-${moldStatusStyle[c.stored.status].color}))` } : undefined"
            :disabled="mode === 'pick' ? !c.free : !(c.stored || c.reserved)"
            :aria-label="`${rack.rackId} ${level}-${position}`"
            @click="onCell(rack, level, position)"
          >
            <template v-if="c.stored">
              <span class="slot__id">{{ shortId(c.stored.moldId) }}</span>
              <v-icon v-if="c.stored.pmAlert !== 'OK'" :icon="pmAlertStyle[c.stored.pmAlert].icon" :color="pmAlertStyle[c.stored.pmAlert].color" size="14" class="slot__badge" />
              <v-icon v-if="c.stored.outOfPlace" icon="mdi-map-marker-alert" color="orange" size="14" class="slot__badge slot__badge--left" />
              <v-tooltip activator="parent" location="top">
                {{ c.stored.moldId }} · {{ t(`molds.status.${c.stored.status}`) }}<template v-if="c.stored.outOfPlace"> · {{ t('molds.outOfPlace') }}</template>
              </v-tooltip>
            </template>
            <template v-else-if="c.reserved">
              <span class="slot__id slot__id--faded">{{ shortId(c.reserved.moldId) }}</span>
              <v-icon :icon="moldStatusStyle[c.reserved.status].icon" size="12" class="slot__badge" />
              <v-tooltip activator="parent" location="top">
                {{ t('molds.reservedFor', { mold: c.reserved.moldId, status: t(`molds.status.${c.reserved.status}`) }) }}
              </v-tooltip>
            </template>
          </button>
        </template>
      </div>
      <div class="rack__positions">
        <span v-for="position in positions(rack)" :key="position">{{ position }}</span>
      </div>
    </div>
  </div>
</template>

<style scoped>
.plan {
  display: flex;
  flex-wrap: wrap;
  gap: 24px;
}

.plan--placed {
  display: block;
  position: relative;
}

.plan--placed .rack {
  position: absolute;
}

.rack {
  padding: 8px;
  border: 1px solid rgba(var(--v-border-color), var(--v-border-opacity));
  border-radius: 8px;
  background: rgb(var(--v-theme-surface));
}

.rack__title {
  display: flex;
  align-items: center;
  gap: 4px;
  margin-bottom: 6px;
  font-size: 0.8125rem;
  font-weight: 600;
}

.rack__level {
  display: flex;
  align-items: center;
}

.rack__level-no,
.rack__positions span {
  font-size: 0.6875rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
}

.rack__level-no {
  width: 12px;
  margin-inline-end: 2px;
}

.rack__positions {
  display: flex;
  padding-inline-start: 14px;
}

.rack__positions span {
  width: 64px;
  text-align: center;
}

.slot {
  position: relative;
  width: 60px;
  height: 40px;
  margin: 2px;
  border: 1px solid rgba(var(--v-border-color), 0.25);
  border-radius: 6px;
  background: rgba(var(--v-theme-on-surface), 0.03);
  font-size: 0.75rem;
  font-variant-numeric: tabular-nums;
  cursor: default;
}

.slot--stored {
  border: 2px solid var(--slot-color);
  background: color-mix(in srgb, var(--slot-color) 14%, transparent);
  cursor: pointer;
}

.slot--reserved {
  border: 1px dashed rgba(var(--v-theme-on-surface), 0.35);
  cursor: pointer;
}

.slot--highlight {
  outline: 3px solid rgb(var(--v-theme-primary));
  outline-offset: 1px;
  animation: pulse 1.2s ease-in-out infinite;
}

.slot--pickable {
  cursor: pointer;
  border-color: rgb(var(--v-theme-primary));
}

.slot--pickable:hover {
  background: rgba(var(--v-theme-primary), 0.12);
}

.slot--picked {
  background: rgba(var(--v-theme-primary), 0.3) !important;
  outline: 2px solid rgb(var(--v-theme-primary));
}

.slot--blocked {
  opacity: 0.45;
}

.slot__id {
  font-weight: 700;
}

.slot__id--faded {
  font-weight: 500;
  opacity: 0.5;
}

.slot__badge {
  position: absolute;
  top: 2px;
  right: 2px;
}

.slot__badge--left {
  left: 2px;
  right: auto;
}

@keyframes pulse {
  50% { outline-color: rgba(var(--v-theme-primary), 0.3); }
}
</style>
