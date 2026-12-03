<!-- Diálogo de formulario de la app: encabezado (ícono, título, subtítulo, cerrar), cuerpo con los campos, error en
     línea (sin ventanas encima del diálogo) y acciones a la derecha. Enter envía; mientras guarda no se puede cerrar.
     <AppFormDialog v-model="open" title="Montar molde" icon="mdi-download" :loading="busy" :error="error" @confirm="save">
       <v-text-field ... />
     </AppFormDialog> -->
<script setup lang="ts">
const open = defineModel<boolean>({ required: true })

const props = withDefaults(defineProps<{
  title: string
  subtitle?: string
  icon?: string
  /** Color del ícono del encabezado y del botón principal */
  color?: string
  confirmText?: string
  confirmDisabled?: boolean
  loading?: boolean
  error?: EpsError | null
  maxWidth?: number | string
}>(), {
  subtitle: undefined,
  icon: undefined,
  color: 'primary',
  confirmText: undefined,
  confirmDisabled: false,
  loading: false,
  error: null,
  maxWidth: 480,
})

const emit = defineEmits<{ confirm: [] }>()
const { t } = useI18n()

function submit() {
  if (props.confirmDisabled || props.loading) return
  emit('confirm')
}
</script>

<template>
  <v-dialog v-model="open" :max-width="maxWidth" :persistent="loading" scrollable>
    <v-card class="form-dialog" rounded="lg">
      <v-form @submit.prevent="submit">
        <div class="form-dialog__header">
          <v-avatar v-if="icon" :color="color" variant="tonal" size="32" rounded="lg">
            <v-icon :icon="icon" size="18" />
          </v-avatar>
          <div class="flex-grow-1 min-w-0">
            <div class="form-dialog__title">
              {{ title }}
            </div>
            <div v-if="subtitle" class="text-body-small text-medium-emphasis">
              {{ subtitle }}
            </div>
          </div>
          <v-btn
            v-tooltip:bottom="t('common.close')"
            icon="mdi-close"
            variant="text"
            size="small"
            :disabled="loading"
            :aria-label="t('common.close')"
            @click="open = false"
          />
        </div>

        <v-divider />

        <v-card-text class="form-dialog__body">
          <slot />
          <EpsErrorAlert v-if="error" :error="error" class="mt-4" />
        </v-card-text>

        <v-divider />

        <v-card-actions class="form-dialog__actions">
          <v-spacer />
          <v-btn variant="text" :disabled="loading" @click="open = false">
            {{ t('common.cancel') }}
          </v-btn>
          <v-btn type="submit" :color="color" variant="flat" :loading="loading" :disabled="confirmDisabled">
            {{ confirmText ?? t('common.save') }}
          </v-btn>
        </v-card-actions>
      </v-form>
    </v-card>
  </v-dialog>
</template>

<style scoped>
.form-dialog__header {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 12px 12px 12px 16px;
}

.form-dialog__title {
  font-size: 1rem;
  font-weight: 600;
  line-height: 1.3;
}

.form-dialog__body {
  padding: 16px !important;
  font-size: 0.875rem;
}

.form-dialog__actions {
  padding: 8px 12px;
  gap: 8px;
}
</style>
