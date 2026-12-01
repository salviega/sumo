# 08 — Plan de trabajo

> **Alcance de este documento:** cómo se construye lo definido en los documentos anteriores — fases, orden, verificación y recortes.
> **Depende de:** [05 — Stack y arquitectura](./05_stack-y-arquitectura.md) · [06 — Tecnologías](./06_tecnologias.md)

> **Este documento es también la traza del proyecto.** Lo que ya está hecho y verificado va ~~tachado~~. Una fase solo se tacha completa cuando su verificación pasó de verdad, no cuando el código existe.

---

## Marco

- **Dónde vive:** un solo repo público en GitHub (`sumo`), monorepo con `contracts/` (Foundry) y `web/` (Next.js). Los ABIs pasan de uno a otro con `abi:sync`.
- **Cierre real:** **jueves 3 de diciembre, 11:59 pm PT** (= viernes 4, 2:59 am hora Bogotá). Se planea terminar el jueves a las **6:00 pm Bogotá** y dejar la noche de colchón para entregar.
- **Quién construye:** Santiago, con Claude como apoyo. Una sola persona decidiendo: las fases van **en serie**, salvo la web, que puede empezar en paralelo con mocks de ABI.
- **Punto de partida:** repo vacío. Ya existen: pitch deck, video con voz (2:50), mock HTML del frontend, specs 01–07.
- **Dónde se despliega:** contratos en fork local (Anvil) hasta la Fase 3; luego Unichain Sepolia. Web en Vercel.
  Cada fase termina **demostrable y verificable**. Si el tiempo se acaba en cualquier punto, lo que hay ya sirve.

**Reglas que atraviesan todas las fases**, no negociables por velocidad:

1. **YES + NO = 1 y solvencia del LP (05 §5) tienen test antes que feature.** Ningún cambio al hook se mergea si `test:invariant` falla.
2. **Nada se tacha sin el comando de verificación corrido y en verde.** "Compila" no es verificación.
3. **Repo público con commits pequeños desde la primera hora.** El jurado exige código original escrito durante el Hookathon; el historial es la prueba.
4. **README siempre dice "No partner integrations"** y cómo correr los tests; se actualiza al cerrar cada fase.
   El detalle operativo —qué se corre antes de cada commit y en qué orden— vive en el [`AGENTS.md`](../../AGENTS.md) del repositorio; el registro de cada cambio, en el [`CHANGELOG.md`](../../CHANGELOG.md).

### Calendario

Horas en Bogotá (UTC−5).

| Fase | Qué                                         | Días | Fechas                                 |
| ---- | ------------------------------------------- | ---- | -------------------------------------- |
| 0    | Andamiaje                                   | 0,25 | Lun 30 nov, noche                      |
| 1    | Spike del rebalanceo (**compuerta**)        | 0,5  | Mar 1 dic, mañana                      |
| 2    | Hook completo + invariantes                 | 1    | Mar 1 dic tarde → Mié 2 dic mediodía   |
| 3    | Deploy en Unichain Sepolia + script de demo | 0,5  | Mié 2 dic, tarde                       |
| 4    | Web                                         | 1    | Mié 2 dic noche → Jue 3 dic mediodía   |
| 5    | Entrega: README, video, envío               | 0,25 | Jue 3 dic, tarde (envío antes de 6 pm) |

---

## Fase 0 — Andamiaje

**Objetivo:** un repo público que compila, testea y tiene CI, sin lógica de SUMO todavía.

- Crear repo `sumo` desde `v4-template`; mover a `contracts/`.
- Fijar versiones de `v4-core`, `v4-periphery`, OpenZeppelin en `foundry.toml`.
- `MockUSDC`, `IBinaryMarket`, `MockBinaryMarket` (`split`, `merge`, `resolve`) con tests.
- `web/` con Next.js, Tailwind y los tokens del 07 (`globals.css`, fuentes).
- `AGENTS.md`, `CHANGELOG.md`, README con "No partner integrations".
- CI de GitHub Actions: `forge fmt --check`, `forge build`, `forge test`, `pnpm lint`, `pnpm build`.
  **Verificación:** `forge test` verde con los tests del mock (split de 100 USDC → 100 YES + 100 NO; merge inverso); CI verde en el primer push; el repo se ve público desde una ventana de incógnito.

