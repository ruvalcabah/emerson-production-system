<!-- Raíz: el middleware redirige a /<EPS_OPERATION>. Solo se ve si la operación no está configurada. -->
<template>
  <v-alert
    type="warning"
    variant="tonal"
    title="Operación no configurada"
    text="Defina EPS_OPERATION en el .env de esta PC (p. ej. moulding-press) y reinicie el frontend."
  />
</template>
