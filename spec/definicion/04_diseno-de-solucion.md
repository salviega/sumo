# 04 — Diseño de la solución

> **Alcance de este documento:** diseño de producto — actores, flujos, pantallas, modelo de datos y reglas. **No define stack ni arquitectura técnica.**
> **Depende de:** [01 — Contexto y Problema](./01_contexto-y-problema.md) · [02 — Solución](./02_solucion.md) · [03 — Bounties](./03_bounties.md)

---

## 1. Principios de diseño

1. **YES + NO = 1 siempre, después de cada swap.** Ningún swap termina con los dos pools desalineados. Si el hook no puede reajustar el otro pool, el swap revierte.
2. **El LP deposita colateral y retira colateral.** El LP nunca elige rangos, nunca reparte entre pools y nunca hace split/merge a mano. Todo lo demás lo hace el hook.
3. **El trader no cambia nada.** Un swap en un pool SUMO se ve igual que en cualquier pool v4. Lo único nuevo es la fee, y se muestra en la cotización antes de firmar.
4. **El riesgo se cobra cuando ocurre.** La fee depende del tiempo que falta para la resolución, de forma determinista y visible. Nada de parámetros ocultos ni ajustes manuales del admin durante el mercado.
5. **Cada número del demo se puede verificar on-chain.** Lo que muestra la interfaz (posición, fees, comparación contra un LP normal) sale de estado del contrato o de eventos, no de cálculos solo del frontend.

---

## 2. Actores y qué hace cada uno

| Actor                              | Identidad / cuenta                 | Qué hace                                                                                                       |
| ---------------------------------- | ---------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| **LP**                             | Wallet EVM                         | Deposita USDC en un mercado, ve su posición y fees, retira.                                                    |
| **Trader**                         | Wallet EVM (directo o vía router)  | Compra o vende YES o NO contra USDC en un pool SUMO.                                                           |
| **Creador del mercado**            | Wallet EVM que despliega los pools | Registra un mercado binario existente en SUMO, crea los pools YES/USDC y NO/USDC y fija los parámetros de fee. |
| **Contrato del mercado** (externo) | Dirección del contrato             | Hace split/merge de YES + NO contra colateral y declara la resolución. No es un usuario: SUMO lo llama.        |

---

## 3. Modelo de datos

### Mercado (par SUMO)

| Campo                  | Tipo          | Notas                                                                                          |
| ---------------------- | ------------- | ---------------------------------------------------------------------------------------------- |
| `marketId`             | identificador | Une los dos pools en un par.                                                                   |
| `marketContract`       | dirección     | Contrato que hace split/merge y resuelve. Obligatorio: sin él no hay rebalanceo de inventario. |
| `collateral`           | token         | USDC (o un stablecoin de prueba). El mismo para los dos pools.                                 |
| `yesToken` / `noToken` | token         | Outcome tokens del mercado.                                                                    |
| `yesPool` / `noPool`   | pool v4       | Los dos pools YES/USDC y NO/USDC con el hook SUMO.                                             |
| `resolutionTime`       | fecha         | Fecha esperada de resolución. Define la curva de fees.                                         |
| `status`               | estado        | Ver §6.                                                                                        |

### Parámetros de fee

| Campo       | Tipo       | Notas                                                    |
| ----------- | ---------- | -------------------------------------------------------- |
| `baseFee`   | porcentaje | Fee lejos de la resolución (ej. 0.3%).                   |
| `maxFee`    | porcentaje | Fee justo antes de la resolución (ej. 5%). Tope duro.    |
| `rampStart` | duración   | Cuánto antes de `resolutionTime` empieza a subir la fee. |

Se fijan al crear el mercado y no cambian después.

### Posición del LP