---

## Fase 1 — Spike del rebalanceo (compuerta)

**Objetivo:** probar, con el código mínimo, que tras un swap en el pool YES el hook puede mover el pool NO a `1 − p` y ajustar inventario en la misma transacción.

- Hook mínimo con `afterSwap` y `beforeAddLiquidity` (bloqueo).
- Dos pools YES/USDC y NO/USDC a 0.50 con liquidez full range del hook.
- En `afterSwap`: quitar liquidez de NO → swap con liquidez 0 hasta `sqrt(1 − p)` → split/merge → re-agregar → settle.
- Sin fees, sin shares, sin router propio (usar `PoolSwapTest`).
  **Verificación:** test `test_spike_rebalance`: swap que lleva YES de 0.50 a 0.70; al terminar, `pYes + pNo` dentro de 1 tick de 1.00 y deltas del `PoolManager` en cero.

**Compuerta — martes 1 dic, 1:00 pm Bogotá:**

- Si pasa → Fase 2 con este diseño.
- Si no pasa (reentrada, swap anidado prohibido, deltas sin liquidar) → plan C del 05: función `rebalance()` en `SumoRouter` llamada justo después del swap, en la misma tx. Se prueba hasta las 4:00 pm.
- Si tampoco → curva propia con `BeforeSwapDelta` queda fuera de alcance; se entrega rebalanceo vía router y se dice así en el README.

---

## Fase 2 — Hook completo + invariantes

**Objetivo:** el hook del 04/05 entero, con las reglas críticas probadas.

- `createMarket` (registro, params de fee inmutables, un mercado por contrato).
- Shares ERC-20; `deposit` (split + liquidez en ambos pools) y `withdraw` (proporcional, merge).
- Fee dinámica en `beforeSwap` con `FeeCurve` (cuadrática, `baseFee`/`maxFee`/`rampStart`).
- Estados Activo/Cerrado/Resuelto; swaps revierten tras `resolutionTime`.
- Límite de precio [0.01, 0.99].
- `SumoRouter` para deposit/withdraw/swap.
- Eventos `Deposit`, `Withdraw`, `Rebalanced`.
- Tests: flujos (`SumoHook.t.sol`), `FeeCurve.t.sol`, `Invariants.t.sol` (handler con swaps, depósitos y retiros aleatorios), `Comparison.t.sol` (escenario 2,000 USDC, YES → 0.95: SUMO vs dos pools normales).
  **Verificación:** `pnpm test:invariant` con ≥ 10,000 corridas sin violaciones; `pnpm coverage` ≥ 90% en `SumoHook.sol` y `FeeCurve.sol`; `Comparison.t.sol` imprime pérdida del LP normal ≈ 427 USDC y la de SUMO menor (número real anotado aquí, sea el que sea).

---

## Fase 3 — Deploy en Unichain Sepolia + script de demo

**Objetivo:** el par corriendo en la red pública, con un guion reproducible.

- Confirmar `chainId`, RPC, explorer y dirección del `PoolManager` de v4.
- `Deploy.s.sol`: MockUSDC, MockBinaryMarket, minar salt del hook, SumoHook, SumoRouter, `createMarket`, depósito inicial.
- Verificar contratos en el explorer.
- `Demo.s.sol` ("llega una noticia"): swaps que llevan YES de 0.50 a 0.95.
- Anotar direcciones en el README y en `web/lib`.
  **Verificación:** `pnpm deploy:unichain` y `pnpm demo:news` corren sin error; en el explorer se ven las tx y el evento `Rebalanced`; `cast call` de los dos precios devuelve una suma de 1.00 ± 1 tick.

---

## Fase 4 — Web

**Objetivo:** las pantallas del 04 conectadas a Unichain Sepolia, con la marca del 07.

