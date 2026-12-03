<!-- Módulo Andon: orden activa, producción, scrap, molde y cavidades de la estación.
     Datos de Node-RED (contrato en /help/api); en vivo por el WebSocket /ws/andon. -->
<script setup lang="ts">
const andon = useAndon()
const { overview, mold, scrapContext, loadError, loading, busy, socketStatus } = andon

const { t } = useI18n()
const live = computed(() => ({
  open: { text: t('andon.liveOpen'), tip: t('andon.liveTip'), color: 'success', icon: 'mdi-access-point' },
  connecting: { text: t('andon.liveConnecting'), tip: t('andon.liveTip'), color: 'grey', icon: 'mdi-access-point-network' },
  closed: { text: t('andon.liveClosed'), tip: t('andon.liveClosedTip'), color: 'warning', icon: 'mdi-access-point-off' },
}[socketStatus.value]))
</script>

<template>
  <div>
    <PageHeader :title="t('modules.andon.title')">
      <template v-if="overview?.stationName" #meta>
        <span class="text-body-large">{{ overview.stationName }}</span>
      </template>
      <template #actions>
        <v-chip v-tooltip:bottom="live.tip" :color="live.color" :prepend-icon="live.icon" variant="tonal" label>
          {{ live.text }}
        </v-chip>
        <v-btn v-tooltip:bottom="t('common.refresh')" icon="mdi-refresh" variant="text" :aria-label="t('common.refresh')" :loading="loading" @click="andon.refresh()" />
      </template>
    </PageHeader>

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
        <AndonScrapCard
          :disabled="!overview?.workOrder"
          :busy="busy"
          :context="scrapContext"
          :work-order="overview?.workOrder ?? null"
          :part-number="overview?.partNumber ?? null"
          :mold="mold"
          :on-record="andon.recordScrap"
        />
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
          :on-notice="andon.getMoldNotice"
          :on-catalog="andon.getMoldCatalog"
        />
      </v-col>
    </v-row>
  </div>
</template>
