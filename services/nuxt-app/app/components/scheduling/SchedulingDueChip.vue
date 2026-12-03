<!-- Fecha compromiso del ERP con su color de entrega (a tiempo, vence hoy, vencida). Con `delivery` usa el estatus
     calculado por la base (p. ej. completada a tiempo). -->
<script setup lang="ts">
const props = defineProps<{
  dueDate: string | null
  delivery?: Delivery | null
}>()

const { t } = useI18n()
const status = computed(() => props.delivery ?? deliveryOf(props.dueDate))
</script>

<template>
  <v-chip
    v-if="dueDate && status"
    v-tooltip:top="t(`scheduling.delivery.${status}`)"
    size="x-small"
    :color="deliveryStyle[status].color"
    :prepend-icon="deliveryStyle[status].icon"
    variant="tonal"
    label
  >
    {{ formatPlanDate(dueDate) }}
  </v-chip>
  <span v-else class="text-body-small text-disabled">—</span>
</template>
