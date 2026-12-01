# 05 — Stack y arquitectura

> **Alcance de este documento:** cómo se construye — decisiones técnicas, arquitectura, dónde vive el estado, permisos, costos y riesgos. **No repite el diseño de producto.**
> **Depende de:** [04 — Diseño de la solución](./04_diseno-de-solucion.md) · [03 — Bounties](./03_bounties.md)

---

## 1. Decisiones

| Decisión                | Se elige                                                                                      | Se descarta                               | Por qué                                                                                                                                       |
| ----------------------- | --------------------------------------------------------------------------------------------- | ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| Protocolo AMM           | Uniswap v4 con hook                                                                           | v3, AMM propio                            | Es el requisito del Hookathon; v4 da hooks, flash accounting y fees dinámicas nativas.                                                        |
| Mecánica del rebalanceo | **Propuesta:** hook dueño de la liquidez; en `afterSwap` reajusta el pool hermano a `1 − p`   | Curva propia con `BeforeSwapDelta`        | Reutiliza la curva de v4 (menos matemática propia que auditar) y se puede probar por partes. _Pendiente de confirmar con un spike (ver §11)._ |
| Liquidez                | Full range, solo el hook la agrega (`beforeAddLiquidity` revierte si el sender no es el hook) | Rangos concentrados por LP                | El hook necesita controlar todo el inventario para reajustar.                                                                                 |
| Shares del LP           | ERC-20 por mercado emitido por el hook                                                        | ERC-721 por posición (estilo v3)          | Una sola posición fungible por par; más simple de calcular y mostrar.                                                                         |
| Fee                     | Fee dinámica de v4 (`DYNAMIC_FEE_FLAG`), calculada en `beforeSwap` por tiempo                 | Fee fija por pool; oráculo de volatilidad | Cierra el problema 3 del 01 sin dependencias externas.                                                                                        |
| Contrato del mercado    | **Mock** `MockBinaryMarket` con `split`/`merge`/`resolve` + interfaz `IBinaryMarket`          | Seer real en Unichain Sepolia             | No dependemos de que Seer esté desplegado allí; la interfaz deja conectar Seer después.                                                       |
| Colateral               | `MockUSDC` (ERC-20, 6 decimales)                                                              | USDC de testnet                           | Mint libre para la demo.                                                                                                                      |
| Red                     | Unichain Sepolia                                                                              | Sepolia, Base Sepolia                     | Las pools de la demo corren ahí; v4 desplegado. No se reclama como integración.                                                               |
| Framework de contratos  | Foundry + v4-template (`v4-core`, `v4-periphery`)                                             | Hardhat                                   | Estándar en UHI; tests rápidos y fuzzing.                                                                                                     |
| Frontend                | Next.js + wagmi + viem + RainbowKit                                                           | Reusar el mock HTML                       | El mock no firma transacciones; esto sí. Se mantiene el brand del deck.                                                                       |
| Datos históricos        | Lectura de eventos con viem (`getLogs`)                                                       | Subgraph / indexer                        | Pocos mercados y poco volumen; un indexer es tiempo que no tenemos.                                                                           |
| Hosting frontend        | Vercel                                                                                        | Servidor propio                           | Gratis y deploy en un comando.                                                                                                                |

---

## 2. Arquitectura

```
                 ┌──────────────────────────┐
   Wallet ──────▶│  Frontend (Next.js)      │
   (LP/Trader)   │  wagmi + viem            │
                 └──────┬───────────┬───────┘
          firma tx      │           │  lectura (eth_call, getLogs)
                        ▼           ▼
   ─────────────────────── Unichain Sepolia ───────────────────────
                 ┌──────────────────────────┐
                 │  SumoRouter (periphery)  │  deposit / withdraw / swap
                 └──────┬───────────────────┘
                        │ unlock()
                        ▼
                 ┌──────────────────────────┐     ┌──────────────────┐
                 │  PoolManager (v4)        │◀───▶│  SumoHook        │
                 │  ├─ pool YES/USDC        │hooks│  - fee dinámica  │
                 │  └─ pool NO/USDC         │     │  - rebalanceo    │
                 └──────────────────────────┘     │  - shares ERC-20 │
                                                  └────────┬─────────┘
                                                           │ split / merge
                                                           ▼
                                                  ┌──────────────────┐
                                                  │ MockBinaryMarket │
                                                  │ (YES, NO, USDC)  │
                                                  └──────────────────┘
```

**Cómo se hablan:** el usuario firma contra `SumoRouter`, que abre `unlock()` en el `PoolManager`. El `PoolManager` llama a `SumoHook` en `beforeSwap` (fee) y `afterSwap` (rebalanceo). Dentro del mismo `unlock`, el hook modifica la liquidez del pool hermano, llama a `split`/`merge` del mercado y liquida deltas. Todo en una transacción.

**Qué no habla con qué:**

- El frontend nunca escribe estado propio: no hay backend ni base de datos.
- Nadie agrega liquidez directo al `PoolManager` en pools SUMO: el hook lo bloquea en `beforeAddLiquidity`.
- El hook no consulta oráculos externos; la fee solo depende de `block.timestamp`.
- Solo el hook llama a `split`/`merge` con el inventario del par.

