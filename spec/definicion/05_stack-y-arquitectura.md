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
| Red                     | Unichain Sepolia                                                                              | Sepolia, Base Sepolia                     | Las pools de la demo corren ahí; v4 desplegado. Declarada como integración de partner desde el 1 dic.                                                               |
| Framework de contratos  | Foundry + v4-template (`v4-core`, `v4-periphery`)                                             | Hardhat                                   | Estándar en UHI; tests rápidos y fuzzing.                                                                                                     |
| Depósito y retiro       | Funciones `deposit`/`withdraw` en `SumoHook` (con su propio `unlockCallback`)                 | Hacerlo en el router                      | El hook es el único que puede mover la liquidez de sus pools; así no hay un intermediario más con permisos.                                   |
| Swaps                   | `SumoSwapRouter` mínimo, el mismo para el par SUMO y el par normal                            | `V4Router` / `UniversalRouter`            | Los bots llaman igual a los dos pares; menos codificación de comandos.                                                                        |
| Comparación             | **Par normal real**: pools v4 YES/USDC y NO/USDC **sin hook**, fee 0.3%, mismo capital         | Fórmula de IL en el frontend              | Es verificable on-chain y muestra también lo que se llevan los arbitrajistas.                                                                |
| Creación en la demo     | `SumoDemoFactory.createQuestion`: mock + par SUMO + par normal + fondeo, en **una** tx        | Scripts separados                         | Es la única firma del presentador.                                                                                                            |
| Trades en la demo       | Bots en Node (`bots/`, viem) con guion determinista; incluye un arbitrajista (`DemoArbitrageur`) | `Demo.s.sol` corrido a mano            | Corren mientras el presentador explica, y los mismos trades van a los dos pares.                                                              |
| Frontend                | Next.js + wagmi + viem + RainbowKit: una pantalla de demo y la ruta `/api/demo/start`         | Reusar el mock HTML                       | El mock no firma transacciones; esto sí. Se mantiene el brand del deck.                                                                       |
| Orden de despliegue     | Todo en Anvil primero (tests + demo completa); después Unichain Sepolia                       | Probar directo en testnet                 | Los errores se encuentran en segundos y sin faucet.                                                                                           |
| Datos históricos        | Lectura de eventos con viem (`getLogs`)                                                       | Subgraph / indexer                        | Pocos mercados y poco volumen; un indexer es tiempo que no tenemos.                                                                           |
| Hosting frontend        | Vercel                                                                                        | Servidor propio                           | Gratis y deploy en un comando.                                                                                                                |

---

## 2. Arquitectura

```
   Presentador                         ┌──────────────────────────────┐
   (wallet) ──── createQuestion ──────▶│  Frontend (Next.js)          │
                                       │  pantalla Demo + lecturas    │
                                       │  /api/demo/start ──▶ bots/   │
                                       └───┬───────────────┬──────────┘
                    1 firma del presentador│               │ tx de los bots (wallets del servidor)
                                           ▼               ▼
   ───────────────────────── Anvil (local) → Unichain Sepolia ─────────────────────────
     ┌──────────────────┐      ┌──────────────────┐   ┌──────────────────┐
     │ SumoDemoFactory  │      │ SumoSwapRouter   │   │ DemoArbitrageur  │
     │ crea y fondea    │      │ swaps (ambos)    │   │ split/merge+swap │
     └───────┬──────────┘      └────────┬─────────┘   └────────┬─────────┘
             │ unlock()                 │ unlock()             │ unlock()
             ▼                          ▼                      ▼
     ┌──────────────────────────────────────────┐     ┌──────────────────┐
     │  PoolManager (v4)                        │◀───▶│  SumoHook        │
     │  ├─ SUMO:   YES/USDC · NO/USDC  (hook)   │hooks│  - fee dinámica  │
     │  └─ Normal: YES/USDC · NO/USDC  (sin hook)│    │  - rebalanceo    │
     └──────────────────────────────────────────┘     │  - deposit/withdraw, shares │
                                                      └────────┬─────────┘
                                                               │ split / merge
                                                               ▼
                                                      ┌──────────────────┐
                                                      │ MockBinaryMarket │
                                                      │ (1 por pregunta) │
                                                      └──────────────────┘
```

**Cómo se hablan:** el presentador firma `createQuestion` en `SumoDemoFactory`, que despliega el mercado mock, registra el par SUMO en el hook y crea y fondea el par normal. Con **Start**, la ruta `/api/demo/start` corre los bots: cada trade pasa por `SumoSwapRouter`, que abre `unlock()` en el `PoolManager`. En los pools SUMO, el `PoolManager` llama a `SumoHook` en `beforeSwap` (fee) y `afterSwap` (rebalanceo). Dentro del mismo `unlock`, el hook modifica la liquidez del pool hermano, llama a `split`/`merge` del mercado y liquida deltas. Los pools normales no tienen hook: quedan desalineados hasta que `DemoArbitrageur` los corrige.

**Qué no habla con qué:**

