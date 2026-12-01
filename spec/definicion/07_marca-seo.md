# 07 — Marca, interfaz y SEO

> **Alcance de este documento:** cómo se ve, cómo habla y cómo se encuentra SUMO — marca, reglas de interfaz y SEO. Queda resuelto antes del plan de trabajo, para que ninguna fase tenga que inventar un color, un texto o una etiqueta `<title>`.
> **Depende de:** [02 — Solución](./02_solucion.md) · [04 — Diseño de la solución](./04_diseno-de-solucion.md) · [06 — Tecnologías](./06_tecnologias.md)

---

## 1. Origen del kit

No hay kit externo. La marca sale del **pitch deck y el video** de SUMO (noviembre 2026): la paleta, las fuentes y el tono ya los vieron los jueces en el pitch, y el frontend debe verse como la misma cosa. Fuente de verdad de los valores: las variables CSS de `video/sumo-video.html` (`--ink`, `--paper`, `--accent`, `--yes`, `--no`…).

Qué se ajustó al pasar del deck a la interfaz (30 de noviembre de 2026):

- **Contraste medido** de cada color (§3). En el deck el acento magenta se usa en texto chico sobre papel; no llega a AA (4,37), así que en la app queda para rellenos, botones con texto grande y bordes.
- **YES azul y NO naranja**, no verde y rojo, como en el deck. Se mantiene: evita leer los lados como ganancia/pérdida y funciona para quien no distingue verde de rojo.
- **Logo:** no hay símbolo dibujado todavía; el deck usa el nombre en Space Grotesk. Se define un wordmark (§2) y el símbolo queda pendiente.
- **Moneda:** el colateral es **USDC** (en la demo, `MockUSDC`), no sDAI.

---

## 2. Símbolo y logo

**Qué significa.** SUMO = dos luchadores empujándose en un círculo: el peso de uno compensa exactamente el del otro. Es el argumento del 02 en una imagen: YES y NO se empujan, pero el par siempre suma 1 y el LP queda en el centro, equilibrado.

**Propuesta de símbolo (pendiente de dibujar):** un círculo (el dohyō) partido por una línea vertical; mitad izquierda azul YES, mitad derecha naranja NO; la línea se mueve con el precio pero el círculo siempre está completo. En el favicon, el círculo con la línea al centro.

| Archivo                            | Uso                                                                                             |
| ---------------------------------- | ----------------------------------------------------------------------------------------------- |
| `brand/logo.svg` / `logo-dark.svg` | Horizontal: símbolo + wordmark "sumo" en minúsculas, Space Grotesk 700. `-dark` sobre fondo Ink |
| `brand/mark.svg` / `mark-dark.svg` | Solo el símbolo                                                                                 |
| `web/public/favicon.svg`           | Símbolo sobre baldosa Ink                                                                       |
| `web/public/icon-16.png`           | Símbolo simplificado (círculo y línea, sin color de lado)                                       |

**Espacio y tamaño mínimo:** margen igual al radio del círculo; 16 px el símbolo, 96 px de ancho el logo horizontal.

**Lo que no se hace:** rotar, inclinar o poner degradados; dibujar el círculo incompleto (el par siempre suma 1); usar verde o rojo para los lados; poner el logo sobre imágenes sin capa de contraste; escribir "SUMO" en mayúsculas en el wordmark (sí en texto corrido).

---

## 3. Color

| Rol        | Hex       | Uso                                                                                |
| ---------- | --------- | ---------------------------------------------------------------------------------- |
| **Ink**    | `#14162B` | Texto principal sobre Paper; fondo de superficies oscuras                          |
| **Paper**  | `#F5F3EE` | Fondo principal; texto sobre Ink                                                   |
| **Accent** | `#D02F72` | El único acento: la acción principal, el punto actual de la curva de fee, rellenos |
| **Soft**   | `#4A4E69` | Texto secundario sobre Paper                                                       |
| **Line**   | `#CFCABD` | Bordes y divisores sobre Paper                                                     |
| **Yes**    | `#2557D6` | El lado YES de un mercado, y solo eso. Relleno suave: `#DCE6FF`                    |
| **No**     | `#A94B08` | El lado NO de un mercado, y solo eso. Relleno suave: `#FBE3CF`                     |

**Contraste medido (WCAG 2.x), sobre Paper:**

| Color              | Contraste | Sirve para                                                                      |
| ------------------ | --------- | ------------------------------------------------------------------------------- |
| Ink                | 16,06     | Todo                                                                            |
| Soft               | 7,33      | Todo                                                                            |
| Yes                | 5,55      | Todo, incluido texto de cuerpo                                                  |
| No                 | 5,12      | Todo, incluido texto de cuerpo                                                  |
| Accent             | 4,37      | Rellenos, bordes y texto ≥ 24 px (o ≥ 18,66 px negrita). **No texto de cuerpo** |
| Paper sobre Accent | 4,37      | Texto del botón principal solo en 600–700 y ≥ 18,66 px                          |
| Line               | 1,48      | Solo bordes y divisores, nunca texto                                            |

