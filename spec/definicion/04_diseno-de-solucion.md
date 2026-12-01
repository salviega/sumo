# 04 — Diseño de la solución

> **Alcance de este documento:** diseño de producto — actores, flujos, pantallas, modelo de datos y reglas. **No define stack ni arquitectura técnica.**
> **Depende de:** [01 — Contexto y Problema](./01_contexto-y-problema.md) · [02 — Solución](./02_solucion.md) · [03 — Bounties](./03_bounties.md)

---

## 1. Principios de diseño

1. **YES + NO = 1 siempre, después de cada swap.** Ningún swap termina con los dos pools desalineados. Si el hook no puede reajustar el otro pool, el swap revierte.
2. **El LP deposita colateral y retira colateral.** El LP nunca elige rangos, nunca reparte entre pools y nunca hace split/merge a mano. Todo lo demás lo hace el hook.
3. **El trader no cambia nada.** Un swap en un pool SUMO se ve igual que en cualquier pool v4. Lo único nuevo es la fee, y se muestra en la cotización antes de firmar.
4. **El riesgo se cobra cuando ocurre.** La fee depende del tiempo que falta para la resolución, de forma determinista y visible. Nada de parámetros ocultos ni ajustes manuales del admin durante el mercado.
5. **Cada número del demo se puede verificar on-chain.** Lo que muestra la interfaz (precios, valor del LP, fees, comparación contra un LP normal) sale de estado del contrato o de eventos, no de cálculos solo del frontend. Por eso la comparación se hace contra **pools normales reales**, no contra una fórmula.
6. **El foco es el par de pools y el hook.** La demo existe para que se vea el hook trabajando. El presentador firma una sola transacción (crear la pregunta) y el resto lo hacen bots.
7. **Primero local, después testnet.** Nada se despliega en Unichain Sepolia sin haber corrido antes, completo, en Anvil.

---

## 2. Actores y qué hace cada uno

| Actor                              | Identidad / cuenta                 | Qué hace                                                                                                       |
| ---------------------------------- | ---------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| **LP**                             | Wallet EVM                         | Deposita USDC en un mercado, ve su posición y fees, retira.                                                    |
| **Trader**                         | Wallet EVM (directo o vía router)  | Compra o vende YES o NO contra USDC en un pool SUMO.                                                           |
| **Creador del mercado**            | Wallet EVM que despliega los pools | Registra un mercado binario existente en SUMO, crea los pools YES/USDC y NO/USDC y fija los parámetros de fee. |
| **Contrato del mercado** (externo) | Dirección del contrato             | Hace split/merge de YES + NO contra colateral y declara la resolución. No es un usuario: SUMO lo llama.        |

**En la demo,** estos roles los juegan:

| Rol en la demo   | Identidad                               | Qué hace                                                                                                                                                                                  |
| ---------------- | --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Presentador**  | Su wallet (RainbowKit)                  | Escribe la pregunta y firma **una** transacción, que crea la pregunta en el mock, el par SUMO y el par normal, y los fondea con el mismo capital. Después le da **Start** sin firmar nada. |
| **Bot informado** | Wallet de bot (servidor)               | Trae "la noticia": compra YES hasta llevarlo de 0.50 a 0.95.                                                                                                                              |
| **Bot de ruido** | Wallet de bot (servidor)                | Trades chicos en ambos sentidos, antes y después de la noticia.                                                                                                                           |
| **Bot arbitrajista** | Wallet de bot (servidor)            | Busca YES + NO ≠ 1 y lo corrige con split/merge, quedándose la ganancia. En el par normal la encuentra; en el par SUMO no hay brecha que tomar.                                            |
| **LP**           | La factory de la demo                   | Su capital es el depósito inicial: 2,000 USDC en SUMO y 2,000 USDC repartidos en los dos pools normales.                                                                                  |

Los bots informado y de ruido hacen **exactamente los mismos trades, en el mismo orden**, en el par SUMO y en el par normal. El guion es determinista (semilla fija), así que la demo se puede repetir y da los mismos números.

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

### Par normal (solo para la demo)

| Campo                    | Tipo    | Notas                                                                         |
| ------------------------ | ------- | ----------------------------------------------------------------------------- |
| `plainYesPool` / `plainNoPool` | pool v4 | YES/USDC y NO/USDC **sin hook**, fee fija (0.3%), mismo precio inicial (0.50). |
| `plainDeposit`           | monto   | Mismo capital que el LP de SUMO (2,000 USDC), repartido entre los dos pools.  |

Es la referencia de "lo que pasa hoy". Comparte el mercado (los mismos tokens YES/NO) con el par SUMO.

### Estado del par (lo que el hook mantiene)

| Campo         | Tipo       | Notas                                                  |
| ------------- | ---------- | ------------------------------------------------------ |
| `pYes`        | precio 0–1 | Precio de YES. El de NO es siempre `1 − pYes`.         |
| `inventory`   | montos     | USDC, YES y NO que tiene el hook, sumando ambos pools. |
| `feesAccrued` | monto      | Fees acumuladas para los LPs.                          |

---

## 4. Flujos

### 4.1 Presentador: crear la pregunta (la única firma de la demo)

