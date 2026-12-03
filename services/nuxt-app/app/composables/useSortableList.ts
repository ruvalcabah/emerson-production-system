import Sortable from 'sortablejs'

// Arrastrar y soltar sobre una lista renderizada por Vue (SortableJS): mouse y pantalla táctil.
// Sortable mueve nodos del DOM; Vue debe seguir siendo el dueño de la lista. Por eso cada movimiento se revierte en el
// DOM y se avisa con índices para que la pantalla cambie su arreglo y Vue vuelva a dibujar:
//   useSortableList(listEl, () => ({ group: 'plan', handle: '.drag-handle', disabled: !canEdit.value }), {
//     onMove: (from, to) => ...,          // reordenó dentro de la lista
//     onDrop: (id, index) => ...,         // llegó un elemento de otra lista (data-id del elemento)
//   })
// Solo los hijos con la clase draggableClass cuentan para los índices.
export interface SortableListHandlers {
  onMove?: (from: number, to: number) => void
  onDrop?: (id: string, index: number) => void
}

export function useSortableList(
  el: Ref<HTMLElement | null | undefined>,
  options: () => Sortable.Options,
  handlers: SortableListHandlers = {},
  draggableClass = 'sortable-item',
) {
  let instance: Sortable | null = null

  const items = (parent: HTMLElement) => Array.from(parent.children).filter(child => child.classList.contains(draggableClass))

  function create(node: HTMLElement) {
    return Sortable.create(node, {
      animation: 150,
      draggable: `.${draggableClass}`,
      ghostClass: 'sortable-ghost',
      chosenClass: 'sortable-chosen',
      ...options(),
      onUpdate(evt) {
        const from = evt.oldDraggableIndex ?? 0
        const to = evt.newDraggableIndex ?? 0
        // Regresar el nodo a su lugar original: Vue lo moverá al cambiar el arreglo
        evt.item.remove()
        evt.from.insertBefore(evt.item, items(evt.from)[from] ?? null)
        handlers.onMove?.(from, to)
      },
      onAdd(evt) {
        // El nodo es de la otra lista: se quita y la lista lo dibuja desde sus datos
        const id = evt.item.dataset.id ?? ''
        evt.item.remove()
        handlers.onDrop?.(id, evt.newDraggableIndex ?? 0)
      },
      onRemove(evt) {
        // Lista de origen en modo "clone": el nodo original vuelve al lugar del clon (Vue lo sigue controlando)
        if (evt.clone?.parentNode) evt.clone.replaceWith(evt.item)
        else evt.from.insertBefore(evt.item, items(evt.from)[evt.oldDraggableIndex ?? 0] ?? null)
      },
    })
  }

  watch(el, (node) => {
    instance?.destroy()
    instance = node ? create(node) : null
  }, { flush: 'post', immediate: true })

  // Opciones reactivas (p. ej. disabled mientras el plan está cerrado o el usuario no es admin)
  watchEffect(() => {
    const next = options()
    if (instance) instance.option('disabled', Boolean(next.disabled))
  })

  onBeforeUnmount(() => {
    instance?.destroy()
    instance = null
  })
}
