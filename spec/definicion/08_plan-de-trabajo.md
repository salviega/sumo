# 08 — Plan de trabajo

> **Alcance de este documento:** cómo se construye lo definido en los documentos anteriores — fases, orden, verificación y recortes.
> **Depende de:** [05 — Stack y arquitectura](./05_stack-y-arquitectura.md) · [06 — Tecnologías](./06_tecnologias.md)

> **Este documento es también la traza del proyecto.** Lo que ya está hecho y verificado va ~~tachado~~. Una fase solo se tacha completa cuando su verificación pasó de verdad, no cuando el código existe.

---

## Marco

- **Dónde vive:** un solo repo público en GitHub (`sumo`), monorepo pnpm con `contracts/` (Foundry), `bots/` (Node) y `web/` (Next.js). Los ABIs y direcciones pasan de uno a otro con `abi:sync`.
- **Cierre real:** **jueves 3 de diciembre, 11:59 pm PT** (= viernes 4, 2:59 am hora Bogotá). Se planea terminar el jueves a las **6:00 pm Bogotá** y dejar la noche de colchón para entregar.
- **Quién construye:** Santiago, con Claude como apoyo. Una sola persona decidiendo: las fases van **en serie**.
- **Punto de partida:** repo con el spec 01–09. Ya existen: pitch deck, video con voz (2:50) y mock HTML del frontend.
- **Dónde se despliega:** **todo en local (Foundry + Anvil) hasta que la demo completa pase en local.** Recién entonces, Unichain Sepolia. Web en Vercel.
- **Qué es la demo:** el presentador firma una sola tx (crear la pregunta), le da **Start** y los bots hacen los mismos trades en un par SUMO y en un par normal, lado a lado (04 §4.1–4.2).
  Cada fase termina **demostrable y verificable**. Si el tiempo se acaba en cualquier punto, lo que hay ya sirve.

**Reglas que atraviesan todas las fases**, no negociables por velocidad:

1. **YES + NO = 1 y solvencia del LP (05 §5) tienen test antes que feature.** Ningún cambio al hook se mergea si `test:invariant` falla.
2. **Nada se tacha sin el comando de verificación corrido y en verde.** "Compila" no es verificación.
3. **Nada va a testnet sin haber corrido completo en Anvil.** La Fase 3 es la compuerta de la Fase 4.
4. **Repo público con commits pequeños desde la primera hora.** El jurado exige código original escrito durante el Hookathon; el historial es la prueba.
5. **README siempre declara la integración con Unichain** y cómo correr los tests; se actualiza al cerrar cada fase.
   El detalle operativo —qué se corre antes de cada commit y en qué orden— vive en el [`AGENTS.md`](../../AGENTS.md) del repositorio; el registro de cada cambio, en el [`CHANGELOG.md`](../../CHANGELOG.md).

### Calendario

Horas en Bogotá (UTC−5).

| Fase | Qué                                                 | Días | Fechas                                 |
| ---- | --------------------------------------------------- | ---- | -------------------------------------- |
| ~~0~~ | ~~Andamiaje~~                                           | 0,25 | Lun 30 nov, noche                      |
| ~~1~~ | ~~Spike del rebalanceo~~ (**compuerta pasada**)                | 0,5  | Mar 1 dic, mañana                      |
| ~~2~~ | ~~Hook completo + invariantes + piezas de demo~~    | 1    | Mar 1 dic tarde → Mié 2 dic mediodía   |
| ~~3~~ | ~~Demo completa en local~~ (**compuerta pasada**)   | 0,75 | Mié 2 dic tarde → Mié 2 dic noche      |
| ~~4~~ | ~~Unichain Sepolia + Vercel~~                       | 0,25 | Jue 3 dic, mañana (hasta las 11:00 am) |
| 5    | Entrega: README, video, envío                       | 0,25 | Jue 3 dic, tarde (envío antes de 6 pm) |

---

## ~~Fase 0 — Andamiaje~~

> **Hecha (30 nov).** `pnpm test` en verde con los tests del mock, CI verde en el PR #11 y repo público. Next.js resultó ser la 16 y wagmi quedó en 2.x porque RainbowKit 2 no soporta la 3.

**Objetivo:** un repo público que compila, testea y tiene CI, sin lógica de SUMO todavía.