| Campo                 | Tipo          | Notas                                                                                      |
| --------------------- | ------------- | ------------------------------------------------------------------------------------------ |
| `owner`               | dirección     | Wallet del LP.                                                                             |
| `marketId`            | identificador | Mercado en el que depositó.                                                                |
| `shares`              | número        | Participación en toda la liquidez del par (no por pool).                                   |
| `depositedCollateral` | monto         | USDC depositado. Sirve para mostrar ganancia/pérdida y la comparación contra un LP normal. |

### Estado del par (lo que el hook mantiene)

| Campo         | Tipo       | Notas                                                  |
| ------------- | ---------- | ------------------------------------------------------ |
| `pYes`        | precio 0–1 | Precio de YES. El de NO es siempre `1 − pYes`.         |
| `inventory`   | montos     | USDC, YES y NO que tiene el hook, sumando ambos pools. |
| `feesAccrued` | monto      | Fees acumuladas para los LPs.                          |

---

## 4. Flujos

### 4.1 Creador: registrar un mercado

1. Conecta su wallet y abre **Crear mercado**.
2. Pega la dirección del contrato del mercado. La interfaz lee y muestra los tokens YES, NO, el colateral y la fecha de resolución.
3. Elige `baseFee`, `maxFee` y `rampStart` (con valores por defecto) y ve la curva de fee dibujada.
4. Fija el precio inicial de YES (por defecto 0.50).
5. Firma una transacción que crea los dos pools con el hook y registra el par.
6. Ve el mercado en estado `Activo`, aún sin liquidez.

### 4.2 LP: depositar

1. Conecta su wallet y abre el mercado.
2. Ve precio YES/NO, liquidez total, fee actual y tiempo a la resolución.
3. Escribe cuántos USDC deposita. Ve cuántas shares recibe y cómo el hook va a repartir (split en YES + NO y liquidez en ambos pools).
4. Aprueba USDC (si hace falta) y firma el depósito.
5. Ve su posición: valor en USDC, shares, fees acumuladas.

### 4.3 Trader: swap

1. Abre el mercado (o su interfaz habitual).
2. Elige comprar o vender YES o NO y el monto.
3. Ve la cotización: precio, slippage y **fee actual** (con el tiempo que falta para la resolución).
4. Firma el swap.
5. El hook ejecuta el swap, mueve el otro pool a `1 − p`, ajusta el inventario con split/merge y cobra la fee. Todo en la misma transacción.
6. Ve los nuevos precios: YES + NO = 1.

### 4.4 LP: ver y comparar

1. Abre **Mi posición**.
2. Ve valor actual, fees ganadas y la comparación: **"Con dos pools normales tendrías X"** (calculada con el mismo historial de precios).
3. Ve la historia de rebalanceos del par (eventos del hook).

### 4.5 LP: retirar

1. En **Mi posición**, elige cuántas shares retirar.
2. Ve lo que recibe: el hook hace merge de los pares YES + NO que pueda y devuelve USDC más los tokens sobrantes.
3. Firma el retiro.
4. Si el mercado ya está `Resuelto`, recibe además el token ganador sobrante para canjearlo en el contrato del mercado.

### 4.6 Resolución

1. Llega `resolutionTime`. El par pasa a `Cerrado` y no acepta swaps.
2. El contrato del mercado declara el resultado. El par pasa a `Resuelto`.
3. Los LPs solo pueden retirar.

---

## 5. Pantallas

| Pantalla               | Qué muestra                                                                                         | Acción principal     |
| ---------------------- | --------------------------------------------------------------------------------------------------- | -------------------- |
| **Mercados**           | Lista de pares SUMO: pregunta, precio YES/NO, liquidez, fee actual, tiempo a la resolución, estado. | Abrir un mercado.    |
| **Mercado — Trade**    | Precios YES/NO, curva de fee con el punto actual, formulario de swap con la cotización.             | Hacer swap.          |
| **Mercado — Liquidez** | Liquidez total, inventario del hook, formulario de depósito con shares estimadas.                   | Depositar.           |
| **Mi posición**        | Valor, shares, fees, comparación "SUMO vs dos pools normales", historia de rebalanceos.             | Retirar.             |
| **Crear mercado**      | Datos leídos del contrato del mercado, parámetros de fee, preview de la curva.                      | Crear el par.        |
| **Simulador (demo)**   | Escenario "llega una noticia y YES pasa de 0.50 a 0.95": pérdida del LP normal vs LP SUMO.          | Correr el escenario. |

