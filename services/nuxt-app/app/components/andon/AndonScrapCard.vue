<!-- Andon: captura de scrap con los códigos de la instrucción ICC-8.7-03 según la estación (docs/06).
     - Catálogo, área de Oracle y letra de línea vienen de la línea de la estación; primero se ofrecen las categorías de
       su proceso (p. ej. prensa de moldeo: Moldeo + Adicionales) y se puede buscar en todo el catálogo del área.
     - Tarjeta azul: folio y código de causa; con folio y código se arma la referencia de Oracle
       (<área><folio>-<código>-<línea>) para copiarla al capturar.
     - Sin catálogo asignado a la línea: motivo libre (como antes).
     - Orden, número de parte, molde, Mold Counter y ciclos los pone el sistema (no se capturan); se muestran para que el
       operador sepa con qué queda registrado. Con el costo estándar del end item se estima el valor: desde el umbral
       del procedimiento (100 USD) la captura en Oracle la decide el ingeniero de calidad (EPS no bloquea el registro).
     El eventId se conserva hasta que el registro se confirma: un reintento no duplica el scrap. -->
<script setup lang="ts">
import { useClipboard } from '@vueuse/core'

const props = defineProps<{
  disabled: boolean
  busy: boolean
  /** Contexto de scrap de la estación (null: aún no responde o sin catálogo) */
  context: ScrapContext | null
  workOrder: string | null
  partNumber: string | null
  mold: MoldStatus | null
  onRecord: (body: ScrapInput) => Promise<{ error: EpsError | null, result: ScrapResult | null }>
}>()

const { t, te } = useI18n()
const { copy, copied } = useClipboard({ legacy: true })

const qty = ref<number>(1)
const code = ref<string | null>(null)
const category = ref<string>('suggested')
const folio = ref('')
const cause = ref('')
const reason = ref('')
const note = ref('')
let pendingEventId: string | null = null
const error = ref<EpsError | null>(null)
const lastReference = ref<string | null>(null)
/** Último registro que requiere al ingeniero de calidad (valor ≥ umbral) */
const lastReview = ref<number | null>(null)

// Montos en USD como en el ERP ($1,234.50); números con el formato del navegador, igual que la tarjeta del molde
const usd = (value: number) => `${value.toLocaleString('en-US', { style: 'currency', currency: 'USD' })} USD`
const estimate = computed(() => (props.context?.unitStdCost != null && qty.value >= 1
  ? Math.round(qty.value * props.context.unitStdCost * 100) / 100
  : null))
const overThreshold = computed(() => estimate.value != null && estimate.value >= (props.context?.qualityThreshold ?? 100))

const hasCatalog = computed(() => Boolean(props.context?.catalog && props.context.codes.length))
const categoryLabel = (key: string) => (te(`andon.scrapCategory.${key.replace(':', '_')}`) ? t(`andon.scrapCategory.${key.replace(':', '_')}`) : key)

/** Filtros: las del proceso de la estación, el resto de categorías del catálogo y "todas" */
const filters = computed(() => {
  const suggested = props.context?.categories ?? []
  const others = [...new Set((props.context?.codes ?? []).map(c => c.category).filter((c): c is string => Boolean(c) && !suggested.includes(c!)))]
  return [
    ...(suggested.length ? [{ value: 'suggested', title: t('andon.scrapSuggested') }] : []),
    ...others.map(c => ({ value: c, title: categoryLabel(c) })),
    { value: 'all', title: t('andon.scrapAll') },
  ]
})
watch(() => props.context, (ctx) => {
  category.value = ctx?.categories?.length ? 'suggested' : 'all'
}, { immediate: true })

const codeItems = computed(() => (props.context?.codes ?? [])
  .filter((c) => {
    if (category.value === 'all') return true
    if (category.value === 'suggested') return (props.context?.categories ?? []).includes(c.category ?? '')
    return c.category === category.value
  })
  .map(c => ({ value: c.code, title: `${c.code} · ${c.description}`, subtitle: c.category ? categoryLabel(c.category) : undefined })))

