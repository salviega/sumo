# 09 — Roadmap

> **Alcance de este documento:** lo que el proyecto **no** hace en esta versión y sí debería hacer después — qué, por qué, qué exige construir. **No es una promesa; es una lista ordenada de las siguientes apuestas.**
> **Depende de:** [04 — Diseño de la solución](./04_diseno-de-solucion.md) · [05 — Stack y arquitectura](./05_stack-y-arquitectura.md) · [08 — Plan de trabajo](./08_plan-de-trabajo.md)

---

## Marco

La primera versión deja limitaciones honestas, escritas en el [04](./04_diseno-de-solucion.md#7-qué-queda-fuera-de-esta-versión) y en los recortes del [08](./08_plan-de-trabajo.md#orden-y-recortes):

1. **Solo un mercado mock.** El contrato del mercado es `MockBinaryMarket`, no Seer ni otro protocolo real. _Motivo: tiempo y no saber si Seer está en Unichain Sepolia._
2. **Solo mercados binarios.** La regla YES + NO = 1 no cubre mercados de N resultados ni escalares. _Motivo: alcance; generalizarlo es otro diseño._
3. **Liquidez full range administrada por el hook.** Eficiente en capital solo cerca de 0.50; desperdicia liquidez en precios extremos. _Motivo: simplicidad del rebalanceo._
4. **Fee solo por tiempo.** No reacciona a volatilidad, a tamaño del trade ni a quién opera. _Motivo: tiempo y cero dependencias externas._
5. **Sin auditoría, sin optimización de gas, solo testnet.** _Motivo: hackathon de 3 días._
6. **Web solo para la demo.** No hay pantallas para que un LP o un trader real deposite, haga swap o vea su posición; esos flujos existen solo en los contratos y en los tests. _Motivo: el foco del Hookathon son los pools y el hook._
7. **Mecánica del rebalanceo sujeta a la compuerta del 08.** Si se terminó con `rebalance()` en el router, cualquier swap que no pase por `SumoSwapRouter` deja el par desalineado hasta el siguiente. _Motivo: limitación técnica, no decisión de producto._

---

## 1. Mercados reales

### 1a. Adaptador para Seer (Gnosis Chain / donde esté)

Implementar `IBinaryMarket` sobre el `ConditionalTokens` / router de Seer: split, merge y lectura de resolución. Exige mapear ERC-1155 o wrappers ERC-20 de Seer al par YES/NO. **Tamaño:** 3–5 días + tests en fork.

### 1b. Adaptadores para varios protocolos

Uno por protocolo con split/merge (Seer, Omen, Polymarket CTF en Polygon) y un registro de adaptadores. Hace a SUMO genérico de verdad. **Tamaño:** 1 semana por adaptador + seguridad.

---

## 2. Mercados de más de dos resultados

### 2a. N pools con suma 1

Generalizar el rebalanceo: tras un swap en un pool, repartir el ajuste entre los otros N−1 para que la suma de precios siga en 1. Exige matemática nueva y mucho más gas por swap. **Tamaño:** 2–3 semanas.

### 2b. Curva propia multi-outcome (LMSR-like) con `BeforeSwapDelta`

Un solo hook que fija los precios de todos los resultados con una función de costo (estilo LMSR) y usa los pools v4 solo como interfaz. Resuelve N resultados de raíz, pero sale de la curva de Uniswap. **Tamaño:** 1–2 meses, requiere auditoría.

---

## 3. Eficiencia de capital

### 3a. Rango dinámico alrededor del precio

El hook pone la liquidez en un rango alrededor de `p` y lo re-centra al rebalancear. Más profundidad con el mismo capital. **Tamaño:** 1–2 semanas; complica el cálculo de inventario.

### 3b. Liquidez que se retira sola cerca de la resolución

Retirar gradualmente liquidez del lado que tiende a 0 a medida que se acerca la resolución, para que el LP no quede con tokens perdedores. **Tamaño:** 1 semana; interactúa con la fee dinámica.

---

## 4. Fees que reflejan el riesgo real

### 4a. Fee por tamaño del trade

Fee mayor para trades que mueven mucho el precio (el patrón típico de quien trae información). Sin dependencias externas. **Tamaño:** 2–3 días.

### 4b. Fee por volatilidad reciente

Fee que sube después de movimientos grandes de `p` en ventanas cortas, con un oráculo propio de precios del par. **Tamaño:** 1 semana.

### 4c. Fee compartida con el creador del mercado

Parte de la fee va al creador o al protocolo del mercado, para incentivar que registren sus mercados en SUMO. **Tamaño:** 2–3 días; es más decisión de negocio que técnica.

---

## 5. Producción

### 5a. Endurecimiento

Auditoría externa, optimización de gas del rebalanceo, límites de exposición por mercado, pruebas con fork de mainnet. **Tamaño:** 3–6 semanas + costo de auditoría.

### 5b. App para LPs y traders, y analítica

Las pantallas que la demo no tiene: lista de mercados, depositar, hacer swap, ver la posición y retirar, más un indexer (Ponder / The Graph) para la historia de mercados. La comparación contra un par normal ya es on-chain desde la demo. **Tamaño:** 1–2 semanas.

---

## Orden propuesto

| #   | Qué                                                                       | Desbloquea                                                      | Tamaño              | Cuándo                                                              |
| --- | ------------------------------------------------------------------------- | --------------------------------------------------------------- | ------------------- | ------------------------------------------------------------------- |
| 1   | Si quedó vía router: mover el rebalanceo dentro del hook (o curva propia) | Que cualquier swap, por cualquier router, mantenga YES + NO = 1 | 1–2 semanas         | Inmediato tras el Demo Day (11 dic)                                 |
| 2   | 1a — Adaptador Seer                                                       | Primer mercado real; usuarios reales                            | 3–5 días            | Diciembre 2026                                                      |
| 3   | 4a — Fee por tamaño del trade                                             | Mejor protección contra informados sin oráculos                 | 2–3 días            | Diciembre 2026                                                      |
| 4   | 3b — Retiro gradual cerca de la resolución                                | Que el LP no termine con tokens en 0                            | 1 semana            | Enero 2027                                                          |
| 5   | 5a — Auditoría y gas                                                      | Mainnet                                                         | 3–6 semanas         | Q1 2027, si hay financiamiento (grant de Uniswap Foundation u otro) |
| 6   | 1b — Más adaptadores                                                      | SUMO como capa genérica de liquidez                             | 1 semana c/u        | Q1–Q2 2027                                                          |
| 7   | 2a/2b — Más de dos resultados                                             | Elecciones, deportes con empate, etc.                           | 2 semanas – 2 meses | Q2 2027                                                             |

---

## Lo que no entra en ningún roadmap

- **Nunca un swap que deje YES + NO ≠ 1.** Si una mejora lo arriesga, se descarta.
- **Nunca admin keys sobre fondos.** Nadie puede pausar, mover el inventario ni cambiar las fees de un mercado ya creado.
- **Nunca pedir al LP que haga split/merge o elija pools a mano.** Deposita colateral, retira colateral.
- **Nunca un oráculo que decida el resultado del mercado.** SUMO lee la resolución del protocolo del mercado; no la define.
- **Nunca fees ocultas o discrecionales.** Toda fee sale de una fórmula pública y se muestra antes de firmar.