---

## 3. Estructura del proyecto

```
sumo/
├── contracts/                # Foundry
│   ├── src/
│   │   ├── SumoHook.sol
│   │   ├── SumoRouter.sol
│   │   ├── libraries/FeeCurve.sol
│   │   ├── interfaces/IBinaryMarket.sol
│   │   └── mocks/{MockBinaryMarket,MockUSDC}.sol
│   ├── test/
│   │   ├── SumoHook.t.sol          # flujos
│   │   ├── Invariants.t.sol        # YES+NO=1, solvencia
│   │   ├── FeeCurve.t.sol
│   │   └── Comparison.t.sol        # SUMO vs 2 pools normales
│   └── script/Deploy.s.sol
├── web/                      # Next.js
│   ├── app/{markets,market/[id],position}/
│   └── lib/{contracts,abi}/
└── README.md                 # "No partner integrations"
```

Monorepo simple: los ABIs y direcciones desplegadas se copian de `contracts/` a `web/lib` en el deploy.

---

## 4. Dónde vive el estado

No hay base de datos. Todo vive on-chain.

| Dato                                                                       | Fuente de verdad                                                      | Cómo se lee                             |
| -------------------------------------------------------------------------- | --------------------------------------------------------------------- | --------------------------------------- |
| Precios YES/NO                                                             | `PoolManager` (`sqrtPriceX96` de cada pool)                           | `StateLibrary.getSlot0` vía `eth_call`  |
| Registro del par (tokens, pools, mercado, `resolutionTime`, params de fee) | Storage de `SumoHook`                                                 | getter `markets(marketId)`              |
| Inventario del par                                                         | Liquidez en `PoolManager` + saldos del hook                           | getter `inventory(marketId)`            |
| Shares del LP                                                              | ERC-20 de shares en `SumoHook`                                        | `balanceOf`                             |
| Fees acumuladas                                                            | Dentro de la liquidez (se autocapitalizan)                            | Derivado de `inventory` / `totalShares` |
| Historia de rebalanceos y swaps                                            | Eventos `Rebalanced`, `Swap`, `Deposit`, `Withdraw`                   | `getLogs` desde el frontend             |
| Comparación vs 2 pools normales                                            | Calculada en el frontend con el historial de precios                  | Fórmula de IL sobre eventos             |
| Estado del mercado (Activo/Cerrado/Resuelto)                               | `block.timestamp` vs `resolutionTime` + `MockBinaryMarket.resolved()` | getter `status(marketId)`               |

---

## 5. YES + NO = 1 al final de cada swap, y el LP nunca puede sacar más de lo que es suyo

**Invariante 1 (precio del par):** al terminar `afterSwap`, `|pYes + pNo − 1| ≤ ε` (ε = 1 tick de tolerancia). Se garantiza en el contrato: `afterSwap` calcula el precio objetivo del pool hermano, lo reajusta y al final hace `require`. Si no se cumple, revierte todo el swap.

**Invariante 2 (solvencia):** el valor que el hook puede devolver (liquidez de ambos pools + saldos de YES, NO y USDC) es siempre ≥ lo que suman las shares emitidas. Se garantiza porque solo el hook mueve liquidez, las shares se emiten y queman en proporción exacta al inventario, y todos los deltas se liquidan antes de cerrar el `unlock` (si no, el `PoolManager` revierte).

**Invariante 3 (acceso):** nadie fuera del hook agrega liquidez a pools SUMO. `beforeAddLiquidity` revierte si `sender != address(this)`.

**Cómo se verifica:**

- Test de invariantes de Foundry con un handler que hace swaps aleatorios (YES/NO, compra/venta, montos), depósitos y retiros de varios LPs. Tras cada llamada: comprueba invariante 1 y 2. Se espera 0 violaciones en ≥ 10,000 corridas.
- Test que intenta `modifyLiquidity` directo al `PoolManager` en un pool SUMO: se espera revert.
- Test que intenta retirar más shares de las que se tienen, o retirar dos veces: se espera revert.
- Test que intenta swap después de `resolutionTime`: se espera revert.

---

## 6. Rebalanceo en `afterSwap` y fee por tiempo

**Rebalanceo** (se dispara tras un swap en el pool A; B es el hermano):

1. Leer el nuevo precio de A: `pA`. Objetivo de B: `pB* = 1 − pA`.
2. Quitar toda la liquidez del hook en B (`modifyLiquidity` negativo).
3. Con liquidez 0, hacer un swap de monto mínimo en B con `sqrtPriceLimitX96 = sqrt(pB*)`: el precio salta al objetivo sin intercambiar tokens.
4. Calcular cuánto YES/NO/USDC hace falta para re-agregar liquidez full range a `pB*` con el valor del inventario.
5. Ajustar inventario: si sobran pares YES+NO → `merge` a USDC; si faltan → `split` de USDC.
6. Re-agregar liquidez en B.
7. Liquidar deltas (`settle`/`take`) y emitir `Rebalanced(marketId, pA, pB*, deltas)`.
   Entradas: `sqrtPriceX96` de A (del `PoolManager`), inventario del hook (storage + saldos), parámetros del mercado (storage).