- Monorepo pnpm: `package.json` raíz con los scripts del 06 §9 y `pnpm-workspace.yaml` (`bots`, `web`).
- `contracts/` desde `v4-template`; fijar versiones de `v4-core`, `v4-periphery`, OpenZeppelin en `foundry.toml` (solc 0.8.26, EVM `cancun`).
- `MockUSDC`, `OutcomeToken`, `IBinaryMarket`, `MockBinaryMarket` (`split`, `merge`, `resolve`), todos con 6 decimales, con tests.
- `web/` con Next.js, Tailwind y los tokens del 07 (`globals.css`, fuentes); wagmi con las cadenas Anvil (31337) y Unichain Sepolia.
- `bots/` con TypeScript, viem y tsx; CLI vacía.
- `AGENTS.md`, `CHANGELOG.md`, README (al inicio con "No partner integrations"; desde el 1 dic declara Unichain).
- CI de GitHub Actions en PR: `forge fmt --check`, `forge build`, `forge test`, `pnpm lint`, `pnpm build`.
  **Verificación:** `pnpm test` verde con los tests del mock (split de 100 USDC → 100 YES + 100 NO; merge inverso); CI verde en el primer PR; el repo se ve público desde una ventana de incógnito.

---

## ~~Fase 1 — Spike del rebalanceo (compuerta)~~

> **Compuerta pasada (30 nov), sin plan C.** `test_spike_rebalance`: YES a 0.70 deja NO en 0.30 dentro de un tick; con el rebalanceo apagado, la suma queda en 1.20 y el test falla. v4 ya evita la recursión con `Hooks.noSelfCall` (ver [`spec/feedback/01_uniswap-v4.md`](../feedback/01_uniswap-v4.md)).

**Objetivo:** probar, con el código mínimo, que tras un swap en el pool YES el hook puede mover el pool NO a `1 − p` y ajustar inventario en la misma transacción.

- Hook mínimo con `afterSwap` y `beforeAddLiquidity` (bloqueo).
- Dos pools YES/USDC y NO/USDC a 0.50 con liquidez full range del hook.
- En `afterSwap`: quitar liquidez de NO → swap con liquidez 0 hasta `sqrt(1 − p)` → split/merge → re-agregar → settle. Los callbacks del pool hermano con `sender == hook` no rebalancean (sin recursión).
- Sin fees, sin shares, sin router propio (usar `PoolSwapTest`).
  **Verificación:** test `test_spike_rebalance`: swap que lleva YES de 0.50 a 0.70; al terminar, `pYes + pNo` dentro de 1 tick de 1.00 y deltas del `PoolManager` en cero.

**Compuerta — martes 1 dic, 1:00 pm Bogotá:**

- Si pasa → Fase 2 con este diseño.
- Si no pasa (reentrada, swap anidado prohibido, deltas sin liquidar) → plan C del 05: función `rebalance()` llamada por `SumoSwapRouter` justo después del swap, en la misma tx. Se prueba hasta las 4:00 pm.
- Si tampoco → curva propia con `BeforeSwapDelta` queda fuera de alcance; se entrega rebalanceo vía router y se dice así en el README.
- En cualquier caso, lo que v4 permitió o no se anota en [`spec/feedback/`](../feedback/).

---

## ~~Fase 2 — Hook completo + invariantes + piezas de demo~~

> **Hecha (1 dic).** `pnpm test:invariant`: 10,000 corridas y 500,000 llamadas por invariante, sin violaciones. `pnpm coverage`: 97.9% de líneas en `SumoHook.sol` y 100% en `FeeCurve.sol`. Las invariantes encontraron un bug real: el valor del par no contaba las fees sin cobrar, así que un depositante nuevo diluía a los anteriores; quedó corregido. `SumoHook` mide 22.9 KB con el optimizador (las shares se despliegan aparte para no pasar los 24 KB).
>
> **Números reales de `Comparison.t.sol`** (no son los del pitch): con los mismos trades, el arbitrajista se lleva 42.76 USDC del par normal y 0 de SUMO. Valorados a los mismos precios (los de SUMO), el LP de SUMO tiene 1,914.44 USDC y el normal 1,893.61. Si YES gana, 1,989.32 contra 1,858.19. Si NO gana, 1,252.46 contra 2,206.77: cuando la noticia es falsa, SUMO deja al LP más expuesto. Pendiente: decidir cómo se cuenta en la demo y en el pitch.

**Objetivo:** el hook del 04/05 entero, con las reglas críticas probadas, y los contratos que la demo necesita.