**Sobre Ink:** Paper 16,06 y Soft-dark `#B9BCD6` 9,52 sirven para todo; Accent-light `#FF6FB0` 6,91 es el acento sobre fondo oscuro. Yes (2,89), No (3,13) y Accent (3,67) **no se usan como texto sobre Ink**. La interfaz es clara (Paper de fondo), como el deck; Ink como superficie es la excepción (encabezado, el simulador).

**Reglas:**

- **Un solo acento.** Accent marca la acción principal de cada pantalla y "ahora" en la curva de fee. Nada más es magenta.
- **Yes y No son lados, no estados.** Nunca significan éxito/error o ganancia/pérdida. Y siempre van con la palabra: una barra azul sin "YES" al lado no informa.
- **Ganancia y pérdida se dicen con signo y palabra** ("+350.00 USDC vs plain LP"), en Ink, no con color.
- **Los errores no dependen del color.** Texto Ink con borde Ink y una explicación escrita de qué pasó y qué hacer.
  Los colores son tokens de Tailwind en `web/src/app/globals.css` (`bg-paper`, `text-ink`, `text-soft`, `border-line`, `bg-accent`, `text-yes`, `bg-yes-soft`, …).

---

## 4. Tipografía

Las tres del deck, todas SIL OFL y cargadas con `next/font` (sin petición a Google en tiempo de ejecución, sin salto de diseño):

| Fuente             | Variable         | Uso                                                          |
| ------------------ | ---------------- | ------------------------------------------------------------ |
| **Space Grotesk**  | `--font-display` | Titulares, wordmark, números grandes (precio del mercado)    |
| **Inter**          | `--font-body`    | Cuerpo, etiquetas, botones                                   |
| **JetBrains Mono** | `--font-mono`    | Direcciones, hashes, parámetros técnicos detrás de "Details" |

| Peso | Uso                       |
| ---- | ------------------------- |
| 400  | Cuerpo                    |
| 600  | Etiquetas, datos, botones |
| 700  | Titulares y wordmark      |

`tabular-nums` en todo precio, monto, fee y saldo, para que las columnas no bailen cuando cambian los números.

---

## 5. Números

Aquí es donde una interfaz financiera se rompe primero.

| Qué                    | Formato                                              | Ejemplo                                       |
| ---------------------- | ---------------------------------------------------- | --------------------------------------------- |
| Precio                 | Decimal 0.00–1.00, dos decimales                     | 0.70                                          |
| Probabilidad implícita | En Soft, al lado del precio                          | `0.70 · 70%` en tablas, `0.70 (70%)` en texto |
| Par                    | Siempre los dos lados juntos, mostrando que suman 1  | YES 0.70 · NO 0.30                            |
| Monto                  | USDC, dos decimales, miles agrupados, unidad siempre | 2,000.00 USDC                                 |
| Cantidad de tokens     | Dos decimales, con el lado                           | 100.00 YES                                    |
| Fee                    | Porcentaje, dos decimales                            | 0.30% → 4.85%                                 |
| Shares                 | Dos decimales y % del pool                           | 1,000.00 shares (12.5%)                       |
| Comparación            | Con signo y referencia                               | +350.00 USDC vs plain LP                      |
| Monto demasiado chico  | Umbral, no ceros                                     | < 0.01 USDC                                   |

USDC ≈ dólar, así que **no** se muestra un equivalente en dólares aparte. Ningún número muestra los 6 o 18 decimales de la cadena; el valor exacto está en "Details".

---

## 6. Voz y textos

Palabras de lo que hace el usuario, no de cómo funciona el hook. La interfaz está en **inglés**.

| Se dice           | No se dice                                   |
| ----------------- | -------------------------------------------- |
| Deposit           | Add liquidity, mint shares, split            |
| Withdraw          | Remove liquidity, burn shares, merge         |
| Your position     | LP shares, NFT                               |
| Rebalanced        | afterSwap adjustment, re-priced sibling pool |
| Fee now           | Dynamic fee, `OVERRIDE_FEE_FLAG`             |
| Closes in 3 days  | resolutionTime, deadline                     |
| Closed / Resolved | Paused, finalized                            |
| vs plain LP       | vs IL, impermanent loss baseline             |

**Botones con verbo y objeto,** nunca "Continue" o "Confirm":

