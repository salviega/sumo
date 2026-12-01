# 03 — Bounties

> **Alcance de este documento:** a qué premios se presenta el proyecto, qué exige cada uno y qué obliga eso a construir. **No define diseño ni stack**, pero condiciona a los dos.
> **Depende de:** [02 — Solución](./02_solucion.md)

---

## Marco

SUMO se presenta **solo al premio principal del UHI Hookathon** (Uniswap Hook Incubator, cohorte UHI 11, Atrium Academy). **No persigue bounties de partners.** Al inicio el README decía **"No partner integrations"**; desde el 1 de diciembre declara la integración con **Unichain**, donde corren el hook y la demo.

Todo el producto del [02](./02_solucion.md) cae sobre ese único premio:

| Pieza del [02](./02_solucion.md)               | Bounty                                                |
| ---------------------------------------------- | ----------------------------------------------------- |
| Rebalanceo de YES y NO como par (hook v4)      | **UHI Hookathon — Premio principal**                  |
| Inventario con split/merge dentro del hook     | **UHI Hookathon — Premio principal**                  |
| Fees dinámicas según el tiempo a la resolución | **UHI Hookathon — Premio principal**                  |
| Demo de pools en Unichain Sepolia              | **Integración de partner: Unichain** (desde el 1 dic)  |

**Bolsa total a la que se aplica:** _pendiente: confirmar el monto del premio principal en la página del Hookathon._

---

## 1. Uniswap Hook Incubator — UHI Hookathon (cohorte UHI 11)

**Premio:** _pendiente: confirmar monto y desglose por lugar._

**Qué es UHI.** El Uniswap Hook Incubator es el programa de Atrium Academy para construir hooks sobre Uniswap v4. Un hook es un contrato que se engancha al ciclo de vida de un pool (antes y después de swaps y de cambios de liquidez) para cambiar su comportamiento.

**Qué pide el track.** Construir un hook de Uniswap v4 nuevo y original, y presentarlo con repo, video y demo.

**Requisitos de calificación:**

- Repo público, con la entrega en la rama correcta.
- Video de máximo 5 minutos, sin voz generada por IA.
- Tests o frontend que demuestren el funcionamiento.
- README con las integraciones de partners, o la frase "No partner integrations".
- Código nuevo y original, escrito durante el Hookathon.
  **Criterios del jurado:**

| Criterio        | Peso |
| --------------- | ---- |
| Idea original   | 30%  |
| Ejecución única | 25%  |
| Impacto         | 20%  |
| Funcionalidad   | 15%  |
| Pitch           | 10%  |

**Recursos:**

- Documentación de Uniswap v4 y hooks: https://docs.uniswap.org/contracts/v4/overview
- Repo de v4-core: https://github.com/Uniswap/v4-core
- Repo de v4-periphery: https://github.com/Uniswap/v4-periphery
  **Qué significa para SUMO.** El hook _es_ el producto del 02: el rebalanceo del par YES/NO, el split/merge y la curva de fees viven en el hook. Los criterios favorecen esto directamente. _Idea original_ y _ejecución única_ (55%) premian tratar los outcome tokens como un par que suma 1, algo que un pool normal no hace. _Funcionalidad_ (15%) exige que el rebalanceo funcione de verdad en tests y en la demo, no solo en el mock.

_Pendiente: decidir entre los dos diseños del rebalanceo: (a) el hook es dueño de la liquidez y en `afterSwap` mueve el otro pool a 1 − p; (b) curva propia con `BeforeSwapDelta`._

---

## Track descartado

**Partners del Hookathon (en general):** decisión del 21 de noviembre. Perseguirlos obligaría a pegar integraciones que el 02 no necesita y dispersaría el tiempo antes de la entrega.

**Yellow:** los trades pasarían por canales de estado fuera de la cadena y no por el hook. Eso rompe la pieza central de SUMO, que es rebalancear dentro del swap.

**Unichain como integración:** _cambio del 1 de diciembre_. El hook y la demo en vivo corren en **Unichain Sepolia**, contra el `PoolManager` oficial de Uniswap, así que el README declara a Unichain como integración de partner. El resto de partners sigue descartado.

---

## Requisitos que atraviesan todos

- Repo público con historial de commits durante el Hookathon (código nuevo y original).
- Entrega en la rama correcta.
- README que declara la integración con **Unichain** y las instrucciones para correr los tests y la demo.
- Video de máximo 5 minutos con la voz de Santiago (ya existe uno de 2:50).
- Tests en Foundry que cubran el rebalanceo, el split/merge y la curva de fees.
- Demo con las pools desplegadas en Unichain Sepolia.
- Fechas (PT, 11:59 pm): Progress Update 2 el lunes 30 de noviembre; **entrega final el jueves 3 de diciembre**; Demo Day el viernes 11 de diciembre.

---

## Pendientes

- Confirmar el monto y el desglose del premio principal.
- Elegir el diseño del rebalanceo (afterSwap + liquidez del hook, o curva propia).
- Confirmar que el contrato de mercado usado en la demo (Seer u otro con split/merge) está desplegado en Unichain Sepolia o se despliega un mock.