- `FeeCurve` (cuadrática, `baseFee`/`maxFee`/`rampStart`) y `PriceMath` (`sqrtPriceX96 ↔ p` con los dos órdenes de currency).
- `SumoHook`: `createMarket` (registro, params de fee inmutables, un mercado por contrato); `SumoShare` y `deposit` (split de la mitad + liquidez en ambos pools) / `withdraw` (proporcional, merge); fee dinámica en `beforeSwap`; estados Activo/Cerrado/Resuelto; límite de precio [0.01, 0.99]; eventos `Deposit`, `Withdraw`, `Rebalanced`, `FeeCharged`; views `pairState` y `swapCount`.
- `SumoSwapRouter` (swaps en cualquier par, con o sin hook).
- `SumoDemoFactory.createQuestion` (mock + par SUMO + par normal + fondeo de 2,000 USDC en cada uno, en una tx) y su view `plainState`.
- `DemoArbitrageur` (corrige YES + NO ≠ 1 con split/merge; revierte si no gana; registra la ganancia por par).
- Tests: flujos (`SumoHook.t.sol`), `FeeCurve.t.sol`, `Invariants.t.sol` (handler con swaps, depósitos y retiros aleatorios), `DemoFactory.t.sol` (una llamada deja los dos pares fondeados, mismo valor; gas medido), `Comparison.t.sol` (el guion de la demo: 2,000 USDC por par, YES → 0.95, con arbitrajista).
  **Verificación:** `pnpm test:invariant` con ≥ 10,000 corridas sin violaciones; `pnpm coverage` ≥ 90% en `SumoHook.sol` y `FeeCurve.sol`; `Comparison.t.sol` imprime pérdida del LP normal ≈ 427 USDC y la de SUMO menor (número real anotado aquí, sea el que sea).

---

## ~~Fase 3 — Demo completa en local (compuerta de testnet)~~

> **Hecha (1 dic). Compuerta pasada: se puede ir a testnet.** El presentador firmó `Create question` desde su wallet en `localhost` y corrió la demo con el botón Start. `pnpm demo:bots` corre el guion en 44 s y reproduce `Comparison.t.sol` en dos preguntas distintas: 42.76 USDC tomados del par normal y 0 de SUMO, y LP si YES gana de 1,989.00 contra 1,858.19. Desde la API: `POST /api/demo/start` arrancó los bots y terminó en 52 s (con pausas de 1.5 s por paso). Rechazó una segunda corrida simultánea y luego la misma pregunta otra vez. La pantalla se revisó con capturas headless en 1440 y 390 px.

**Objetivo:** la demo entera corriendo en Anvil, tal como se va a presentar.

- `DeployLocal.s.sol`: `PoolManager`, MockUSDC, hook minado con `HookMiner`, `SumoSwapRouter`, `SumoDemoFactory`, `DemoArbitrageur`.
- `abi:sync` → `bots/src/generated/` (ABIs y direcciones de 31337).
- `bots/`: guion determinista (ruido → noticia 0.50 → 0.95 → ruido), bots informado, de ruido y arbitrajista; `run.ts` compartido por la CLI (`pnpm demo:bots`) y la ruta.
- `web/`: pantalla Demo (04 §5) con los estados del 07 §7; ruta `/api/demo/start` (una vez por pregunta, una a la vez).
- `pnpm demo:local` levanta todo con un comando.
  **Verificación** (en `localhost`, contra Anvil): Create question (una firma) → Start demo → en el panel SUMO, YES + NO = 1.00 después de cada trade; en el panel Normal la suma se desvía y el arbitrajista la corrige y cobra; al final, pérdida del LP normal ≈ 427 USDC y la de SUMO menor. Una segunda pregunta da los mismos números. `pnpm demo:bots` da lo mismo que el botón.

---

## ~~Fase 4 — Unichain Sepolia + Vercel~~

> **Hecha (1 dic), antes de lo planeado.** Contratos en Unichain Sepolia contra el `PoolManager` oficial, verificados en Sourcify (Blockscout limitaba la API sin key). Web en producción: https://sumo-five-kappa.vercel.app. La demo corrió completa desde Vercel con los bots firmando en el servidor (13 trades en 73–85 s) y los mismos números que en Anvil: arbitraje 0 contra 42.76 USDC y LP si YES gana 1,989.00 contra 1,858.19.
>
> **Lo que la red real cambió:** el RPC público de Unichain va detrás de un balanceador (nodos desfasados un bloque), limita por IP y no acepta `eth_getLogs` de más de 1,000 bloques; el plan gratis de Alchemy, solo 10. Los bots ahora leen anclados al último bloque confirmado, llevan sus nonces y usan gas fijo; la web lee todo por un RPC dedicado y ubica los trades con búsqueda binaria sobre `swapCount`. Además se agregó la gráfica "LP value if YES resolves, trade by trade".

**Objetivo:** la misma demo de la Fase 3, en la red pública y en una URL.

