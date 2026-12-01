# SUMO — Documentación

**SUMO es un hook de Uniswap v4 para mercados de predicción que hace que los
pools YES y NO funcionen como un par que siempre suma 1, para los LPs que hoy
pierden dinero dándoles liquidez.**

Hoy los tokens YES y NO de un mercado binario se negocian en dos pools
independientes contra el colateral. El AMM no sabe que son complementarios:
cuando llega una noticia y el precio salta, el LP pierde en los dos pools a la
vez (2,000 USDC a 0.50 → YES a 0.95 = 427 USDC perdidos y menos de 2 USDC en
fees). Además, la ganancia de realinear YES + NO = 1 se la llevan bots
externos, y la fee es igual el primer día que una hora antes de la resolución.
SUMO convierte esos dos pools en un solo par administrado por el hook. El LP
deposita USDC una vez. Después de cada swap, el hook mueve el pool hermano a
`1 − p` y ajusta el inventario con split/merge en la misma transacción. Además,
cobra una fee que sube a medida que se acerca la resolución. El trader opera
como en cualquier pool v4. En la demo, unos bots hacen los mismos trades en un
par SUMO y en un par normal, y la pantalla muestra lado a lado cuánto pierde
cada LP.

---

## Definición del proyecto

Documentos, en orden. Cada uno asume el anterior.

| #   | Documento                 | De qué trata                                                          |
| --- | -------------------------- | ---------------------------------------------------------------------- |
| [01](./definicion/01_contexto-y-problema.md)  | **Contexto y problema**    | Por qué un AMM normal hace perder al LP en mercados de predicción      |
| [02](./definicion/02_solucion.md)             | **Solución**               | Qué es SUMO y qué obtiene el LP, el trader y el creador del mercado   |
| [03](./definicion/03_bounties.md)             | **Bounties**               | Premio principal del UHI Hookathon, requisitos, criterios y fechas    |
| [04](./definicion/04_diseno-de-solucion.md)   | **Diseño de la solución**  | Actores, modelo de datos, flujos, pantallas, estados y reglas         |
| [05](./definicion/05_stack-y-arquitectura.md) | **Stack y arquitectura**   | Hook + router + mock de mercado, invariantes, rebalanceo y curva de fee |
| [06](./definicion/06_tecnologias.md)          | **Tecnologías**            | Foundry, v4-core/periphery, Next.js + wagmi, variables y scripts       |
| [07](./definicion/07_marca-seo.md)            | **Marca, interfaz y SEO**  | Color, tipografía, números, voz, reglas de firma y SEO                 |
| [08](./definicion/08_plan-de-trabajo.md)      | **Plan de trabajo**        | Fases 0–5, compuerta del spike, verificación y recortes               |
| [09](./definicion/09_roadmap.md)              | **Roadmap**                | Lo que queda fuera del Hookathon y en qué orden se hace después       |

**Por dónde empezar según quién seas:** para entender el proyecto, el 01 y el
02 bastan. Para trabajar en producto, el 04. Para escribir contratos, el 05
(§5 invariantes y §6 rebalanceo) y el 06. Para la web, el 04 §5 y el 07. Para
saber qué sigue ahora mismo, el 08.

---

## Decisiones ya tomadas

- **Solo el premio principal del UHI Hookathon** (cohorte UHI 11). Sin bounties
  de partners: el README dice **"No partner integrations"** (decisión del 21
  de noviembre).
- **Unichain Sepolia** es solo la red de despliegue, no se reclama como
  integración.
- **El hook es dueño de toda la liquidez del par**, en rango completo. Nadie
  agrega liquidez directo al pool (`beforeAddLiquidity` revierte).
- **El LP tiene shares ERC-20 del par**, no posiciones por pool. Deposita USDC y
  retira USDC (más tokens sobrantes).
- **La fee depende solo del tiempo a la resolución**, con fee dinámica de v4 en
  `beforeSwap`. Sus parámetros (`baseFee`, `maxFee`, `rampStart`) se fijan al
  crear el mercado y no cambian después.
- **Solo mercados binarios con colateral único.** En la demo se usan
  `MockBinaryMarket` (con `IBinaryMarket` para conectar Seer después) y
  `MockUSDC`.
- **Sin admin keys sobre fondos o fees.** Sin backend ni base de datos: todo el
  estado vive on-chain y la historia se lee con `getLogs`.
- **Stack:** Foundry + v4-template para los contratos, bots en Node con viem.
  Para la web, Next.js, wagmi, viem, RainbowKit y Tailwind, desplegada en
  Vercel.
- **La demo la mueven bots.** El presentador firma una sola tx, "crear la
  pregunta", que crea el mercado mock, un par SUMO y un par normal (pools v4
  sin hook) con el mismo capital. Después le da **Start** y los bots hacen los
  mismos trades en los dos pares, incluido un arbitrajista. La comparación es
  real y se lee on-chain.
- **El foco son los pools y el hook.** La web es una sola pantalla de demo; no
  hay pantallas de depósito, swap o posición.
- **Primero local, después testnet.** Nada va a Unichain Sepolia sin que la
  demo completa haya corrido en Anvil (Fase 3 del 08).
- **Interfaz en inglés**, con la marca del pitch deck (07).

**Abiertas** (el detalle está en cada documento):

- Cómo se rebalancea. La propuesta es reajustar el pool hermano en `afterSwap`;
  la confirma o la descarta el spike de la Fase 1 (08).
- La forma final de la curva de fee (se propone cuadrática) y sus valores por
  defecto (se proponen 0.3%, 5% y 7 días; en la demo, cierre en 15 min).
- La dirección del `PoolManager` de v4 en Unichain Sepolia.

---

## Feedback a los sponsors

SUMO no integra partners. La única tecnología externa del stack es **Uniswap
v4**, que organiza el Hookathon. [`feedback/`](./feedback/) es la bitácora de
lo que v4 (core, periphery y v4-template) documenta frente a lo que
encontramos al construir el hook. Se llena el día que aparece algo, sobre
todo durante el spike del rebalanceo.

---

## Estado

**Documentación:** del 01 al 09 escritos. Quedan las decisiones abiertas de
arriba. **Construcción:** el 30 de noviembre arranca la [Fase 0 —
Andamiaje](./definicion/08_plan-de-trabajo.md#fase-0--andamiaje). **Bloquea:**
la compuerta del spike de rebalanceo, que se decide el martes 1 de diciembre a
la 1:00 pm hora Bogotá. Todo el hook depende de ella.
**Fechas (PT, 11:59 pm):** Progress Update 2 el lunes 30 de noviembre.
**Entrega final el jueves 3 de diciembre.** Demo Day el viernes 11 de
diciembre.
