<!-- Módulo Pokayoke: verificación de material por escaneo (en desarrollo) -->
<template>
  <v-row>
    <v-col cols="12">
      <v-card>
        <v-card-item prepend-icon="mdi-barcode-scan" :title="$t('modules.pokayoke.title')" :subtitle="$t('pokayoke.subtitle')" />
        <v-card-text>{{ $t('pokayoke.inDevelopment') }}</v-card-text>
      </v-card>
    </v-col>
  </v-row>
</template>
