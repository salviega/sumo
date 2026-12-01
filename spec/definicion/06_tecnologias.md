# 06 — Tecnologías del stack

> **Alcance de este documento:** el inventario concreto — qué se instala, para qué sirve cada pieza y qué se descartó.
> **Depende de:** [05 — Stack y arquitectura](./05_stack-y-arquitectura.md)
> ⚠️ Las versiones son la referencia al momento de escribir (**30 nov 2026**) y salen de memoria, no de un `npm view`. **Confirmar la estable vigente al instalar**; lo que no debe cambiar es la elección, no el número.

---

## 1. Base

| Tecnología                         | Versión                          | Para qué                                                                    |
| ---------------------------------- | -------------------------------- | --------------------------------------------------------------------------- |
| Solidity                           | 0.8.26 (o la que fije `v4-core`) | Lenguaje de los contratos. v4 usa transient storage, necesita EVM `cancun`. |
| Foundry (`forge`, `cast`, `anvil`) | última estable                   | Compilar, testear, desplegar y fork local.                                  |
| Node.js                            | 22 LTS                           | Runtime del frontend.                                                       |
| pnpm                               | 9.x                              | Gestor de paquetes del frontend.                                            |
| TypeScript                         | 5.x                              | Tipado del frontend.                                                        |

---

## 2. Datos (on-chain)

No hay base de datos. El "dato" son los contratos.

| Tecnología                            | Versión                             | Para qué                                                                           |
| ------------------------------------- | ----------------------------------- | ---------------------------------------------------------------------------------- |
| `Uniswap/v4-core`                     | commit/tag fijado en `foundry.toml` | `PoolManager`, `IHooks`, `StateLibrary`, tipos (`PoolKey`, `BalanceDelta`).        |
| `Uniswap/v4-periphery`                | igual que v4-core                   | `BaseHook`, utilidades de liquidez (`LiquidityAmounts`).                           |
| `OpenZeppelin/openzeppelin-contracts` | 5.x                                 | ERC-20 de shares y de los mocks; `SafeERC20`.                                      |
| `uniswap-hooks` (OpenZeppelin)        | opcional, última                    | `BaseHook` alternativo y helpers, si simplifica.                                   |
| `v4-template` (Uniswap Foundation)    | punto de partida                    | Esqueleto de repo con remappings y `HookMiner`.                                    |
| `HookMiner`                           | incluido en template                | Minar el salt para que la dirección del hook tenga los bits de permisos correctos. |

---

## 3. Interfaz

| Tecnología            | Versión | Para qué                                                        |
| --------------------- | ------- | --------------------------------------------------------------- |
| Next.js (App Router)  | 15.x    | Framework del frontend.                                         |
| React                 | 19.x    | UI.                                                             |
| wagmi                 | 2.x     | Hooks de wallet y lecturas/escrituras a contratos.              |
| viem                  | 2.x     | Cliente EVM, `getLogs`, encoding, matemática de `sqrtPriceX96`. |
| @tanstack/react-query | 5.x     | Cache de lecturas (requerido por wagmi).                        |
| RainbowKit            | 2.x     | Botón y modal de conexión de wallet.                            |
| Tailwind CSS          | 4.x     | Estilos, con los colores y tipografía del deck.                 |
| Recharts              | 2.x     | Curva de fee, precios YES/NO, comparación SUMO vs LP normal.    |

### Bots de la demo (`bots/`)

| Tecnología | Versión | Para qué                                                                                   |
| ---------- | ------- | ------------------------------------------------------------------------------------------ |
| Node.js    | 22 LTS  | Runtime de los bots (el mismo de la ruta `/api/demo/start`).                               |
| viem       | 2.x     | Wallets derivadas de `BOT_MNEMONIC`, `writeContract`, `waitForTransactionReceipt`, lecturas. |
| tsx        | 4.x     | Correr la CLI en TypeScript sin paso de build.                                             |

Sin librería de PRNG: el guion usa un generador de semilla fija de pocas líneas (mulberry32) para que la demo dé siempre los mismos trades.

---

## 4. Formularios y validación

| Tecnología      | Versión | Para qué                                                              |
| --------------- | ------- | --------------------------------------------------------------------- |
| react-hook-form | 7.x     | Formulario de "crear la pregunta".                                    |
| zod             | 3.x     | Validar la pregunta y el tiempo al cierre antes de armar la tx, y el cuerpo de `/api/demo/start`. |

