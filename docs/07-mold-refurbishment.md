# 07 · Plan de refaccionamiento de moldes (interpretación del levantamiento)

Fuente: *6. Moldes vs modelos 18 Sep 25_v2.xlsx* (en `docs/`, fuera de git: trae costos y proveedores). Levantamiento de
un compañero, **en proceso**: completo para los moldes; las refacciones solo para 12 de los 28 moldes. Los datos se
cargan con el catálogo cifrado (`secrets/catalog.sql`); aquí solo la estructura y lo que se deduce.

## 1. Qué trae

| Hoja | Contenido |
|---|---|
| Moldes Fase 1 | 5 moldes (MXX Leads RHII) con refacciones y consumibles completos |
| Moldes Fase 2 | 24 moldes (repite uno de Fase 1); Coils RHII y RHI; refacciones de una parte, seguimiento del levantamiento |

Por molde: **Tooling #** (número del dado), **Product model** (familia que moldea: tamaño M5/M6/M12/M25/MXX, salida
Leads/Spade/Dual, AC/DC y generación RHI/RHII), **Cavities**, **Transfer Press** (prensas compatibles P1–P8),
*Validated* (todos Y), *Need replace* y comentarios (fuera de servicio, cavidades sin refacción).

Por refacción: nombre, número de parte (T… de herramental), cantidad instalada en el molde, plano (Dwg), **vida útil
en ciclos** (100K refacciones, 10K consumibles), **Max-Min** de inventario, tiempo de entrega, costo y proveedor.
Consumibles con **# de control MRO** (eyectores, resortes, resistencias).

## 2. Cómo se usa en EPS (migración 016)

- `master.mold`: `mold_id` = Tooling #, `description` y `product_model` = Product model, `cavity_count`,
  `presses` (compatibles), `needs_replacement`, `notes`. 28 moldes (el 56 aparece dos veces, Leads y Spade: un solo
  molde con los dos modelos).
- `master.mold_spare_part`: refacciones (`SPARE`) y consumibles (`CONSUMABLE`) por molde, con vida en ciclos, mínimo /
  máximo, entrega, costo y proveedor. Renglones repetidos del levantamiento se omiten; resistencias, eyectores y
  resortes son consumibles aunque estén bajo *Spare parts*. La columna de proveedor solo se toma en renglones con costo
  o entrega (en los demás es el responsable del levantamiento, que no se guarda).
- Los moldes aparecen en el catálogo de Andon al montar y en Mold Inventory Control.

## 3. Lo que se deduce y queda por hacer

- **Desgaste por ciclos:** con el Mold Counter (ciclos por molde) y la vida de cada refacción, EPS puede avisar
  cuándo toca cambiar consumibles (cada 10K) y revisar refacciones (cada 100K). Falta registrar el **cambio** de cada
  refacción para reiniciar su cuenta (evento nuevo) y el **intervalo de mantenimiento** por molde (`pm_interval_cycles`;
  propuesta: 10K, la vida de los consumibles).
- **Inventario de refacciones:** Max-Min por número de parte (compartido entre moldes) contra existencias de MRO.
- **Prensas:** `presses` permite avisar al montar un molde en una prensa no compatible; falta ligar cada estación de
  prensa con su número (P1–P8).
- **Estado inicial:** moldes fuera de servicio (56, 22) y en reparación externa (4) se marcan desde Mold Inventory
  Control; cavidades sin refacción (14, 16, 20) se desactivan desde Andon al montar.

## 4. Preguntas

1. ¿El Tooling # es lo que trae la etiqueta del dado (lo que se escanea al montar)?
2. ¿Qué significa la columna sin título junto a *Validated* (valor 1 en algunos moldes)?
3. ¿Cada estación de prensa corresponde a P1–P8? ¿Cuál es cuál?
4. ¿Ciclos acumulados de cada molde antes de EPS (`base_cycle_count`) y su ubicación en rack?