---

## 6. Reglas de negocio

**Estados del mercado:**

| Estado     | Cuándo                                                                                         |
| ---------- | ---------------------------------------------------------------------------------------------- |
| `Activo`   | Desde que se crea el par hasta `resolutionTime`. Acepta swaps, depósitos y retiros.            |
| `Cerrado`  | Desde `resolutionTime` hasta que el mercado se resuelve. Sin swaps ni depósitos; solo retiros. |
| `Resuelto` | El contrato del mercado declaró el resultado. Solo retiros.                                    |

**Transiciones:** `Activo → Cerrado` (por tiempo) y `Cerrado → Resuelto` (por el contrato del mercado). No hay vuelta atrás.

**Reglas que el sistema hace cumplir:**

- **Precio del par:** después de cada swap, `pYes + pNo = 1` (con tolerancia de redondeo). Si no se puede lograr, el swap revierte. _(Crítica: dinero.)_
- **Liquidez solo vía hook:** nadie puede agregar liquidez directo a los pools; solo con el depósito de SUMO. Si no, el hook no controlaría el inventario. _(Crítica: dinero.)_
- **Fee acotada:** la fee nunca baja de `baseFee` ni sube de `maxFee`, y solo depende del tiempo.
- **Parámetros inmutables:** los parámetros de fee y el contrato del mercado no cambian después de crear el par.
- **Solvencia en el retiro:** un LP nunca puede retirar más que su parte proporcional del inventario. _(Crítica: dinero.)_
- **Sin swaps después del cierre:** prohibido operar en `Cerrado` o `Resuelto`.
- **Un mercado, un par:** cada `marketContract` se registra una sola vez.

---

## 7. Qué queda fuera de esta versión

- **Mercados con más de dos resultados o escalares:** la regla `YES + NO = 1` es el núcleo; generalizarla a N resultados es otro diseño.
- **Rangos concentrados elegidos por el LP:** chocan con que el hook administre toda la liquidez.
- **Fees por volatilidad, tamaño de trade u oráculos:** la curva por tiempo ya cierra el problema 3 del 01 y es verificable.
- **Integraciones con partners del Hookathon:** decisión del 21 de noviembre.
- **Canje del token ganador dentro de SUMO:** lo hace el contrato del mercado.
- **Mainnet, auditoría y optimización de gas:** fuera del alcance de un hackathon.
- **App móvil y agregadores:** la demo es web.

---

## 8. Decisiones tomadas y pendientes

**Tomadas:**

- Sin partners; README con "No partner integrations".
- Demo en Unichain Sepolia (red de despliegue, no integración).
- El hook es dueño de toda la liquidez del par; el LP tiene shares del par, no posiciones por pool.
- Fee por tiempo, con parámetros fijos por mercado.
- Solo mercados binarios con colateral único.
  **Pendientes:**

- Mecánica del rebalanceo: (a) en `afterSwap` quitar liquidez del otro pool, mover su precio a `1 − p` y re-agregar; o (b) curva propia con `BeforeSwapDelta`.
- Forma de la curva de fee (lineal, exponencial) y valores por defecto de `baseFee`, `maxFee`, `rampStart`.
- Contrato del mercado para la demo: Seer real en Unichain Sepolia o un mock con split/merge.
- Cómo se calcula la comparación "dos pools normales" (on-chain con un pool sombra o off-chain desde eventos).
- Si la pantalla **Crear mercado** entra en la demo o el par se crea por script.
