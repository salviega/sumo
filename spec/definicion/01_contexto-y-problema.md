# 01 — Contexto y Problema

> **Alcance de este documento:** qué está pasando y por qué duele. **No propone solución.**

---

## Contexto

Los mercados de predicción on-chain (Polymarket, Seer, Omen, entre otros) crecieron mucho desde 2024. Cada mercado binario emite dos outcome tokens, **YES** y **NO**, que se pueden crear juntos depositando 1 unidad de colateral (_split_) y canjear juntos por 1 unidad (_merge_). Por eso, en equilibrio, **precio(YES) + precio(NO) = 1**. Al resolverse el evento, un token vale 1 y el otro vale 0.

Cuando estos tokens se negocian en AMMs como Uniswap, cada token vive en un pool distinto contra el colateral (YES/USDC y NO/USDC). Esto afecta a dos grupos:

- **Proveedores de liquidez (LPs)**, que depositan capital en ambos pools para que el mercado tenga profundidad.
- **Traders**, que dependen de esa liquidez para entrar y salir de posiciones con poco slippage.
  **Cómo se resuelve hoy:**

- Los dos pools son independientes. El AMM no sabe que YES y NO son complementarios.
- La relación YES + NO = 1 la mantienen **arbitrajistas externos** (bots), que compran barato en un pool, venden caro en el otro y hacen split/merge en el contrato del mercado. Los bots son de terceros y se quedan con la ganancia.
- Los LPs rebalancean **a mano** (sacan liquidez, hacen merge, vuelven a depositar), o simplemente retiran su capital antes de la resolución.
- Las fees son fijas (típicamente 0.3% o 1%) durante toda la vida del mercado, igual el primer día que una hora antes de la resolución.

## Problema

**1. El LP pierde casi todo cuando llega información, y lo pierde dos veces.**
Un AMM de producto constante asume que el precio puede ir a cualquier lado y volver. Un outcome token no vuelve: converge a 0 o a 1. Cuando sale una noticia, el precio salta y los arbitrajistas vacían el pool del token ganador y llenan el del perdedor. Como el LP está en los dos pools, pierde en ambos.

Ejemplo verificable: un LP pone **2,000 USDC** repartidos en los pools YES y NO con precio 0.50. Sale una noticia y YES pasa a **0.95**. El LP pierde **427 USDC** (85 en el pool YES y 342 en el pool NO). Las fees que cobró en ese movimiento suman **menos de 2 USDC**.

**2. El valor del rebalanceo se lo llevan terceros.**
Cada vez que los dos pools se desalinean (YES + NO ≠ 1), la ganancia de corregirlos va a los bots de arbitraje, no a quienes pusieron el capital. El LP financia la corrección y no recibe nada.

**3. Las fees no reflejan el riesgo.**
Cerca de la resolución, quien opera suele saber más que el LP. El riesgo de selección adversa sube justo cuando la fee sigue igual. El LP cobra lo mismo por el trade más peligroso que por el más inocente.

**Consecuencia:** proveer liquidez en mercados de predicción no compensa. Los LPs se retiran o nunca entran, los pools quedan delgados, el slippage sube para los traders y los mercados pequeños o de nicho no consiguen liquidez. El mercado pierde precisión justo donde más se necesita.

**Pregunta abierta para el 02:**
¿Se puede hacer que un AMM trate a YES y NO como lo que son, un par que siempre suma 1, de modo que el LP no pierda en los dos pools a la vez, se quede con el valor del rebalanceo y cobre según el riesgo real de cada momento?