La validación real vive en los contratos (§5 del 05); zod solo evita transacciones que van a revertir.

---

## 5. Utilidades

| Tecnología                            | Versión  | Para qué                                                         |
| ------------------------------------- | -------- | ---------------------------------------------------------------- |
| `forge-std`                           | última   | `Test`, `console`, cheatcodes, `StdInvariant`.                   |
| `solmate` / `solady` (FixedPointMath) | opcional | Matemática de punto fijo para la curva de fee, si OZ no alcanza. |
| date-fns                              | 4.x      | Mostrar "faltan X días para la resolución".                      |

---

## 6. Desarrollo y calidad

| Tecnología       | Versión           | Para qué                                                                         |
| ---------------- | ----------------- | -------------------------------------------------------------------------------- |
| `forge test`     | Foundry           | Tests unitarios, de flujo, fuzz e invariantes.                                   |
| `forge coverage` | Foundry           | Cubrimiento de los contratos.                                                    |
| `forge fmt`      | Foundry           | Formato de Solidity.                                                             |
| Slither          | última            | Análisis estático del hook (reentrada, permisos).                                |
| ESLint           | 9.x (flat config) | Lint del frontend.                                                               |
| Prettier         | 3.x               | Formato del frontend.                                                            |
| GitHub Actions   | —                 | CI: `forge fmt --check`, `forge build`, `forge test`, `pnpm lint`, `pnpm build`. |

**Umbral de cubrimiento:** ≥ 90% de líneas en `src/` (sin `mocks/`). `forge coverage` no tiene flag de umbral nativo, así que el script `coverage` corre `forge coverage --report summary` y falla si el % de `SumoHook.sol` y `FeeCurve.sol` queda por debajo. Ese mismo script es el que corre CI, no un paso aparte.

---

## 7. Servicios externos

| Servicio                           | Plan                         | Para qué                                         |
| ---------------------------------- | ---------------------------- | ------------------------------------------------ |
| Unichain Sepolia                   | Gratis                       | Red de la demo; integración de partner declarada. |
| Faucet de Unichain Sepolia         | Gratis                       | ETH para gas.                                    |
| RPC de Unichain Sepolia            | Gratis (público o tier free) | Lecturas y envío de tx.                          |
| Block explorer de Unichain Sepolia | Gratis                       | Verificar contratos y mostrar tx en la demo.     |
| WalletConnect / Reown Cloud        | Gratis                       | `projectId` para RainbowKit.                     |
| Vercel                             | Hobby (gratis)               | Hosting del frontend.                            |
| GitHub                             | Gratis                       | Repo público y CI.                               |

---

## 8. Variables de entorno

| Variable                                                                                         | Dónde se usa                    | Notas                                                                                                                         |
| ------------------------------------------------------------------------------------------------ | ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `UNICHAIN_SEPOLIA_RPC_URL`                                                                       | `contracts/` (scripts), `web/`  | Si es de un proveedor con API key, es semi-sensible.                                                                          |
| `DEPLOYER_PRIVATE_KEY`                                                                           | `contracts/script/*`            | **Sensible.** Wallet solo de testnet, sin fondos reales. Mejor usar `cast wallet import` (keystore) y `--account`, no `.env`. |
| `ETHERSCAN_API_KEY` / `VERIFIER_URL`                                                             | `forge verify-contract`         | Verificación en el explorer.                                                                                                  |
| `POOL_MANAGER_ADDRESS`                                                                           | `contracts/script/DeployUnichain.s.sol` | Dirección del v4 `PoolManager` en Unichain Sepolia.                                                                           |
| `NEXT_PUBLIC_RPC_URL`                                                                            | `web/`                          | Pública por diseño (va al navegador). RPC dedicado (Alchemy) para todas las lecturas: el público de Unichain limita por IP (429). Con el plan gratis de Alchemy, `eth_getLogs` admite 10 bloques por consulta; el feed ubica los trades con búsqueda binaria sobre `swapCount` y solo lee logs en ese rango. |
| `NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID`                                                           | `web/`                          | Pública por diseño.                                                                                                           |
| `NEXT_PUBLIC_CHAIN_ID`                                                                           | `web/`, `bots/`                 | 31337 (Anvil) en local; 1301 (Unichain Sepolia, confirmar) en testnet. Elige las direcciones de esa red.                    |
| `BOT_MNEMONIC`                                                                                   | `bots/`, `web/` (solo servidor) | **Sensible.** Wallets de los bots, solo testnet. Sin `NEXT_PUBLIC_`. En local no hace falta: se usan las cuentas de Anvil.     |
| `BOT_RPC_URL`                                                                                    | `bots/`, `web/` (solo servidor) | RPC con el que firman los bots; por defecto `http://127.0.0.1:8545`.                                                          |

