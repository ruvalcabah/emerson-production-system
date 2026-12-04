<!-- Fecha compromiso del ERP con su color de entrega (a tiempo, vence hoy, vencida). Con `delivery` usa el estatus
     calculado por la base (p. ej. completada a tiempo). -->
<script setup lang="ts">
const props = defineProps<{
  dueDate: string | null
  delivery?: Delivery | null
  /** Fecha corta (MM/DD) para filas de un renglón; la completa va en el tooltip */
  short?: boolean
}>()

const { t } = useI18n()
const status = computed(() => props.delivery ?? deliveryOf(props.dueDate))
</script>

<template>
  <v-chip
    v-if="dueDate && status"
    v-tooltip:top="short ? `${t(`scheduling.delivery.${status}`)} · ${formatPlanDate(dueDate)}` : t(`scheduling.delivery.${status}`)"
    size="x-small"
    :color="deliveryStyle[status].color"
    :prepend-icon="deliveryStyle[status].icon"
    variant="tonal"
    label
  >
    {{ short ? shortDate(dueDate) : formatPlanDate(dueDate) }}
  </v-chip>
  <span v-else class="text-body-small text-disabled">—</span>
</template>
