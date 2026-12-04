import Sortable from 'sortablejs'

// Arrastrar y soltar sobre una lista renderizada por Vue (SortableJS): mouse y pantalla táctil.
// Sortable mueve nodos del DOM; Vue debe seguir siendo el dueño de la lista. Por eso cada movimiento se revierte en el
// DOM y se avisa con ids (data-id de cada elemento) para que la pantalla cambie su arreglo y Vue vuelva a dibujar:
//   useSortableList(listEl, () => ({ group: 'plan', handle: '.drag-handle', disabled: !canEdit.value }), {
//     selected: () => selectedIds.value,          // arrastre múltiple: si se toma una seleccionada, van todas
//     onMove: (ids, beforeId) => ...,             // reordenó dentro de la lista; beforeId null = al final
//     onDrop: (ids, beforeId) => ...,             // llegaron elementos de otra lista
//   })
// Con ids (no índices) funciona aunque la lista visible esté filtrada. Solo los hijos con la clase draggableClass
// cuentan; encabezados de grupo y avisos no.
export interface SortableListHandlers {
  selected?: () => string[]
  onMove?: (ids: string[], beforeId: string | null) => void
  onDrop?: (ids: string[], beforeId: string | null) => void
}

// Lugar original de cada nodo tomado (padre y siguiente nodo, incluidos los marcadores de fragmento de Vue). Al revertir
// se devuelve exactamente ahí: por índice quedaría fuera de su fragmento y Vue ya no podría moverlo ni quitarlo.
// Compartido entre listas: el onAdd de la lista destino devuelve el nodo a la de origen.
const origins = new WeakMap<HTMLElement, { parent: Node, next: Node | null }>()
function restore(node: HTMLElement) {
  const origin = origins.get(node)
  if (origin) origin.parent.insertBefore(node, origin.next)
}

export function useSortableList(
  el: Ref<HTMLElement | null | undefined>,
  options: () => Sortable.Options,
  handlers: SortableListHandlers = {},
  draggableClass = 'sortable-item',
) {
  let instance: Sortable | null = null

  const items = (parent: HTMLElement) =>
    Array.from(parent.children).filter(child => child.classList.contains(draggableClass)) as HTMLElement[]
  const idsOf = (node: HTMLElement) => (node.dataset.ids ? node.dataset.ids.split('\n') : [node.dataset.id ?? ''])
  /** Primer elemento después del soltado que no viaja con él */
  function beforeIdOf(parent: HTMLElement, node: HTMLElement, moving: string[]) {
    const list = items(parent)
    for (const next of list.slice(list.indexOf(node) + 1)) {
      const id = next.dataset.id ?? ''
      // Los encabezados de grupo (data-id "group:…") no son órdenes
      if (id && !id.startsWith('group:') && !moving.includes(id)) return id
    }
    return null
  }
  function cleanup(node: HTMLElement, parent: HTMLElement | null) {
    delete node.dataset.ids
    delete node.dataset.count
    parent?.querySelectorAll('.sortable-multi').forEach(n => n.classList.remove('sortable-multi'))
  }

  function create(node: HTMLElement) {
    return Sortable.create(node, {
      animation: 150,
      draggable: `.${draggableClass}`,
      ghostClass: 'sortable-ghost',
      chosenClass: 'sortable-chosen',
      ...options(),
      onChoose(evt) {
        origins.set(evt.item, { parent: evt.item.parentNode!, next: evt.item.nextSibling })
        // Arrastre múltiple: la tomada está seleccionada y hay más seleccionadas (en el orden en que se ven)
        const id = evt.item.dataset.id ?? ''
        const selected = handlers.selected?.() ?? []
        // Encabezado de grupo arrastrable: viajan las órdenes del grupo (data-group-ids)
        const groupIds = evt.item.dataset.groupIds?.split('\n').filter(Boolean) ?? []
        if (groupIds.length) {
          // Grupo seleccionado junto con otros grupos u órdenes: viaja toda la selección, en el orden en que se
          // seleccionó (grupo por grupo); incluye las órdenes de grupos colapsados, que no están dibujadas
          const withSelection = groupIds.every(g => selected.includes(g)) && selected.length > groupIds.length
          const ids = withSelection ? selected : groupIds
          evt.item.dataset.ids = ids.join('\n')
          evt.item.dataset.count = String(ids.length)
          items(evt.from).forEach((n) => { if (ids.includes(n.dataset.id ?? '')) n.classList.add('sortable-multi') })
        }
        else if (selected.length > 1 && selected.includes(id)) {
          // En el orden en que se seleccionaron (incluidas las de grupos colapsados)
          const ids = selected
          evt.item.dataset.ids = ids.join('\n')
          evt.item.dataset.count = String(ids.length)
          items(evt.from).forEach((n) => { if (n !== evt.item && ids.includes(n.dataset.id ?? '')) n.classList.add('sortable-multi') })
        }
      },
      onUnchoose(evt) {
        // Soltó sin mover
        if (!evt.item.parentNode || evt.from === evt.to) evt.from.querySelectorAll('.sortable-multi').forEach(n => n.classList.remove('sortable-multi'))
      },
      onUpdate(evt) {
        const ids = idsOf(evt.item)
        const beforeId = beforeIdOf(evt.from, evt.item, ids)
        // Regresar el nodo a su lugar original: Vue lo moverá al cambiar el arreglo
        restore(evt.item)
        cleanup(evt.item, evt.from)
        handlers.onMove?.(ids, beforeId)
      },
      onAdd(evt) {
        // El nodo es de la otra lista: se quita y la lista lo dibuja desde sus datos
        const ids = idsOf(evt.item)
        const beforeId = beforeIdOf(evt.to, evt.item, ids)
        if (evt.pullMode === 'clone') {
          // Origen en modo "clone": el original vuelve al lugar del clon en onRemove
          evt.item.remove()
        }
        else {
          // Origen que entrega el nodo (p. ej. del plan a las liberadas): vuelve YA a su lugar en el origen, antes de
          // avisar, para que Vue lo quite de ahí al cambiar el arreglo (si se reinsertara después, quedaría huérfano)
          restore(evt.item)
          evt.item.dataset.restored = '1'
        }
        cleanup(evt.item, evt.from)
        handlers.onDrop?.(ids, beforeId)
      },
      onRemove(evt) {
        if (evt.item.dataset.restored) {
          delete evt.item.dataset.restored
          return
        }
        // Lista de origen en modo "clone": el nodo original vuelve al lugar del clon (Vue lo sigue controlando)
        if (evt.clone?.parentNode) evt.clone.replaceWith(evt.item)
        else restore(evt.item)
        cleanup(evt.item, evt.from)
      },
      onEnd(evt) {
        cleanup(evt.item, evt.from)
      },
    })
  }

  watch(el, (node) => {
    instance?.destroy()
    instance = node ? create(node) : null
  }, { flush: 'post', immediate: true })

  // Opciones reactivas (p. ej. disabled mientras el plan está cerrado o la vista está agrupada)
  watchEffect(() => {
    const next = options()
    if (!instance) return
    instance.option('disabled', Boolean(next.disabled))
    if (next.sort !== undefined) instance.option('sort', next.sort)
  })

  onBeforeUnmount(() => {
    instance?.destroy()
    instance = null
  })
}