**Fee** (en `beforeSwap`, devuelta con `OVERRIDE_FEE_FLAG`):

```
t = resolutionTime − block.timestamp
si t ≥ rampStart:   fee = baseFee
si 0 < t < rampStart: fee = baseFee + (maxFee − baseFee) · (1 − t / rampStart)²
si t ≤ 0:           swap revierte (mercado cerrado)
```

Curva cuadrática propuesta: casi plana al inicio de la rampa y empinada al final. Valores por defecto propuestos: `baseFee = 0.3%`, `maxFee = 5%`, `rampStart = 7 días`.

---

## 7. Autenticación y permisos

Autenticación = la wallet que firma. Sin cuentas ni sesiones.

**Superficie: contratos**

| Quién                | Puede                                                                | No puede                                                     |
| -------------------- | -------------------------------------------------------------------- | ------------------------------------------------------------ |
| Cualquiera (creador) | `createMarket` con un `IBinaryMarket` aún no registrado y sus params | Registrar el mismo mercado dos veces; cambiar params después |
| LP                   | `deposit`, `withdraw` de sus propias shares                          | Agregar liquidez directo al pool; retirar shares ajenas      |
| Trader               | Swap en estado Activo                                                | Swap en Cerrado/Resuelto                                     |
| `PoolManager`        | Llamar callbacks del hook (`onlyPoolManager`)                        | —                                                            |
| `SumoHook`           | Modificar liquidez de sus pools; `split`/`merge`                     | —                                                            |
| Owner del hook       | Nada sobre fondos ni params (sin admin keys)                         | Pausar, mover fondos, cambiar fees                           |

**Superficie: frontend** — solo lee y arma transacciones; no tiene permisos propios.

---

## 8. Trabajos automáticos

No hay. El rebalanceo corre dentro de cada swap y el cambio de estado a Cerrado depende de `block.timestamp`. Para la demo, un script de Foundry (`script/Demo.s.sol`) simula "llega una noticia" con swaps grandes, corrido a mano.

---

## 9. Costos

| Concepto                | Costo  | Nota                                                                     |
| ----------------------- | ------ | ------------------------------------------------------------------------ |
| Gas en Unichain Sepolia | Gratis | ETH de faucet.                                                           |
| RPC                     | Gratis | Endpoint público o tier gratis de un proveedor; suficiente para la demo. |
| Vercel                  | Gratis | Tier Hobby.                                                              |
| Tokens de prueba        | Gratis | `MockUSDC` con mint libre.                                               |
| Dominio                 | $0     | Se usa el de Vercel.                                                     |

---

## 10. Riesgos técnicos

| Riesgo                                                                                                                 | Qué pasa                                  | Qué se hace                                                                                                                                                                                                    |
| ---------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| El rebalanceo en `afterSwap` choca con el `PoolManager` (reentrada, swap anidado sobre otro pool, deltas sin liquidar) | El núcleo no funciona                     | Spike el lunes/martes. Plan B: rebalanceo en `beforeSwap` del siguiente swap, o curva propia con `BeforeSwapDelta`. Plan C: rebalanceo vía función `rebalance()` llamada por el router justo después del swap. |
| Redondeo de `sqrtPriceX96` rompe `pYes + pNo = 1`                                                                      | Swaps revierten                           | Tolerancia ε de 1 tick; tests con fuzzing en precios extremos (0.01, 0.99).                                                                                                                                    |
| Gas del rebalanceo demasiado alto                                                                                      | Swaps caros o fallan por límite de bloque | En testnet no importa; documentarlo como trabajo futuro.                                                                                                                                                       |
| Precios cerca de 0 o 1 (liquidez full range casi vacía en un lado)                                                     | Split/merge con montos degenerados        | Limitar precio a [0.01, 0.99] y revertir afuera.                                                                                                                                                               |
| Unichain Sepolia inestable o faucet seco el día de la entrega                                                          | No hay demo en vivo                       | Demo grabada + tests en Foundry + fork local con Anvil.                                                                                                                                                        |
| No da tiempo para el frontend real                                                                                     | Se pierde puntaje de funcionalidad/pitch  | Usar el mock HTML existente conectado a lecturas on-chain, o entregar solo tests + scripts (el Hookathon acepta "tests o frontend").                                                                           |

---

## 11. Pendientes

- **Confirmar la mecánica del rebalanceo** con un spike en Foundry antes de escribir el resto del hook.
- Confirmar que la dirección del `PoolManager` de v4 en Unichain Sepolia está desplegada y anotarla.
- Forma final de la curva de fee (cuadrática propuesta) y valores por defecto.
- Si la comparación "SUMO vs 2 pools normales" se calcula en el frontend o con un test/script que despliega dos pools sombra.
- Si `SumoRouter` es propio o se usa el `V4Router`/`UniversalRouter` con hookData.
