<!-- Rejilla responsive: 1 columna en celular, 2 en tablet, 3 en escritorio -->
<template>
  <v-row>
    <v-col cols="12" sm="6" lg="4">
      <v-card class="h-100">
        <v-card-item prepend-icon="mdi-factory" title="Emerson Production System" />
        <v-card-text>
          Base del MES in-house. Cada módulo agrega su página en <code>app/pages/</code> y su entrada en
          <code>app/utils/navigation.ts</code>.
        </v-card-text>
      </v-card>
    </v-col>
  </v-row>
</template>
