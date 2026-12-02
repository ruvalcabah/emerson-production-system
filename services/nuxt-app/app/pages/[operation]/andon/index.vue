<!-- Módulo Andon: orden activa, producción, scrap, molde y cavidades de la estación.
     Datos de Node-RED (contrato en /help/api); en vivo por el WebSocket /ws/andon. -->
<script setup lang="ts">
const andon = useAndon()
const { overview, mold, loadError, loading, busy, socketStatus } = andon

const live = computed(() => ({
  open: { text: 'En vivo', color: 'success', icon: 'mdi-access-point' },
  connecting: { text: 'Conectando…', color: 'grey', icon: 'mdi-access-point-network' },
  closed: { text: 'Sin tiempo real (consulta cada 30 s)', color: 'warning', icon: 'mdi-access-point-off' },
}[socketStatus.value]))
</script>

<template>
  <div>
    <div class="d-flex flex-wrap align-center ga-3 mb-4">
      <h1 class="text-headline-small font-weight-bold">
        Andon
      </h1>
      <span v-if="overview?.stationName" class="text-medium-emphasis text-body-large">{{ overview.stationName }}</span>
      <v-spacer />
      <v-chip :color="live.color" :prepend-icon="live.icon" variant="tonal" label>
        {{ live.text }}
      </v-chip>
      <v-btn icon="mdi-refresh" variant="text" title="Actualizar" :loading="loading" @click="andon.refresh()" />
    </div>

    <EpsErrorAlert v-if="loadError" :error="loadError" class="mb-4" />

    <v-skeleton-loader v-if="loading && !overview" type="card, card" />

    <v-row v-else>
      <v-col cols="12" lg="8">
        <AndonWorkOrderCard
          :overview="overview"
          :busy="busy"
          :on-start="andon.startWorkOrder"
          :on-end="andon.endWorkOrder"
        />
      </v-col>
      <v-col cols="12" lg="4">
        <AndonScrapCard :disabled="!overview?.workOrder" :busy="busy" :on-record="andon.recordScrap" />
      </v-col>
      <v-col cols="12" lg="5">
        <AndonBomCard :work-order="overview?.workOrder ?? null" />
      </v-col>
      <v-col cols="12" lg="7">
        <AndonMoldCard
          :mold="mold"
          :has-order="Boolean(overview?.workOrder)"
          :busy="busy"
          :on-mount="andon.mountMold"
          :on-unmount="andon.unmountMold"
          :on-set-cavity="andon.setCavity"
        />
      </v-col>
    </v-row>
  </div>
</template>
