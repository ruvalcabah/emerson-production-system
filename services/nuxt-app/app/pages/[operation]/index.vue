<!-- Índice de módulos de la operación (/<operación>): tarjetas o lista, con búsqueda -->
<script setup lang="ts">
import { useAppStore } from '~/stores/app'

const appStore = useAppStore()
const { operation, enabledModules } = useStation()
const { t } = useI18n()

const search = ref('')
const filteredModules = computed(() => {
  const query = search.value?.trim().toLowerCase()
  if (!query) return enabledModules.value
  return enabledModules.value.filter(definition =>
    [definition.title, definition.id, definition.description].some(text => text.toLowerCase().includes(query)),
  )
})
</script>

<template>
  <div>
    <!-- Encabezado: la operación ya está en la barra superior -->
    <PageHeader :title="t('nav.modules')">
      <template #meta>
        <v-chip size="small" label>
          {{ enabledModules.length }}
        </v-chip>
      </template>
    </PageHeader>

    <!-- Barra: búsqueda y cambio de vista -->
    <div class="d-flex flex-wrap align-center ga-3 mb-4">
      <v-text-field
        v-model="search"
        prepend-inner-icon="mdi-magnify"
        :placeholder="t('modulesIndex.searchPlaceholder')"
        density="compact"
        variant="outlined"
        hide-details
        clearable
        class="search-field"
      />
      <v-spacer />
      <v-btn-toggle v-model="appStore.modulesView" mandatory density="compact" divided class="view-toggle border">
        <v-btn v-tooltip:bottom="t('settings.cards')" value="cards" size="small" :aria-label="t('settings.cards')">
          <v-icon icon="mdi-view-grid-outline" size="18" />
        </v-btn>
        <v-btn v-tooltip:bottom="t('settings.list')" value="list" size="small" :aria-label="t('settings.list')">
          <v-icon icon="mdi-view-list-outline" size="18" />
        </v-btn>
      </v-btn-toggle>
    </div>

    <v-alert
      v-if="!filteredModules.length"
      type="info"
      variant="tonal"
      density="compact"
      :text="enabledModules.length ? t('modulesIndex.noMatch') : t('dashboard.noModules')"
    />

    <!-- Vista de tarjetas: 1 columna en celular, 2 en tablet, 3 en escritorio -->
    <v-row v-else-if="appStore.modulesView === 'cards'" v-auto-animate>
      <v-col v-for="definition in filteredModules" :key="definition.id" cols="12" sm="6" lg="4">
        <!-- Toda la tarjeta es el enlace al módulo -->
        <v-card
          :to="modulePath(operation, definition.id)"
          variant="flat"
          :ripple="false"
          class="module-card border h-100 d-flex flex-column"
        >
          <v-card-item :prepend-icon="definition.icon" :title="definition.title" :subtitle="modulePath(operation, definition.id)">
            <template #append>
              <v-chip color="success" size="small" label>
                {{ t('modulesIndex.active') }}
              </v-chip>
            </template>
          </v-card-item>
          <v-card-text class="flex-grow-1">
            {{ definition.description }}
          </v-card-text>
        </v-card>
      </v-col>
    </v-row>

    <!-- Vista de lista -->
    <v-card v-else variant="flat" class="border">
      <v-table hover>
        <thead>
          <tr>
            <th>{{ t('modulesIndex.module') }}</th>
            <th class="d-none d-md-table-cell">
              {{ t('modulesIndex.description') }}
            </th>
            <th class="d-none d-sm-table-cell">
              {{ t('modulesIndex.route') }}
            </th>
            <th>{{ t('modulesIndex.status') }}</th>
            <th class="text-end">
              {{ t('modulesIndex.actions') }}
            </th>
          </tr>
        </thead>
        <tbody v-auto-animate>
          <!-- Toda la fila abre el módulo -->
          <tr
            v-for="definition in filteredModules"
            :key="definition.id"
            class="module-row"
            @click="navigateTo(modulePath(operation, definition.id))"
          >
            <td class="text-no-wrap">
              <v-icon :icon="definition.icon" class="me-2" />{{ definition.title }}
            </td>
            <td class="d-none d-md-table-cell text-medium-emphasis">
              {{ definition.description }}
            </td>
            <td class="d-none d-sm-table-cell">
              <code>{{ modulePath(operation, definition.id) }}</code>
            </td>
            <td>
              <v-chip color="success" size="small" label>
                {{ t('modulesIndex.active') }}
              </v-chip>
            </td>
            <td class="text-end">
              <v-icon v-tooltip:left="t('modulesIndex.open')" icon="mdi-arrow-right" size="small" class="module-row__open" />
            </td>
          </tr>
        </tbody>
      </v-table>
    </v-card>
  </div>
</template>

<style scoped>
.view-toggle {
  height: 36px;
}

.search-field {
  max-width: 360px;
  min-width: 200px;
}

/* Tarjeta: resalte sutil al pasar el cursor (borde y fondo con el color principal, sin sombra fuerte) */
.module-card {
  transition: border-color 0.15s ease, background-color 0.15s ease, transform 0.15s ease;
}

.module-card:hover {
  border-color: rgba(var(--v-theme-primary), 0.45);
  background-color: rgba(var(--v-theme-primary), 0.04);
  transform: translateY(-2px);
}

/* Quitar el velo gris por defecto de las tarjetas-enlace de Vuetify: el resalte lo da el borde */
.module-card :deep(.v-card__overlay) {
  display: none;
}

/* Fila de la lista: toda la fila es clicable */
.module-row {
  cursor: pointer;
}

.module-row__open {
  color: rgb(var(--v-theme-primary));
  opacity: 0.5;
  transition: opacity 0.15s ease;
}

.module-row:hover .module-row__open {
  opacity: 1;
}
</style>
