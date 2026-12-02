import Swal, { type SweetAlertIcon, type SweetAlertOptions } from 'sweetalert2'
import { useTheme } from 'vuetify'
import { useAppStore } from '~/stores/app'

// Avisos y confirmaciones (SweetAlert2) con el tema y los colores de la app.
//   const { notify, confirm, toast } = useAlert()
//   if (await confirm('¿Cerrar la orden?', 'Ya no se podrán escanear materiales.')) { ... }
export function useAlert() {
  const appStore = useAppStore()
  const vuetifyTheme = useTheme()
  const { $i18n } = useNuxtApp()

  // Opciones comunes: tema claro/oscuro de la app y colores de Vuetify
  function base(): SweetAlertOptions {
    const colors = vuetifyTheme.current.value.colors
    return {
      theme: appStore.theme,
      // Los colores del tema son texto (#RRGGBB); el tipo de Vuetify admite otros formatos
      confirmButtonColor: String(colors.primary),
      cancelButtonColor: String(colors.secondary),
      reverseButtons: true,
    }
  }

  /** Aviso con un botón (Aceptar) */
  function notify(title: string, text = '', icon: SweetAlertIcon = 'info') {
    return Swal.fire({ ...base(), title, text, icon, confirmButtonText: $i18n.t('common.accept') })
  }

  /** Confirmación: resuelve true si el usuario acepta */
  async function confirm(title: string, text = '', confirmText = $i18n.t('common.confirm')) {
    const result = await Swal.fire({
      ...base(),
      title,
      text,
      icon: 'warning',
      showCancelButton: true,
      confirmButtonText: confirmText,
      cancelButtonText: $i18n.t('common.cancel'),
      focusCancel: true,
    })
    return result.isConfirmed
  }

  /** Aviso breve en la esquina, sin bloquear la pantalla */
  function toast(title: string, icon: SweetAlertIcon = 'success', timer = 3000) {
    return Swal.fire({ ...base(), toast: true, position: 'top-end', showConfirmButton: false, timer, timerProgressBar: true, title, icon })
  }

  return { notify, confirm, toast, Swal }
}