Las direcciones de los contratos (`SumoHook`, `SumoSwapRouter`, `SumoDemoFactory`, `DemoArbitrageur`, `MockUSDC`) **no son variables**: el deploy las escribe en `contracts/deployments/<chainId>.json`, `abi:sync` las pasa a `bots/src/generated/` y de ahí las leen los bots y la web.

---

## 9. Scripts

| Script              | Qué hace                                                                              |
| ------------------- | ------------------------------------------------------------------------------------- |
| `test`              | `forge test -vvv` en `contracts/`.                                                    |
| `coverage`          | `forge coverage` + chequeo de umbral ≥ 90%; falla si no se cumple.                    |
| `test:invariant`    | Solo `Invariants.t.sol` con más corridas (`FOUNDRY_INVARIANT_RUNS`).                  |
| `fmt` / `fmt:check` | `forge fmt` y `prettier`.                                                             |
| `lint`              | `slither` en `contracts/`, `eslint` en `web/`.                                        |
| `deploy:local`      | `forge script DeployLocal.s.sol` contra Anvil (incluye el `PoolManager`).             |
| `deploy:unichain`   | `forge script DeployUnichain.s.sol --rpc-url $UNICHAIN_SEPOLIA_RPC_URL --account <keystore> --broadcast --verify`. |
| `demo:local`        | Todo en local: `anvil --block-time 1` + `deploy:local` + `abi:sync` + `next dev`.     |
| `demo:bots`         | `tsx bots/src/cli.ts --question <id>` (por defecto, la última pregunta): el mismo guion que el botón Start, desde terminal. |
| `abi:sync`          | Genera `bots/src/generated/` con los ABIs de `contracts/out` y las direcciones de `contracts/deployments/`. |
| `dev` / `build`     | `next dev` / `next build` en `web/`.                                                  |

---

## 10. Lo que se descartó y por qué

| Descartado                               | En favor de                 | Por qué                                                                               |
| ---------------------------------------- | --------------------------- | ------------------------------------------------------------------------------------- |
| Hardhat                                  | Foundry                     | Tests en Solidity, fuzz e invariantes nativos; es lo que usa el v4-template.          |
| ethers.js                                | viem                        | wagmi 2 se construye sobre viem; tipado más estricto.                                 |
| The Graph / Ponder (indexer)             | `getLogs` desde el frontend | Pocos mercados; montar indexer no cabe en el tiempo.                                  |
| Base de datos (Postgres, Supabase)       | Estado on-chain             | No hay nada que guardar fuera de la cadena.                                           |
| Seer en Unichain Sepolia                 | `MockBinaryMarket`          | No sabemos si está desplegado; el mock con `IBinaryMarket` permite cambiarlo después. |
| Oráculo de volatilidad (Chainlink, etc.) | Fee por `block.timestamp`   | Sin dependencia externa y verificable.                                                |
| Mock HTML actual como app final          | Next.js + wagmi             | El mock no firma transacciones. Se reutiliza su diseño.                               |
| `Demo.s.sol` corrido a mano              | Bots en Node                | La demo corre mientras se explica, con el mismo guion en los dos pares.               |
| Fórmula de IL en el frontend             | Par normal real on-chain    | Verificable y muestra lo que se llevan los arbitrajistas.                             |
| Yellow                                   | —                           | Los trades no pasarían por el hook.                                                   |
| Partners del Hookathon                   | —                           | Decisión del 21 nov; solo se declara Unichain (1 dic).                                       |

---

## 11. Pendientes

- Confirmar versiones reales al instalar (`forge --version`, `pnpm view <pkg> version`).
- Confirmar `chainId`, RPC público, explorer y dirección del `PoolManager` de v4 en Unichain Sepolia.
- Decidir si se usa `BaseHook` de `v4-periphery` o el de OpenZeppelin `uniswap-hooks`.
- Decidir si Slither entra en CI o solo se corre a mano (puede dar falsos positivos con v4).
- Si no da tiempo para el frontend, la demo corre con `pnpm demo:bots` y se muestra la salida de terminal (recortes del 08).