1. Abre la pantalla **Demo** y conecta su wallet.
2. Escribe la pregunta (por ejemplo, "Will the Fed cut rates in December?") y elige cuándo cierra (por defecto, en 15 minutos).
3. Ve lo que va a pasar: se crea la pregunta en el mercado mock, un par SUMO y un par normal, cada uno con 2,000 USDC de prueba, los dos a 0.50.
4. Firma **una** transacción (`createQuestion`).
5. Ve los dos paneles, SUMO y Normal, con los mismos precios y el mismo valor del LP. El botón **Start demo** se habilita.

### 4.2 Demo: Start

1. El presentador le da **Start demo**. No firma nada: los bots usan sus propias wallets en el servidor.
2. Los bots siguen un guion fijo, y cada trade se ejecuta igual en los dos pares:
   - **Ruido:** trades chicos en ambos sentidos.
   - **Noticia:** el bot informado compra YES hasta llevarlo de 0.50 a 0.95.
   - **Ruido** otra vez.
3. Después de cada trade, el **arbitrajista** busca YES + NO ≠ 1. En el par normal la encuentra, la corrige con split/merge y se queda la ganancia. En el par SUMO no encuentra brecha, porque el hook ya reajustó el pool hermano dentro del mismo swap.
4. Mientras tanto la pantalla actualiza, para cada par, los precios YES y NO y su suma, el valor del LP frente a los 2,000 iniciales, las fees cobradas y lo que se llevó el arbitrajista. También muestra cada trade con enlace a la tx.
5. Al terminar, la pantalla deja el resultado final: el LP normal perdió ≈ 427 USDC y el LP de SUMO, menos (el número real sale de la cadena).

### 4.3 Flujos de contrato sin pantalla

Los flujos de abajo existen en los contratos y se prueban en Foundry, pero en esta versión no tienen pantalla: en la demo los ejecutan la factory (depósito) y los bots (swaps).

### 4.3.1 LP: depositar

1. Aprueba USDC y llama a `deposit` con el monto.
2. El hook hace split en YES + NO y pone la liquidez en ambos pools.
3. Recibe shares del par, proporcionales al inventario.

### 4.3.2 Trader: swap

1. Elige comprar o vender YES o NO y el monto, y obtiene la cotización con la **fee actual**.
2. Firma el swap contra `SumoSwapRouter`.
3. El hook ejecuta el swap, mueve el otro pool a `1 − p`, ajusta el inventario con split/merge y cobra la fee. Todo en la misma transacción.
4. Los nuevos precios cumplen YES + NO = 1.

### 4.3.3 LP: retirar

1. Elige cuántas shares retirar.
2. El hook hace merge de los pares YES + NO que pueda y devuelve USDC más los tokens sobrantes.
3. Si el mercado ya está `Resuelto`, recibe además el token ganador sobrante para canjearlo en el contrato del mercado.

### 4.4 Resolución

1. Llega `resolutionTime`. El par pasa a `Cerrado` y no acepta swaps.
2. El contrato del mercado declara el resultado. El par pasa a `Resuelto`.
3. Los LPs solo pueden retirar.

---

## 5. Pantallas

Una sola pantalla: **Demo** (`/`).

| Zona                 | Qué muestra                                                                                                                                          | Acción                                   |
| -------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| **Pregunta**         | Formulario: pregunta y cuándo cierra. Después de crearla: la pregunta, el estado y el tiempo al cierre.                                              | **Create question** (la única firma).    |
| **Control**          | Si los bots están corriendo, en qué paso del guion van (ruido / noticia / ruido).                                                                     | **Start demo** (sin firma).              |
| **SUMO \| Normal**   | Dos paneles iguales: precio YES y NO y **su suma**, valor del LP frente a los 2,000 iniciales, fees cobradas, lo que se llevó el arbitrajista. En SUMO, además, la fee "ahora" sobre la curva. | —                                        |
| **Trades**           | Feed de cada trade de los bots, en los dos pares, con enlace a la tx.                                                                                 | —                                        |
| **Resultado**        | Al final: "+X USDC vs plain LP", con los dos números que salen de la cadena.                                                                          | —                                        |

Las pantallas de Mercados, Liquidez, Mi posición y Crear mercado (con dirección de un mercado existente) quedan en el [09](./09_roadmap.md).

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
- **Pantallas para LPs y traders reales:** depositar, hacer swap y ver la posición existen en los contratos y en los tests, pero la web solo tiene la pantalla de demo.

---

## 8. Decisiones tomadas y pendientes

**Tomadas:**

- Integración de partner: Unichain (desde el 1 dic); ningún otro partner.
- Demo en Unichain Sepolia (red de despliegue, no integración).
- El hook es dueño de toda la liquidez del par; el LP tiene shares del par, no posiciones por pool.
- Fee por tiempo, con parámetros fijos por mercado.
- Solo mercados binarios con colateral único.
- Contrato del mercado de la demo: un mock con split/merge, uno por pregunta.
- Demo con bots: el presentador firma solo "crear la pregunta"; los bots hacen los trades con un guion fijo.
- La comparación es contra **un par normal real** (pools v4 sin hook, fee 0.3%), con el mismo capital y los mismos trades. Se lee on-chain.
- Primero local (Anvil), después testnet.

**Pendientes:**

- Mecánica del rebalanceo: (a) en `afterSwap` quitar liquidez del otro pool, mover su precio a `1 − p` y re-agregar; o (b) vía router en la misma tx. La decide el spike.
- Valores de la curva de fee. Propuesta para mercados reales: 0.3% / 5% / 7 días. Para la demo: cierra en 15 min con rampa de 10 min, para que la fee suba en vivo.
