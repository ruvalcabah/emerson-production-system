// Reloj de la barra superior: se actualiza cada segundo mientras el componente está montado
export function useClock(intervalMs = 1000) {
  const now = ref(new Date())
  let timer: ReturnType<typeof setInterval> | undefined

  onMounted(() => {
    timer = setInterval(() => { now.value = new Date() }, intervalMs)
  })
  onBeforeUnmount(() => clearInterval(timer))

  const formatted = computed(() => formatDateTime(now.value))

  return { now, formatted }
}