| Momento            | Botón                         |
| ------------------ | ----------------------------- |
| Primera aprobación | Allow SUMO to use your USDC   |
| Depositar          | Deposit 2,000.00 USDC         |
| Comprar            | Buy 100.00 YES for 70.00 USDC |
| Vender             | Sell 100.00 NO for 29.10 USDC |
| Retirar            | Withdraw 1,923.00 USDC        |
| Crear mercado      | Create YES/NO pools           |
| Simulador          | Run "YES to 0.95"             |

**Errores: qué pasó y qué hacer.** "This market closed on Dec 10 at 18:00. You can still withdraw your position." No "Transaction failed". Sin signos de exclamación, sin tono de celebración: es dinero.

---

## 7. Reglas de interfaz

**El estado es el producto.** Antes de construir cada componente se listan todos sus estados, incluidos los feos:

| Objeto      | Estados que la interfaz dibuja                                                                                                                                                         |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Mercado     | Active · Closing soon (fee subiendo, con el % actual) · Closed · Resolved (con el resultado)                                                                                           |
| Posición    | Sin posición · Activa (valor, fees, vs plain LP) · Mercado cerrado: solo retiro                                                                                                        |
| Transacción | Esperando la firma · enviada, sin confirmar · confirmada (con enlace al explorador) · revertida (con el motivo en palabras)                                                            |
| Datos       | Cargando (skeleton, nunca spinner a pantalla completa) · vacío (qué es esto y cómo se empieza) · error de red (qué no se pudo leer, reintentar) · desactualizado (hace cuánto se leyó) |
| Wallet      | Sin conectar (la app se explica igual, con mercados visibles) · red equivocada (cambiar a Unichain Sepolia) · sin USDC (enlace al mint de prueba) · sin aprobación                     |

**El momento de la firma es el pico de cada flujo.** Antes de cada firma, sin scroll y sin jerga, se ve:

| Firma            | Qué se mueve         | Qué va a pasar                                                                                             | Qué no pasa                                 | Qué se puede deshacer                                |
| ---------------- | -------------------- | ---------------------------------------------------------------------------------------------------------- | ------------------------------------------- | ---------------------------------------------------- |
| Aprobar USDC     | Nada                 | SUMO puede tomar tu USDC solo cuando depositas o compras                                                   | SUMO no puede mover más de lo que apruebas  | Revocable en cualquier momento                       |
| Depositar        | Tu USDC              | Recibes shares del par; SUMO reparte tu USDC entre YES y NO y los mantiene en equilibrio                   | No eliges precios ni pools                  | Retirar cuando quieras (lo que valga en ese momento) |
| Comprar / vender | Tu USDC o tus tokens | Recibes los tokens a este precio o mejor, pagando la fee de ahora; el otro lado se reajusta en la misma tx | No pagas más que el máximo que fijaste      | **Irreversible** una vez confirmada                  |
| Retirar          | Tus shares           | Recibes USDC y, si sobran, tokens YES o NO                                                                 | —                                           | **Irreversible**                                     |
| Crear mercado    | Nada; paga gas       | Se crean los dos pools con estos parámetros de fee                                                         | Los parámetros no se pueden cambiar después | **No**                                               |

"Irreversible" se escribe con esa palabra. Que la fee sube cerca de la resolución aparece **en la cotización**, no en un tooltip.

**Lo técnico está a un clic, nunca por defecto.** `poolId`, dirección del hook, `sqrtPriceX96`, `marketContract` y hash de transacción van detrás de "Details".

**Piso de accesibilidad:** contraste AA (§3), foco visible en Accent con 2 px, objetivos táctiles de 44 px, nada que dependa solo del color. Se revisa en 390 px y 1440 px, con preguntas de mercado largas y montos grandes.

**Se rechaza:** spinners a pantalla completa, modales sobre modales, tooltips con información necesaria para decidir, un botón destructivo al lado del principal, errores en toasts que desaparecen, botones deshabilitados sin decir por qué, y "Connect wallet" como pantalla vacía.

---

## 8. SEO

**Qué se busca.** En un hackathon, lo que más importa es la **vista previa del enlace**: jueces y mentores de UHI ven SUMO primero como una tarjeta en X, Discord o Telegram. Después, que "uniswap v4 hook prediction market", "prediction market liquidity" o "outcome token AMM" lleven a la web, y que cada mercado tenga su propia página indexable.

**Una sola fuente.** `web/src/lib/site.ts` tiene el nombre, el título, la descripción, las palabras clave y la imagen OG. `metadata.tsx`, `manifest.ts`, `robots.ts` y `sitemap.ts` leen de ahí; ningún texto de SEO se escribe en dos lugares.