- No hay base de datos. La única pieza de servidor es `/api/demo/start`, que solo firma tx de los bots con wallets de testnet; no guarda estado.
- El frontend no calcula los números que muestra: los lee de views de los contratos.
- Nadie agrega liquidez directo al `PoolManager` en pools SUMO: el hook lo bloquea en `beforeAddLiquidity`.
- El hook no consulta oráculos externos; la fee solo depende de `block.timestamp`.
- Solo el hook llama a `split`/`merge` con el inventario del par.

---

## 3. Estructura del proyecto

```
sumo/
├── package.json · pnpm-workspace.yaml   # scripts raíz (06 §9)
├── contracts/                # Foundry (desde v4-template)
│   ├── src/
│   │   ├── SumoHook.sol            # hook + deposit/withdraw + views
│   │   ├── SumoShare.sol           # ERC-20 de shares, uno por mercado
│   │   ├── SumoSwapRouter.sol
│   │   ├── libraries/{FeeCurve,PriceMath}.sol
│   │   ├── interfaces/IBinaryMarket.sol
│   │   ├── mocks/{MockUSDC,OutcomeToken,MockBinaryMarket}.sol
│   │   └── demo/{SumoDemoFactory,DemoArbitrageur}.sol
│   ├── test/
│   │   ├── Spike.t.sol             # compuerta de la Fase 1
│   │   ├── SumoHook.t.sol          # flujos
│   │   ├── Invariants.t.sol        # YES+NO=1, solvencia
│   │   ├── FeeCurve.t.sol
│   │   ├── DemoFactory.t.sol
│   │   └── Comparison.t.sol        # SUMO vs par normal, con arbitrajista
│   ├── script/{SumoDeploy.sol,DeployLocal.s.sol,DeployUnichain.s.sol}
│   └── deployments/<chainId>.json
├── bots/                     # Node + TS + viem
│   └── src/{guion,run,cli,artifacts,math}.ts · src/generated/ (abi:sync)
├── web/                      # Next.js
│   ├── src/app/page.tsx            # pantalla Demo
│   ├── src/app/api/demo/start/route.ts
└── README.md                 # declara la integración con Unichain
```

Monorepo pnpm: el deploy escribe las direcciones en `contracts/deployments/<chainId>.json` y `abi:sync` genera `bots/src/generated/` (ABIs tipados y direcciones). La web importa del paquete `bots` tanto esos artefactos como el runner, así que hay una sola copia.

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
| Historia de rebalanceos y swaps                                            | Eventos `Rebalanced`, `FeeCharged`, `Swap`, `Deposit`, `Withdraw`     | `getLogs` desde el frontend             |
| Estado del par SUMO (precios, suma, valor del LP, fees)                    | `SumoHook`                                                            | view `pairState(marketId)`              |
| Estado del par normal (precios, suma, valor del LP)                        | `PoolManager` (pools sin hook) leído por `SumoDemoFactory`            | view `plainState(questionId)`           |
| Ganancia del arbitrajista por par                                          | `DemoArbitrageur`                                                     | view `profit(pairKey)`                  |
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
| `SumoDemoFactory`    | Crear mercado mock, registrar el par, fondear ambos pares (mint de MockUSDC) | Nada fuera de las preguntas que crea                   |
| `DemoArbitrageur`    | Comprar/vender y split/merge en cualquier par; revierte si no gana   | Tocar la liquidez de los pools                               |

**Superficie: frontend** — el navegador solo lee y arma la tx de `createQuestion`. La ruta `/api/demo/start` firma con las wallets de los bots (`BOT_MNEMONIC`, solo testnet). Tiene dos guardas: corre **una vez por pregunta** (se niega si `swapCount(marketId) > 0`) y **una a la vez** (candado en memoria). Lo peor que puede pasar si alguien la llama es gastar ETH de faucet.

---

## 8. Trabajos automáticos

No hay cron. El rebalanceo corre dentro de cada swap y el cambio de estado a Cerrado depende de `block.timestamp`. Los bots corren **solo cuando el presentador le da Start**: un guion fijo de ≤ 2 min (ruido → noticia 0.50 → 0.95 → ruido). Cada trade va a los dos pares y, después de cada uno, el arbitrajista revisa los dos. El mismo runner se llama desde la ruta o desde la CLI (`pnpm demo:bots --question <id>`).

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
| No da tiempo para el frontend real                                                                                     | Se pierde puntaje de funcionalidad/pitch  | Correr los bots desde la CLI y mostrar su salida, o entregar solo tests + scripts (el Hookathon acepta "tests o frontend").                                                                                     |
| `createQuestion` demasiado pesado en gas (despliega mercado, crea 4 pools, fondea)                                     | La tx no entra en el bloque               | Medirlo en `DemoFactory.t.sol`. Si no entra, el fondeo pasa a una segunda llamada.                                                                                                                             |
| Los bots fallan en vivo (nonce, RPC) o la ruta pasa los 300 s de Vercel                                                | La demo se corta                          | Tx en serie esperando cada receipt, guion ≤ 2 min, CLI de respaldo y video grabado.                                                                                                                            |

---

## 11. Pendientes

- **Confirmar la mecánica del rebalanceo** con un spike en Foundry antes de escribir el resto del hook.
- Confirmar que la dirección del `PoolManager` de v4 en Unichain Sepolia está desplegada y anotarla.
- Forma final de la curva de fee (cuadrática propuesta) y valores por defecto.