const reference = computed(() => {
  const ctx = props.context
  if (!ctx?.areaCode || !code.value || !folio.value.trim()) return null
  return `${ctx.areaCode}${folio.value.trim()}-${code.value}${ctx.lineLetter ? `-${ctx.lineLetter}` : ''}`
})

// Si cambia lo capturado, es otro registro: nuevo eventId
watch([qty, code, folio, cause, reason, note], () => {
  pendingEventId = null
  error.value = null
})

const canSubmit = computed(() => !props.disabled && qty.value >= 1 && (!hasCatalog.value || Boolean(code.value)))

async function submit() {
  if (!canSubmit.value) return
  pendingEventId ??= newEventId()
  const result = await props.onRecord({
    qty: qty.value,
    eventId: pendingEventId,
    ...(hasCatalog.value
      ? { scrapCode: code.value!, cardFolio: folio.value.trim() || undefined, causeCode: cause.value.trim() || undefined }
      : { reasonCode: reason.value.trim() || undefined }),
    note: note.value.trim() || undefined,
  })
  error.value = result.error
  if (!result.error) {
    lastReference.value = result.result?.oracleReference ?? reference.value
    lastReview.value = result.result?.qualityReview ? result.result.scrapValue : null
    pendingEventId = null
    qty.value = 1
    code.value = null
    folio.value = ''
    cause.value = ''
    reason.value = ''
    note.value = ''
  }
}
</script>