- Confirmar `chainId`, RPC, explorer y dirección del `PoolManager` de v4.
- `DeployUnichain.s.sol` (el mismo deploy sin `PoolManager`), verificar contratos en el explorer, `abi:sync` → `1301.json`.
- Fondear las wallets de los bots con ETH de faucet.
- Deploy de `web/` en Vercel con las variables del 06 §8 (`BOT_MNEMONIC` solo en el servidor). SEO del 07 §8.
- Anotar direcciones en el README.
  **Verificación:** la misma secuencia de la Fase 3, en la URL de Vercel, en 390 px y 1440 px; en el explorer se ven las tx y el evento `Rebalanced`; `cast call` de `pairState` devuelve una suma de 1.00 ± 1 tick.

---

## Fase 5 — Entrega

**Objetivo:** cumplir todos los requisitos del 03 y enviar.

- README final: qué es, diagrama del 05, cómo correr tests y `pnpm demo:local`, direcciones desplegadas, enlace a la web y al video, y la integración de partner (Unichain).
- ~~Video: los 2:50 existentes + una toma de la demo real (Create question → Start → comparación), con voz propia (total ≤ 5 min).~~ Publicado: https://www.youtube.com/watch?v=pbfgz8NjhDM (4:54).
- Revisar rama correcta y repo público; cerrar `spec/feedback/`.
- Enviar el formulario del Hookathon.
  **Verificación:** checklist del 03 "Requisitos que atraviesan todos" marcado punto por punto; formulario enviado con confirmación antes de las 6:00 pm Bogotá del jueves.

---

## Orden y recortes

Se corta desde atrás, en este orden:

1. **OG, PWA, Lighthouse 100** → solo título y descripción.
2. **Botón Start desde la web** → los bots se corren con `pnpm demo:bots` en una terminal al lado.
3. **Testnet** → la demo se presenta y se graba en Anvil.
4. **Pantalla web** → se muestra la salida de terminal de los bots y los tests (el Hookathon acepta "tests o frontend").
5. **Fee dinámica** → fee fija; se dice en el README como trabajo futuro.
   **Nunca se corta:**

- El rebalanceo YES + NO = 1 y su test de invariante (es la idea que se juzga: 55% del puntaje entre originalidad y ejecución).
- La solvencia del LP y el bloqueo de liquidez directa (05 §5).
- La comparación real SUMO vs par normal (`Comparison.t.sol` y los bots): es la prueba del impacto.
- Probar en local antes que en testnet.
- README que declara la integración de partner (Unichain), repo público y video ≤ 5 min sin voz de IA (descalifican si faltan).

---

## Riesgos

| Riesgo                                                                  | Se sabe el                            | Si se materializa                                                                                       |
| ----------------------------------------------------------------------- | ------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| El rebalanceo en `afterSwap` no se puede hacer dentro del `PoolManager` | Mar 1 dic, 1:00 pm (compuerta Fase 1) | Plan C: `rebalance()` vía `SumoSwapRouter`, misma tx. Decisión final 4:00 pm.                           |
| Redondeo de `sqrtPriceX96` rompe `pYes + pNo = 1` en extremos           | Mar 1 dic, noche (fuzz de Fase 2)     | Tolerancia de 1 tick y límite [0.01, 0.99].                                                             |
| Las invariantes fallan por solvencia (shares mal calculadas)            | Mié 2 dic, mediodía (cierre Fase 2)   | Simplificar: un solo depósito inicial por LP en la demo; documentar. No se recorta la regla.            |
| `createQuestion` no entra en un bloque por gas                          | Mié 2 dic, mediodía (`DemoFactory.t.sol`) | El fondeo pasa a una segunda llamada que hace la ruta antes de los bots; la firma del presentador sigue siendo una. |
| Los bots fallan (nonces, RPC) o la ruta pasa los 300 s                   | Mié 2 dic, noche (cierre Fase 3)      | Tx en serie esperando receipts, guion ≤ 2 min; recorte 2 (CLI).                                         |
| `PoolManager` de v4 no está en Unichain Sepolia o el faucet está seco   | Jue 3 dic, 8:00 am (inicio Fase 4)    | Recorte 3: la demo se presenta y se graba en Anvil.                                                     |
| El video no muestra el producto real                                    | Jue 3 dic, 2:00 pm                    | Agregar toma de pantalla de la demo con voz de Santiago.                                                |
| Problemas con el envío (formulario, rama, repo privado)                 | Jue 3 dic, 6:00 pm                    | Colchón de 9 horas hasta el cierre real (2:59 am Bogotá).                                               |