| Pieza                | Archivo                                | Qué hace                                                                                                                                                                                                                                          |
| -------------------- | -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Título y descripción | `metadata.tsx`                         | **SUMO — Rebalancing pools for prediction markets**; plantilla `%s — SUMO`. Descripción ≤ 155 caracteres: "A Uniswap v4 hook that keeps YES and NO pools summing to 1, so LPs stop losing on both sides and earn fees that rise near resolution." |
| Open Graph y X       | `metadata.tsx` + `public/og-image.png` | Tarjeta 1200 × 630 con el titular **"YES + NO = 1. Always."** y el contraste del deck: plain LP 1,573 vs SUMO ~1,923 USDC                                                                                                                         |
| Datos estructurados  | `metadata.tsx` (`JsonLd`)              | `WebApplication`, categoría `FinanceApplication`, `isAccessibleForFree`, repo en `sameAs`                                                                                                                                                         |
| Canonical            | `metadata.tsx`                         | `alternates.canonical` en cada página                                                                                                                                                                                                             |
| Íconos y PWA         | `metadata.tsx` + `manifest.ts`         | Favicon SVG e ICO, apple-touch 180, manifest con íconos 192/512 y maskable                                                                                                                                                                        |
| robots.txt           | `robots.ts`                            | Todo rastreable, con el sitemap                                                                                                                                                                                                                   |
| sitemap.xml          | `sitemap.ts`                           | `/` y las páginas de mercado                                                                                                                                                                                                                      |

Palabras clave: Uniswap v4, hook, prediction markets, outcome tokens, liquidity, rebalancing, dynamic fees, Unichain. (Unichain describe la red, no una integración; ver 03.)

**Qué se indexa y qué no:**

| Ruta                   | Indexable      | Por qué                                                                                                                                                    |
| ---------------------- | -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `/` (Mercados)         | Sí             | La portada                                                                                                                                                 |
| `/markets/[id]`        | Sí             | Contenido propio: la pregunta y el precio del par. `generateMetadata` arma el título con la pregunta y la descripción con "YES 0.70 · NO 0.30 · fee 0.30%" |
| `/simulator`           | Sí             | Explica el problema del 01 con números; es lo que más se comparte                                                                                          |
| `/position`, `/create` | No (`noindex`) | Dependen de la wallet conectada: vacías para un buscador                                                                                                   |

Las páginas de wallet llevan `noindex` en la etiqueta meta, no `Disallow` en `robots.txt`: un buscador que no puede pedir la página tampoco lee el `noindex`.

**Rendimiento, que también es SEO:** fuentes con `next/font` (sin salto de diseño), portada renderizada en el servidor con los mercados ya leídos de la cadena para que el HTML tenga contenido, y `tabular-nums` para que los números no muevan el diseño al actualizarse.

**Cómo se verifica** (al cerrar la fase de la web del 08):

- Lighthouse, categoría SEO: 100 en `/` y en una página de mercado.
- `view-source` de `/`: `<title>`, `<meta name="description">`, `og:image` absoluto y el JSON-LD presentes en el HTML inicial.
- Vista previa real: pegar la URL en X, Discord y WhatsApp, y comprobarla en un validador de Open Graph.
- Rich Results Test de Google sobre el JSON-LD: sin errores.
- `/robots.txt`, `/sitemap.xml` y `/manifest.webmanifest` responden.

---

## 9. Dónde vive cada cosa

| Qué                                         | Dónde                                |
| ------------------------------------------- | ------------------------------------ |
| Fuentes de diseño (SVG) y referencia rápida | `brand/` (`README.md` en inglés)     |
| Lo que sirve la web                         | `web/public/`                        |
| Tokens de color y fuente                    | `web/src/app/globals.css`            |
| Texto y datos de SEO                        | `web/src/lib/site.ts`                |
| Metadata, manifest, robots, sitemap         | `web/src/app/`                       |
| Referencia visual original                  | Pitch deck y `video/sumo-video.html` |

La fase de la web del 08 arma la app alrededor de estos archivos: `layout.tsx` exporta `metadata` y `viewport`, carga Space Grotesk, Inter y JetBrains Mono con `next/font`, importa `globals.css` y dibuja `<JsonLd />`.

---

## 10. Pendientes

- **Símbolo.** Dibujar el círculo partido (§2) y exportar `logo`, `mark`, favicon e íconos. Hasta entonces, wordmark solo.
- **Dominio.** Producción en Vercel; confirmar el subdominio libre (`sumo.vercel.app` probablemente está tomado). Lección de proyectos anteriores: `canonical` y `og:image` deben apuntar a la URL de producción, no a un alias de preview protegido con login; si no, las tarjetas no se muestran. `site.ts` cae a la URL de producción de Vercel si falta `NEXT_PUBLIC_SITE_URL`.
- **OG por mercado.** Imagen generada por página de mercado (pregunta y par YES/NO) con `ImageResponse`. Mejora la vista previa; no es necesaria para la demo.
- **Dirección visual de las pantallas.** El kit fija color, tipo y voz; la composición de las pantallas del 04 se decide al empezar la fase de la web. El mock existente es el punto de partida.
