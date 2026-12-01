# 02 — Solución

> **Alcance de este documento:** qué es el proyecto y qué obtiene cada actor. **No define pantallas ni stack.**
> **Depende de:** [01 — Contexto y Problema](./01_contexto-y-problema.md)

---

## Qué es

**SUMO es un hook de Uniswap v4 que hace que los pools YES y NO de un mercado de predicción funcionen como un par que siempre suma 1, para que los LPs no pierdan en ambos pools a la vez, se queden con el valor del rebalanceo y cobren fees según el riesgo, mientras los traders operan como siempre.**

Hay tres actores. El **LP** deposita colateral una sola vez en SUMO y el hook administra su liquidez en los dos pools. El **trader** compra y vende YES o NO en Uniswap como en cualquier pool, sin cambiar nada de su flujo. El **creador del mercado** (o quien despliega el pool) conecta un mercado binario existente al hook, sin importar si viene de Seer, Omen u otro protocolo con split/merge. SUMO compite contra lo que existe hoy: dos pools independientes con fee fija, LPs que rebalancean a mano o se retiran, y bots externos que se quedan con el arbitraje entre YES y NO.

## Cómo funciona

### Para el LP

Abre la interfaz de SUMO (o llama al contrato) y deposita USDC en un mercado. No elige rangos ni reparte entre pools: el hook hace el split en YES + NO y distribuye la liquidez. Ve su posición total en USDC, las fees acumuladas y cuánto habría perdido con dos pools normales. Decide solo cuándo entrar y cuándo salir. Al retirar, el hook hace merge de lo que pueda y le devuelve colateral más los tokens sobrantes.

### Para el trader

Abre su interfaz habitual (Uniswap, un agregador o el frontend del mercado) y hace swap de USDC por YES o por NO. Ve un precio coherente: si YES está a 0.70, NO está a 0.30 en el otro pool, sin brecha que arbitrar. Decide cuánto comprar o vender. La fee que paga sube a medida que se acerca la resolución, y lo ve en la cotización antes de firmar.

### Para el creador del mercado

Crea los pools YES/USDC y NO/USDC con el hook SUMO, indicando el contrato del mercado (para split/merge) y la fecha de resolución. Ve el par registrado y la curva de fees. Decide los parámetros iniciales: fee base, fee máxima y desde cuándo empieza a subir.

## Qué resuelve

- **Rebalanceo de YES y NO como par:** después de cada swap en un pool, el hook mueve el precio del otro pool a 1 − p. Cierra el problema 1 (el LP pierde en los dos pools a la vez), porque la liquidez ya no queda expuesta a dos precios desalineados.
- **Inventario con split/merge dentro del hook:** el hook ajusta el inventario del LP creando o canjeando pares YES + NO contra colateral. Cierra el problema 2 (el valor del rebalanceo se lo llevan terceros), porque la corrección pasa en el mismo swap y no queda brecha para bots externos.
- **Fees dinámicas según el tiempo a la resolución:** la fee sube a medida que se acerca la fecha de resolución. Cierra el problema 3 (las fees no reflejan el riesgo), porque el LP cobra más justo cuando la selección adversa es mayor.
- **Depósito único en colateral:** el LP pone USDC y el hook maneja todo lo demás. Ataca la consecuencia del 01 (los LPs no entran y los pools quedan delgados), porque quita el trabajo manual de rebalancear.

## Alcance inicial

- **Mercados:** solo binarios (YES/NO) con colateral único (USDC o un stablecoin de prueba) y contrato que exponga split/merge. Nada de mercados escalares ni de múltiples resultados.
- **Red:** testnet (Unichain Sepolia) y tests locales en Foundry. Sin mainnet ni auditoría.
- **Liquidez:** el hook es dueño de toda la liquidez de los dos pools. Un solo tipo de posición LP, con rango completo; sin rangos concentrados elegidos por el usuario.
- **Fees:** una curva de tiempo simple con parámetros fijos por mercado. Sin oráculos de volatilidad ni fees por tamaño de trade.
- **Resolución:** al resolverse el mercado el pool se cierra a nuevos swaps y los LPs retiran. El canje final de tokens ganadores pasa en el contrato del mercado, fuera de SUMO.
- **Interfaz:** una sola pantalla de demo. El presentador crea la pregunta (su única transacción) y le da **Start**. A partir de ahí, bots en Node hacen los mismos trades en un par con SUMO y en un par de pools normales, y la pantalla muestra los dos lado a lado. No hay pantallas para que un usuario deposite o haga swap, ni app móvil ni integraciones con agregadores.
- **Orden de pruebas:** todo se prueba primero en local con Foundry (tests y Anvil), incluida la demo completa con los bots. Solo después se despliega en testnet.
- **Volumen:** pensado para demo del hackathon (un par de mercados, pocos LPs). No está optimizado en gas.