<template>
  <v-card variant="flat" class="border h-100 scrap">
    <v-card-item prepend-icon="mdi-delete-alert-outline" :title="t('andon.scrapTitle')" :subtitle="t('andon.scrapSubtitle')">
      <template v-if="context?.areaCode" #append>
        <v-chip v-tooltip:bottom="t('andon.scrapProcedureTip')" size="x-small" variant="tonal" label class="scrap__proc">
          ICC-8.7-03 · {{ context.areaCode }}<template v-if="context.lineLetter">
            · {{ t('andon.scrapLine', { letter: context.lineLetter }) }}
          </template>
        </v-chip>
      </template>
    </v-card-item>

    <v-card-text class="pt-0">
      <v-alert v-if="disabled" type="info" variant="tonal" class="mb-3" :text="t('andon.requiresOrder')" />
      <!-- Lo que el sistema agrega al registro -->
      <div v-else v-tooltip:top="t('andon.scrapAutoTip')" class="scrap__auto mb-3">
        <v-icon icon="mdi-link-variant" size="14" />
        <span>{{ workOrder }}</span>
        <span v-if="partNumber">· {{ partNumber }}</span>
        <span v-if="mold">· {{ t('andon.scrapMold', { mold: mold.moldId }) }}</span>
        <span v-if="mold?.counterNow != null">· {{ t('andon.scrapCounter', { n: mold.counterNow.toLocaleString() }) }}</span>
      </div>
      <v-form :disabled="disabled" class="d-flex flex-column ga-3" @submit.prevent="submit">
        <!-- Cantidad -->
        <div class="scrap__qty">
          <v-number-input v-model="qty" :label="t('andon.quantity')" :min="1" control-variant="split" class="scrap__qty-input" />
          <v-btn-toggle :model-value="qty" divided variant="outlined" density="compact" @update:model-value="(v: number) => qty = v ?? qty">
            <v-btn v-for="quick in [1, 2, 5, 10]" :key="quick" :value="quick" size="small" min-width="36">
              {{ quick }}
            </v-btn>
          </v-btn-toggle>
        </div>

        <!-- Código de falla del procedimiento -->
        <template v-if="hasCatalog">
          <v-chip-group v-model="category" mandatory selected-class="text-primary" class="py-0 scrap__filters">
            <v-chip v-for="f in filters" :key="f.value" :value="f.value" size="x-small" variant="outlined" filter>
              {{ f.title }}
            </v-chip>
          </v-chip-group>
          <v-autocomplete
            v-model="code"
            :items="codeItems"
            item-props
            :label="t('andon.scrapCode')"
            prepend-inner-icon="mdi-tag-outline"
            :no-data-text="t('andon.scrapNoCode')"
            clearable
          />
          <div class="scrap__row">
            <v-text-field v-model="folio" :label="t('common.optional', { label: t('andon.scrapFolio') })" prepend-inner-icon="mdi-card-text-outline" inputmode="numeric" />
            <v-text-field v-model="cause" :label="t('common.optional', { label: t('andon.scrapCause') })" />
          </div>
        </template>
        <v-text-field v-else v-model="reason" :label="t('common.optional', { label: t('andon.reason') })" :placeholder="t('andon.scrapReasonPlaceholder')" :hint="context ? t('andon.scrapNoCatalog') : undefined" persistent-hint />

        <v-text-field v-model="note" :label="t('common.optional', { label: t('andon.note') })" />

        <!-- Referencia de Oracle -->
        <div v-if="reference || lastReference" class="scrap__ref">
          <v-icon icon="mdi-database-export-outline" size="16" class="text-medium-emphasis" />
          <span class="text-body-small text-medium-emphasis">{{ reference ? t('andon.scrapRef') : t('andon.scrapLastRef') }}</span>
          <code>{{ reference ?? lastReference }}</code>
          <span v-if="context?.oracleOperation" class="text-body-small text-medium-emphasis">· {{ t('andon.scrapOp', { op: context.oracleOperation }) }}</span>
          <v-btn
            v-tooltip:top="copied ? t('andon.copied') : t('andon.copy')"
            :icon="copied ? 'mdi-check' : 'mdi-content-copy'"
            size="x-small"
            variant="text"
            :aria-label="t('andon.copy')"
            @click="copy(reference ?? lastReference ?? '')"
          />
        </div>

        <!-- Valor estimado con el costo estándar del end item; aviso del procedimiento -->
        <v-alert
          v-if="overThreshold || lastReview != null"
          type="warning"
          variant="tonal"
          density="compact"
          icon="mdi-account-hard-hat-outline"
          :text="t('andon.scrapQualityReview', { value: usd(overThreshold ? estimate! : lastReview!), threshold: usd(context?.qualityThreshold ?? 100) })"
        />
        <div v-else-if="estimate != null" class="text-body-small text-medium-emphasis">
          {{ t('andon.scrapValue', { value: usd(estimate) }) }}
        </div>

        <EpsErrorAlert v-if="error" :error="error" :hint="t('andon.retryHint')" />
        <v-btn type="submit" color="error" block prepend-icon="mdi-plus" :loading="busy" :disabled="!canSubmit">
          {{ t('andon.registerScrap') }}
        </v-btn>
      </v-form>
    </v-card-text>
  </v-card>
</template>

<style scoped>
.scrap__auto {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 4px;
  font-size: 0.75rem;
  color: rgba(var(--v-theme-on-surface), var(--v-medium-emphasis-opacity));
  font-variant-numeric: tabular-nums;
}

.scrap__proc {
  font-family: 'IBM Plex Mono', Consolas, monospace;
}

.scrap__qty {
  display: flex;
  align-items: center;
  gap: 8px;
}

.scrap__qty-input {
  flex: 1 1 auto;
}

.scrap__qty-input :deep(input) {
  font-weight: 700;
  text-align: center;
  font-variant-numeric: tabular-nums;
}

.scrap__filters {
  margin-block: -4px;
}

.scrap__row {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 8px;
}

.scrap__ref {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  padding: 4px 8px;
  border-radius: 4px;
  background: rgba(var(--v-theme-on-surface), 0.04);
}

.scrap__ref code {
  font-family: 'IBM Plex Mono', Consolas, monospace;
  font-size: 0.8125rem;
  font-weight: 600;
}
</style>
