# 06 · Códigos de scrap según ICC-8.7-03 (catálogo y Andon IMPLEMENTADOS; preguntas §5 abiertas)

Revisión 2 del 2026-12-03.

**Implementado** (el usuario pidió la tarjeta de Andon con los códigos del procedimiento según la estación): migración
015 (`master.scrap_code`, `master.scrap_line`, categorías y operación de Oracle en `master.operation`, campos de la tarjeta
azul en `event.scrap`, `local.station_scrap_context`, `local.record_scrap` con código, folio y causa); 327 códigos,
letras de línea y categorías por operación en el catálogo cifrado; `GET /api/andon/scrap-codes`; tarjeta de scrap de
Andon. Las categorías llevan familia (`COILS:MOLDING`, `NUMATICS:FINALS`, `RHNG:ASSEMBLY`, `ADDITIONAL`…) porque el
catálogo COILS comparte rango con Numatics y RHNG. 8215-2 = 8215 II (O) deducido del nombre; Tescom, 551 y 158/159 sin
asignar. Base: instrucción **ICC-8.7-03 Rev. 19** "Manejo de scrap del área de fabricación,
ensamble, bobinas, Tescom y retornos del cliente" (PDF en `docs/`, fuera de git). Decisión del usuario: **apegarse al
procedimiento**. Hoy `event.scrap` guarda el motivo como texto libre (`reason_code`); esta propuesta lo cambia por los
códigos oficiales, con la letra de línea y el folio de la tarjeta azul.

## 1. Lo que dice el procedimiento (resumen)

- **Tarjeta azul foliada** (FCC-8.7-04), controlada por MRB: número de parte, nombre, orden de trabajo, cantidad,
  centro de trabajo, número de empleado, **código de causa**, **código de falla**, localización (inspección / piso /
  almacén), descripción, número de NC, sello del auditor y fecha.
- **Válvulas, Coils y RHNG:** el código de falla lleva la **letra de la línea** separada por guion (`33-B`).
- **Referencia en Oracle** (campo *Reference* / *Comment*): `<código de área><folio>-<código>[-<línea>]`, p. ej.
  `CO926304-34-A`. Códigos de área: AMT (AM), CO (Coils), NU (Numatics), FAAS (Fabricación), EN (Ensamble),
  ACT (Actuadores), TESA (Tescom Ensamble), TESF (Tescom Fabricación).
- **Coils:** subensambles se dan de baja en la **operación 30**; bobinas terminadas en la **operación 200**;
  componentes, alambre magneto y cable por *Miscellaneous Transaction* (auditor de calidad); alambre y cable a
  contenedor bajo llave (FCC-8.7-03). El epóxico desechado sigue el mismo proceso (excepto cull / araña).
- **Costo ≥ $100 USD** por componente: no se captura directo; decide el ingeniero de calidad (captura, NC externo o
  NC interno con 5 porqués). Autorización: $100–500 líder de manufactura, $500–1,000 gerente de materiales,
  > $1,000 director de operaciones.

## 2. Catálogos

| Catálogo | Tablas | Códigos | Notas |
|---|---|---|---|
| `AM` | 1 | 1–25 | |
| `FABRICATION` | 2 y S&S | 1–27; SL1–22, SP1–35, CH1–7, HT1–8, G1–4 | Sleeves, Spools, Crossholes, Tratamiento térmico, Generales |
| `VALVES` | 3 | 1–33 | Con letra de línea (tabla 4) |
| `COILS` | 5, 6, 7, 8 | 1–102 | Un solo rango sin repetidos: Coils (Ensamble 1–7, Moldeo 8–31, Finales 32–36), Numatics 37–60, RHNG 61–81, Adicionales 82–102. Con letra de línea (tabla 9) |
| `TESCOM_ASSY` | 10 | 1–43 | |
| `TESCOM_FAB` | 11 | 1–21 | |

Cada código guarda su **categoría** del procedimiento (Ensamble, Moldeo, Finales, Adicionales, Sleeves…): la
estación ofrece primero los de su proceso (p. ej. una prensa de moldeo: Moldeo + Adicionales) y deja buscar en todo
el catálogo de su área.

**Letras de línea** (tablas 4 y 9) ligadas a `master.line`. Confirmadas por el usuario: **B = M6**
(planner code Coils GL6), **C = EP** (EPX). Pendientes: **F RHI** (¿RH1?) y las letras de **FLEXY** y **ESP**
(no están en la tabla 9).