- Orden de construcción: **Mercado — Trade** → **Mercado — Liquidez** → **Mi posición** (con "vs plain LP") → **Mercados** → **Simulador** → **Crear mercado**.
- Estados de §7 del 07 (cargando, vacío, error, red equivocada, sin USDC).
- Botón "Get test USDC" (mint del mock).
- SEO del 07 §8 (`site.ts`, metadata, OG, robots, sitemap).
- Deploy en Vercel.
  **Verificación:** desde una wallet nueva en Unichain Sepolia: conectar → mint USDC → depositar → comprar YES → ver que NO se reajusta → ver posición vs plain LP → retirar. Todo en la URL de Vercel, en 390 px y 1440 px. Lighthouse SEO 100 en `/`.

---

## Fase 5 — Entrega

**Objetivo:** cumplir todos los requisitos del 03 y enviar.

- README final: qué es, diagrama del 05, cómo correr tests y demo, direcciones desplegadas, enlace a la web y al video, "No partner integrations".
- Revisar si el video de 2:50 necesita una toma de la demo real; si sí, grabar ≤ 2 min extra con voz propia (total ≤ 5 min).
- Revisar rama correcta y repo público.
- Enviar el formulario del Hookathon.
  **Verificación:** checklist del 03 "Requisitos que atraviesan todos" marcado punto por punto; formulario enviado con confirmación antes de las 6:00 pm Bogotá del jueves.

---

## Orden y recortes

Se corta desde atrás, en este orden:

1. **Pantalla Crear mercado** → el par se crea por script.
2. **OG por mercado, PWA, Lighthouse 100** → solo título y descripción.
3. **Simulador en la web** → el escenario queda en `Comparison.t.sol` y en el video.
4. **Pantalla Mercados (lista)** → la web abre directo en el único mercado.
5. **Web completa** → se usa el mock HTML existente leyendo precios on-chain, o se entrega solo tests + scripts (el Hookathon acepta "tests o frontend").
6. **Fee dinámica** → fee fija; se dice en el README como trabajo futuro.
   **Nunca se corta:**

- El rebalanceo YES + NO = 1 y su test de invariante (es la idea que se juzga: 55% del puntaje entre originalidad y ejecución).
- La solvencia del LP y el bloqueo de liquidez directa (05 §5).
- `Comparison.t.sol` con el escenario del pitch (es la prueba del impacto).
- README con "No partner integrations", repo público y video ≤ 5 min sin voz de IA (descalifican si faltan).

---

## Riesgos

| Riesgo                                                                  | Se sabe el                            | Si se materializa                                                                            |
| ----------------------------------------------------------------------- | ------------------------------------- | -------------------------------------------------------------------------------------------- |
| El rebalanceo en `afterSwap` no se puede hacer dentro del `PoolManager` | Mar 1 dic, 1:00 pm (compuerta Fase 1) | Plan C: `rebalance()` en el router, misma tx. Decisión final 4:00 pm.                        |
| Redondeo de `sqrtPriceX96` rompe `pYes + pNo = 1` en extremos           | Mar 1 dic, noche (fuzz de Fase 2)     | Tolerancia de 1 tick y límite [0.01, 0.99].                                                  |
| Las invariantes fallan por solvencia (shares mal calculadas)            | Mié 2 dic, mediodía (cierre Fase 2)   | Simplificar: un solo depósito inicial por LP en la demo; documentar. No se recorta la regla. |
| `PoolManager` de v4 no está en Unichain Sepolia o el faucet está seco   | Mié 2 dic, 2:00 pm (inicio Fase 3)    | Desplegar contra Sepolia o fork local con Anvil; la demo se graba ahí.                       |
| No da tiempo para la web                                                | Jue 3 dic, 10:00 am                   | Recortes 1–5 en orden.                                                                       |
| El video no muestra el producto real                                    | Jue 3 dic, 2:00 pm                    | Agregar toma de pantalla de la demo con voz de Santiago.                                     |
| Problemas con el envío (formulario, rama, repo privado)                 | Jue 3 dic, 6:00 pm                    | Colchón de 9 horas hasta el cierre real (2:59 am Bogotá).                                    |
