# 01 — Feedback: Uniswap v4

> **Alcance de este documento:** bitácora viva de lo que Uniswap v4 (core, periphery, v4-template y OpenZeppelin `uniswap-hooks`) documenta o promete, frente a lo que encontramos al construir SUMO. Se actualiza el día que algo aparece, no al final.
> **Depende de:** [03 — Bounties](../definicion/03_bounties.md) · [05 — Stack y arquitectura](../definicion/05_stack-y-arquitectura.md)

Stack en uso: `v4-template` @ `1fbf955`, `uniswap-hooks` @ `e59fe72` (v1.1.0, trae v4-core y v4-periphery), `hookmate` @ `33408fb`, `forge-std` v1.10.0, solc 0.8.30, Foundry 1.3.2.

---

## Lo que funcionó bien

- **Un hook puede operar sobre otro pool dentro de su propio `afterSwap`.** El `PoolManager` sigue unlocked durante el callback, así que el hook quita liquidez, hace un swap y vuelve a agregar liquidez en el pool hermano, y liquida sus deltas antes de devolver el control. Era el riesgo principal del 05 §10, y se cerró en el spike sin plan B.
- **`Hooks.noSelfCall` evita la recursión sin código propio.** Cuando el que llama al `PoolManager` es el mismo hook, v4 no ejecuta los callbacks de ese hook. El rebalanceo del pool hermano no dispara otro rebalanceo.
- **Un swap contra un pool sin liquidez mueve el precio al límite sin intercambiar tokens.** Con `amountSpecified = -1` y `sqrtPriceLimitX96` en el objetivo, el delta es 0 en los dos tokens y el precio queda exacto en el límite.
- **Los errores de los hooks llegan envueltos y se pueden probar con precisión.** Un revert dentro de `beforeAddLiquidity` sale como `CustomRevert.WrappedError(hook, selector, reason, HookCallFailed)`, y `vm.expectRevert` puede exigir ese error exacto.

---

## Bitácora

### 2026-11-30 — `noSelfCall` no aparece en la guía de hooks

**Documentado / prometido:** la guía de hooks de docs.uniswap.org explica el ciclo de vida de los callbacks, pero no menciona qué pasa cuando el hook llama al `PoolManager` sobre un pool que él mismo administra.

**Encontrado:** `Hooks.sol` aplica el modificador `noSelfCall` a todos los callbacks: si `msg.sender == hook`, el callback no se ejecuta. Es justo lo que un hook que reajusta otro pool necesita, pero hay que leer el código para saberlo.

**Evidencia:** `contracts/lib/uniswap-hooks/lib/v4-core/src/libraries/Hooks.sol:171` (`modifier noSelfCall`); `contracts/test/Spike.t.sol::test_spike_rebalance` pasa sin guarda de reentrada propia.

**Impacto en el proyecto:** ninguno negativo. Ahorró la guarda `sender == address(this)` que el plan proponía.

**Reportado:** pendiente.

---

### 2026-12-01 — El evento `Swap` dice "delta del pool" pero emite el delta de quien hace el swap

**Documentado / prometido:** en `IPoolManager.sol`, la natspec del evento `Swap` dice que `amount0` y `amount1` son "the delta of the currency0/1 balance of the pool".

**Encontrado:** `PoolManager._swap` emite el `BalanceDelta` que devuelve `Pool.swap`, que es el delta de quien hace el swap: negativo es lo que paga y positivo lo que recibe. Visto desde el pool, el signo sería el opuesto.

**Evidencia:** `contracts/lib/uniswap-hooks/lib/v4-core/src/interfaces/IPoolManager.sol:85-86` frente a `src/PoolManager.sol:241` (`emit Swap(id, msg.sender, delta.amount0(), delta.amount1(), ...)`). En la demo, el feed de trades (`web/src/components/use-demo.ts`) solo muestra montos correctos tratando el negativo como lo pagado.

**Impacto en el proyecto:** ninguno, porque se verificó en el código antes de escribir el feed. Si nos hubiéramos guiado por la natspec, la pantalla habría mostrado compras como ventas.

**Reportado:** pendiente.

---

## Resumen

| # | Área | Se documentaba | Se encontró | Severidad | Reportado |
| - | ---- | --------------- | ----------- | --------- | --------- |
| 1 | Hooks | Ciclo de vida de callbacks, sin el caso del hook como caller | `noSelfCall` salta los callbacks propios | Nota | Pendiente |
| 2 | Eventos | `Swap` lleva el delta del pool | Lleva el delta de quien hace el swap (signo opuesto) | Baja | Pendiente |

## Reportes abiertos

- [ ] Sugerir en la guía de hooks una nota sobre `noSelfCall`.
- [ ] Proponer corregir la natspec de `IPoolManager.Swap` (amount0/amount1 son deltas de quien hace el swap).