## 3. Esquema propuesto

```sql
-- Catálogo de códigos (datos del procedimiento; se carga con el catálogo cifrado y se actualiza con cada revisión)
CREATE TABLE master.scrap_code (
  catalog     text NOT NULL CHECK (catalog IN ('AM','FABRICATION','VALVES','COILS','TESCOM_ASSY','TESCOM_FAB')),
  code        text NOT NULL,                 -- '34', 'SL12', 'HT3'
  description text NOT NULL,                 -- tal como el procedimiento (español)
  category    text,                          -- 'ASSEMBLY', 'MOLDING', 'FINALS', 'ADDITIONAL', 'SLEEVES'…
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (catalog, code)
);

-- Área del procedimiento por área/línea de EPS: código de área de Oracle, catálogo y letra de línea
CREATE TABLE master.scrap_line (
  line_id     text PRIMARY KEY REFERENCES master.line,
  area_code   text NOT NULL CHECK (area_code IN ('AMT','CO','NU','FAAS','EN','ACT','TESA','TESF')),
  catalog     text NOT NULL,
  line_letter text CHECK (line_letter ~ '^[A-Z]$')  -- solo Válvulas, Coils y RHNG
);

-- Operación → categorías sugeridas y operación de Oracle para la baja (Coils: 30 subensamble, 200 terminada)
ALTER TABLE master.operation
  ADD COLUMN scrap_categories text[],
  ADD COLUMN oracle_scrap_operation integer;

-- event.scrap: campos del procedimiento (reason_code queda para compatibilidad)
ALTER TABLE event.scrap
  ADD COLUMN scrap_catalog text,
  ADD COLUMN scrap_code    text,             -- código de falla (tablas del procedimiento)
  ADD COLUMN cause_code    text,             -- código de causa de la tarjeta azul (el procedimiento no lo cataloga)
  ADD COLUMN area_code     text,
  ADD COLUMN line_letter   text,
  ADD COLUMN card_folio    text,             -- folio de la tarjeta azul
  ADD COLUMN oracle_reference text;          -- <área><folio>-<código>[-<línea>], armado por EPS
```

`local.record_scrap` recibe el código (validado contra el catálogo del área de la estación), el folio y el código de
causa; arma la referencia de Oracle. Sin folio el scrap se registra igual (la tarjeta puede llenarse después) y queda
marcado como pendiente de folio.

## 4. Pantallas

- **Andon → Scrap:** cantidad (como hoy), **código** (lista con búsqueda; primero las categorías del proceso de la
  estación, cada código con su descripción), código de causa (texto, como en la tarjeta), **folio de la tarjeta azul**
  y nota. Vista previa de la referencia de Oracle (`CO926304-34-B`) con botón de copiar.
- **Scrap del turno** (Andon y supervisión): por código y por línea, con folios pendientes.
- **Aviso de costo:** si el ERP entrega el costo de la pieza y es ≥ $100 USD, aviso de que la captura en Oracle
  requiere al ingeniero de calidad (EPS no bloquea el registro).

## 5. Preguntas para aprobar

1. **Letras de línea:** ¿F (RHI) = RH1? ¿Qué letra usan FLEXY y ESP?
2. **Código de causa:** la tarjeta lo pide pero el procedimiento no define su lista. Propuesta: texto libre opcional
   (como en la tarjeta) hasta que calidad lo defina. ¿De acuerdo?
3. ~~Costo para el aviso de $100~~ **Resuelto (2026-12-03):** costo estándar del end item (padre). Node-RED lo consulta
   al activar la orden (`p_std_cost`, o `local.set_work_order_cost` si llega después); el scrap guarda costo, valor y
   `quality_review` (≥ 100 USD) y la tarjeta muestra el aviso (migración 016).
4. **Unidad de merma y purga** (códigos 86 y 87): ¿se registran en piezas o en peso (lb)? Hoy el scrap de EPS es en
   piezas.
6. **Datos automáticos (2026-12-03, implementado):** cada scrap guarda orden, número de parte, molde, Mold Counter y
   ciclos del molde desde el montaje; los pone el sistema, no se capturan.
5. **¿Quién captura en EPS?** Propuesta: el operador en la estación (como hoy el scrap por ciclo); la captura en Oracle
   sigue igual (líder o auditor), copiando la referencia que arma EPS.
