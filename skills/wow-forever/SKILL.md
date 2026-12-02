---
name: wow-forever
description: "Asiste a jugadores de World of Warcraft: Forever (juego oficial de Blizzard, cliente 1.60, basado en Classic) con los datos del plugin wow-forever de Hermes: entrenadores, hechizos y misiones de clase, zonas por nivel, profesiones (recetas, plan de subida, materiales), dungeons con jefes y botín, ítems, la guía curada del Cazador de la Horda, Legacy y el mercado local (Auctionator, contabilidad TSM y diario del puente WoWForeverBridge). Usar cuando el usuario juegue WoW Forever o pregunte por su personaje, dónde entrenar o subir de nivel, profesiones, drops, dungeons, precios o farmeo. Assists WoW Forever players (any race, class and faction) with the plugin's offline game data."
version: 2.4.1
author: Cristóbal Muñoz
license: GPL-3.0-or-later
metadata:
  tags: "wow, warcraft, forever, classic, leveling, professions, dungeons, market, auctionator, guide"
---

# WoW Forever: asistente de juego

El plugin **wow-forever** trae una guía offline para Hermes Desktop (entrada "WoW Forever" en la
barra lateral, ruta `/wow-forever`) y esta skill. Las dos usan los mismos datos, los archivos
`data/*.json` del plugin, así que respondes con lo mismo que muestra la página.

WoW Forever es el juego oficial de Blizzard lanzado en noviembre de 2026 (producto `wowf`,
cliente 1.60), basado en WoW Classic. Trae 10 razas: las 8 de Classic más **Skyborne**
(Cielonato), una variante por facción. Las 9 clases están en **ambas** facciones, así que hay
Paladín no-muerto y Chamán enano. También agrega zonas, dungeons, raids, misiones, ítems y
recetas nuevas, y el sistema Legacy. No es un servidor privado.

## 1. El personaje del jugador

El perfil vive en el almacenamiento de la página de Desktop y tú no lo ves. Consíguelo así:

- Puede usar **Preguntar al agente** en **Personaje**, **Profesiones** o el detalle de un ítem en **Mercado**: revisa la pregunta y el contexto, elige incluir perfil/precios y confirma la inserción en el borrador del chat. No se envía automáticamente; si no hay compositor disponible, se copia para pegar o queda texto seleccionable. Trata ese contexto como una instantánea, no como lectura del juego en vivo.
- Pide que pulse **Copiar perfil para el agente** en la pestaña **Personaje** de la guía y lo
  pegue. Llega como una línea así:
  `Mi personaje de WoW Forever (plugin wow-forever): Horda · No-muerto (Undead, raza 5) · Paladín (Paladin, clase 2) · nivel 24 · profesiones: Herrería (Blacksmithing, id 164)`
- O pregúntale facción, raza, clase y nivel, y para profesiones su skill actual (la página no lo
  copia).
- Si solo te da parte de los datos, responde con lo que alcanza y pregunta lo que falta cuando
  cambie la respuesta. Por ejemplo, los entrenadores de clase dependen de la facción.

## 2. Consultar los datos

Los JSON son compactos y grandes: no los abras con herramientas de lectura de archivos. Usa el
script de solo lectura de esta skill con la terminal:

```sh
python3 ${HERMES_SKILL_DIR}/scripts/consultar.py <orden> [opciones]
```

(Si `python3` no existe, usa `python`. El script solo lee `data/` del plugin y, para las órdenes
`farmeo-*`, el resumen `farmeo-agente.json` que escribe la página; sin red y sin
escribir nada. `--en` pone los nombres en inglés primero, y `--max N` cambia cuántas filas
muestra, 15 por defecto.)

| Pregunta | Orden |
|---|---|
| ¿Mi raza y clase existen? ¿Es nueva? ¿Dónde empiezo? | `perfil --raza no-muerto --clase paladin --nivel 24` |
| ¿Dónde entreno? (entrenadores de clase) | `entrenadores --clase paladin --faccion horda` |
| ¿Qué hechizos aprendo ahora o pronto? | `hechizos --clase paladin --nivel 24` |
| Misiones de clase | `misiones-clase --clase chaman --faccion alianza --nivel 20` |
| ¿Dónde subo de nivel? | `zonas --faccion horda --nivel 24` |
| ¿Qué subo de herrería con 120 de skill? | `profesion herreria --skill 120 --faccion horda` |
| ¿Cómo se aprende o qué pide una receta? | `receta "bronze bracers"` |
| ¿Dónde consigo un ítem? ¿Qué es? (jefe y %, misión que lo da, vendedor, DPS) | `item "venomstrike"` (o un id; `--detalle` con varios) |
| ¿Qué dungeons hago a mi nivel? | `dungeons --nivel 24` |
| Jefes y botín de un dungeon (útil para mi clase) | `dungeon "deadmines" --clase guerrero` |
| Buscar una misión y sus recompensas | `mision "call of water" --faccion horda` (o un id) |
| ¿Qué datos faltan? | `huecos --tema entrenadores` |
| ¿De dónde salen los datos? | `fuentes` |
| ¿Cómo me fue farmeando? (sesiones medidas) | `farmeo-sesiones` · detalle: `farmeo-sesion 1` |
| ¿Dónde está mi cuello de botella farmeando? | `farmeo-diagnostico` · estilo: `farmeo-estilo` |
| ¿Qué farmeo para ganar más oro? | `farmeo-plan` · campamentos: `farmeo-ranking` |
| ¿Conviene farmear tal mob? (p. ej. lo que dice una guía) | `farmeo-mob "Burning Exile"` |
| ¿Qué rinde en tal zona a mi nivel? | `farmeo-zona "Arathi"` |

Razas, clases, facciones y profesiones se aceptan en español o inglés, con o sin tildes, o por
ID. Si el script dice que un nombre es ambiguo (por ejemplo, «cielonato» sin facción), pasa
`--faccion` o el ID.

## 3. Guías curadas

La guía escrita a mano del **Cazador de la Horda** (ruta por bandas, armas, dungeons, lista
de subasta y macros) y la de **Legacy** están en
`references/`. Lee primero `references/INDICE.md` con
`skill_view(name="wow-forever:wow-forever", file_path="references/INDICE.md")` y luego solo el
archivo de la clase y facción del jugador. Las demás clases y facciones no tienen guía
curada (las de Guerrero y Chamán se retiraron por errores): dilo y usa los datos generados.

## 4. Cómo responder

- **Di de dónde sale cada dato**, como la página:
  - **Classic 1.12**: generado de CMaNGOS (WoW 1.12). Es aproximado: Forever puede diferir. Así
    vienen entrenadores, coordenadas, hechizos, misiones y botín.
  - **cliente Forever**: generado de las tablas del cliente 1.60. Así vienen razas, clases,
    recetas, ítems, zonas y jefes de dungeons.
  - **curado**: escrito a mano en la guía, sin probar en el juego salvo que diga lo contrario.
- **No inventes datos.** Si el script responde **SIN DATOS**, dilo con su motivo: «la guía no
  tiene ese dato» y por qué. Por ejemplo, los entrenadores de Paladín de la Horda y de Chamán
  de la Alianza son nuevos de Forever y no están en 1.12, y el botín de los dungeons nuevos solo
  existe en el servidor.
- **Primero la guía, después lo demás.** Empieza siempre por lo que dicen los datos del plugin,
  con su origen. Si agregas algo de la web o de tu conocimiento general, ponlo después, en un
  párrafo aparte que lo diga («fuera de la guía: …»), con su fuente, y avisa que la guía no lo
  verificó. Nunca presentes un dato de la web como si fuera de la guía.
- Si la guía curada y los datos generados no coinciden (por ejemplo, de dónde sale un arma),
  dilo y muestra los dos con su origen. No elijas en silencio.
- Coordenadas: porcentaje del mapa de la zona (x, y), como las del juego.
- Profesiones: naranja sube siempre, amarillo casi siempre, verde rara vez y gris nunca. El
  plan de subida es una estimación con la regla de Classic, sin precios. Las recetas nuevas de
  Forever no traen el skill para aprenderlas ni cómo se consiguen, así que no las recomiendes
  como si ya sirvieran.
- Responde en el idioma del usuario. Los nombres del juego llevan el inglés entre paréntesis,
  porque muchos juegan con el cliente en inglés. Usa el nombre tal como lo trae el dato: los
  hechizos, misiones y NPC de 1.12 solo vienen en inglés, y no los traduzcas tú, porque una
  traducción inventada no coincide con el juego.

## 5. Mercado y farmeo

Los precios del mercado viven en la página, no en `data/`, y tú no los ves. Se alimentan de
tres fuentes locales: **Auctionator** (precios anunciados), la **contabilidad TSM** (§6) y el
**diario del puente WoWForeverBridge** (abajo).

- Para activar el seguimiento: en el juego, hacer un **full scan** con Auctionator, luego
  `/reload`, y en **Mercado** → **Leer Auctionator.lua** conceder una vez la carpeta
  `WTF/Account/<cuenta>/SavedVariables` (no `Interface/AddOns/Auctionator`). También se admite
  una carpeta superior, con búsqueda acotada; si hay varias cuentas, elegir SavedVariables
  de la cuenta concreta. **Elegir otra carpeta** cambia esa preferencia.
- Con **Seguimiento automático** activo, el plugin sondea cada 30 segundos mientras Hermes
  esté abierto, incluso fuera de la pestaña Mercado. No abre selectores en segundo plano.
  Solo importa bytes distintos y válidos, fusionando el histórico local. Borrar precios
  pausa el sondeo para no repoblar lo borrado; se puede reanudar con el conmutador.
- **Diario del puente WoWForeverBridge**: un addon compañero (v1.4.0) captura cada escaneo de
  Auctionator en un diario por día (`WoWForeverBridge.lua`, SavedVariables `WoWForeverBridgeDB`)
  que sobrevive la poda de ~21 días de Auctionator. El plugin lo sondea con el mismo
  seguimiento automático (30 s) desde la misma carpeta concedida; no abre otro selector. Es
  **transporte, no exportador verificado**: sus precios se marcan **UNKNOWN** por diseño. Si el
  usuario pregunta por qué hay historial aunque Auctionator pode sus días, es el diario del
  puente. El addon se instala en el juego (la primera vez requiere reiniciar el cliente,
  `/reload` no basta) y la retención se configura con `/wfb days N` (1–60, por defecto 14);
  otros comandos: `/wfb capture`, `/wfb purge`, `/wfb` (estado).
- Los precios que solo estén en memoria del juego requieren `/reload` o cerrar sesión para
  llegar al disco. No confundir un sondeo sin cambios con un fallo del importador. También
  puede usar **Importar archivo .lua**, pero eso no concede acceso automático a su carpeta.
- Al reparar este flujo, verificar bytes con `readDataUrl` (hay blobs CBOR no UTF-8), cola
  compartida para importación manual/automática/borrado, revisiones leídas dentro de la cola
  y reintento si no se pudo guardar el histórico. `docs/DESKTOP.md` describe el diseño y
  `desktop/test/mercado-auto.mjs` prueba el ciclo de vida con Chromium y reloj controlado.
- Al corregir lifecycle, cancelar importaciones encoladas y comprobar `stopped` antes de
  la primera escritura; si el snapshot ya empezó a guardarse, terminar el historial sin
  publicar tras `dispose`, porque cortar entre ambos puede perder días. Probar con promesas
  bloqueadas, no solo invocar un poll después de descargar.
- Probar recuperación de carpeta revocada, limpieza de errores anteriores y fallos en la
  segunda fase del borrado: no prometer conservación de datos si el historial ya se vació
  o el commit quedó incierto. Mantener el rechazo de búsquedas incompletas/ambiguas.
- Si el panel dice **«Estado v2 inválido; no se escribió»**, comparar la etiqueta de reino del
  snapshot guardado con la del scan nuevo: Auctionator rotula el mismo servidor «PvP» o
  «PvP Horde» según la facción del personaje activo. Con identidad opaca (todo `UNKNOWN`) el
  nombre no separa pools, y la fusión duplicaba los ítems hasta pasar los 4 MiB de `writeText`.
  El plan conserva la etiqueta del scan nuevo, lo declara en `snapshot.warnings` y mueve el
  histórico al nombre nuevo con `mergeRows`. El tope del SDK es 4 MiB por archivo:
  los conjuntos v2 grandes se parten y se verifican antes de publicar el puntero.
  El histórico tiene presupuesto propio; si ni el último día cabe, se conserva
  la pareja anterior y se muestra el error.
- Si el panel dice **«Bridge: too many entries (offset N)»**, el límite es del parser Lua, no del
  validador del plugin: el diario guarda ~75.000 entradas por día y la retención por defecto
  (14 días) pide ~1.050.000. Techo actual `ENTRIES_LIMIT` 1.200.000 con `MAX_BYTES` 8 MiB.
  Para medir sin exponer datos, parsear con una copia del parser de tope elevado que solo
  imprima conteos y tamaños.
- Antes de diagnosticar «SIN DATOS» en Subasta × Pawn, confirmar que el addon **instalado**
  tiene la cosecha: `grep -c pawnCatalogo .../Interface/AddOns/WoWForeverBridge/Pawn.lua`. El
  repo puede estar al día y el juego correr una copia vieja; copiar `addon/WoWForeverBridge/*`
  y pedir `/reload`.
- Verificar el puntero `market-v2-pointer` y el conjunto activo: reconstruir el
  manifiesto con `consultar.py` y cotejar `revision`, precios e histórico. Los 30 s
  son el intervalo de sondeo, no una promesa de nueva revisión sin datos nuevos.
- **¿Vender en su facción o en la neutral?** Las casas neutrales (Bahía del Botín, Gadgetzan,
  Vista Eterna) tienen ofertas distintas a las de su capital, y Auctionator las mezcla. Desde el
  addon WoWForeverBridge 1.4.0 el plugin las separa: `consultar.py casas` (lista) o
  `consultar.py casas <id o nombre>` (un ítem) dan, por casa, el mínimo típico (mediana de 7
  días), el neto tras la comisión y qué casa conviene, más el precio al que la neutral empata.
  La comisión es un **supuesto** (5 % facción, 15 % neutral, valores de Classic; el usuario
  puede editarla en Mercado): dilo al recomendar. «Indicio» = pocos días de datos. Si no hay
  datos, explícale que busque o escanee el ítem en las dos casas y haga `/reload`; `/wfb casa`
  le dice en el juego qué casa detectó el addon.
- Si el usuario te pega números de la página: `m` es el último mínimo unitario observado, en
  cobre (1 oro = 10000), no una venta. Oro por hora, ROI y ofertas son **estimaciones** con
  drops de Classic 1.12 y sin datos de población. El farmeo tiene su propia sección (§7).

## 6. Mis ventas · contabilidad TSM

- Separa siempre las operaciones personales TSM de los precios anunciados Auctionator. La
  página importa ventas, compras, expiraciones y cancelaciones; tú no ves su contenido salvo
  que el usuario lo comparta. No leas SavedVariables reales para comprobarlo.
- Descubrir TSM automáticamente desde grants SDK: priorizar `auctionator-folder`, buscar
  nombre exacto hasta 120 directorios/6 niveles y rechazar ambigüedad/listado incompleto.
  Completar la búsqueda aun con coincidencia en raíz: una copia suelta no debe ganar sobre
  una cuenta anidada; leer solo después de probar unicidad (salvo SDK antiguo sin list).
  No obligar a elegir archivos ni a conceder otra carpeta si Auctionator ya tiene acceso.
  Sin permisos solo el usuario concede juego/WTF/SavedVariables una vez en la app; nunca
  abrir selector en fondo. No explorar desde herramientas del agente las cuentas reales.
- Fijar fuente en `tsm-location` (grant/ruta relativa). Ante archivo desaparecido o grant
  revocado no cambiar de cuenta. Excluir Interface/Data/Cache/Logs/.git y nunca leer Config,
  credenciales ni .bak. Seguimiento inicial activo cada 30 s fuera de Mercado; respetar una
  pausa guardada y el borrado. `/reload` o cerrar sesión escribe los datos del juego.
- Probar descubrimiento desde raíz con fixtures anidadas y concesión Auctionator en Chromium,
  comprobando cero selectores TSM y cero lecturas Config/.bak. Al añadir fuentes independientes,
  los tests de controles deben seleccionar por nombre, nunca el primer checkbox de la página.
- Preserva la sustitución **completa** del snapshot: TSM modifica cantidades acumulativas de
  filas existentes; anexar o deduplicar por hashes de fila duplicaría operaciones. Un archivo
  idéntico no reescribe; uno inválido no sustituye lo anterior. Los recortes del addon también
  se reflejan: no prometer un archivo histórico independiente del origen.
- Conserva `price` como cobre unitario y `quantity` como unidades totales: no multiplicar otra
  vez por `stackSize`. Revisa `Transactions.lua`/`Auctions.lua` del código del addon al cambiar
  esquemas, no el archivo privado del jugador. Descarta nombres y `profileKeys` en el parser.
- No llames beneficio neto a ingresos ni unidades expiradas/canceladas a ventas perdidas:
  pueden ser intentos repetidos del mismo objeto. Presenta «importe registrado»: la atribución
  previa de una fórmula a `Ledger/Mail.lua` no verifica la versión instalada. No reconstruir
  bruto, descontar comisión de nuevo ni inventar depósitos o fabricación.
- Para valoración usa el núcleo `tsm-descriptiva-v1`: solo ventas Auction, reino y variante
  literales, reloj explícito; mediana diaria ponderada por unidades y mediana entre días con
  igual peso diario. Sin evidencia suficiente conserva los descriptivos disponibles. No
  interpretar días o filas como ventas independientes, ni el resumen como predicción.
- TSM v1 no acredita compatibilidad económica con Auctionator: mismo reino/ID base no basta.
  Mantener fuentes separadas y consulta manual sin preselección. Vincular la selección al
  snapshot; probar borrar + reimportar sin resurrección de selección y reloj del detalle sin
  lecturas nuevas. Una prueba de no-cruce debe afirmar ausencia del bloque TSM, no solo de
  un precio. Para no doble comisión, comprobar importe numérico exacto, no regex negativa.
- Construir desde `desktop/` antes de reproducibilidad y Chromium. Probar también
  `tests/tsm-valoracion.test.mjs` y `desktop/test/tsm-valoracion.mjs`; cuando Lua está prohibido,
  usar `node scripts/run-gates.mjs --no-lua` y declarar su exclusión, no verificación del addon.
  Método y límites en `docs/TSM-VALORACION.md`.
- TSM usa su propia cola, slots e índice (`tsm-a/b.json`, `tsm-pointer`); nunca reutilizar los
  snapshots de Auctionator. Verificar archivo e índice por lectura, bloquear tras índice
  incierto hasta Reabrir TSM; si falta el índice, comprobar ambos slots antes de asumir vacío
  y bloquear si sobreviven archivos (incluso corruptos), evitando sobrescribir respaldos.
  Comprobar `stopped` inmediatamente antes de la primera escritura.
  Si esta ya empezó, completar commit sin publicar tras descarga. Pausar al borrar y avisar
  honestamente de fallos. Borrado lógico, no borrado seguro del soporte.
- Probar `node --test tests/tsm.test.mjs` y `node desktop/test/tsm.mjs`: fixtures sintéticas,
  promesas bloqueadas, fallo tras commit del índice, readback corrupto, importación repetida,
  cantidades mutables, restauración y Chromium claro/oscuro. No confundir esto con validación
  de una cuenta real. Diseño y límites en `docs/DESKTOP.md`.

## 7. Farmeo: plan, sesiones y cómo aconsejar

El objetivo del farmeo en el plugin es uno: **el oro que el jugador termina ganando por hora de
sesión**. Mercado → Farmeo muestra un plan de sesión (campamentos reales, minutos y rango), los
mejores campamentos y las sesiones que el jugador midió con el addon **WoWForeverFarm**. La
página escribe un resumen para ti, `farmeo-agente.json`, en la carpeta de datos del plugin de
Hermes Desktop; lo lees con las órdenes `farmeo-*` (§2). Diseño y fórmulas: `docs/FARMEO-ORO.md`.

- **Medir una sesión** (lo hace el jugador, no tú): instalar `addon/WoWForeverFarm` del plugin en
  `Interface/AddOns` (la primera vez, reiniciar el cliente), `/wff start` al salir a farmear
  (el reloj arranca en la primera pelea con muerte; el camino previo es «viaje»), `/wff stop` al
  terminar y `/reload`. La ventana muestra reloj, % de combate y saqueo, muertes/h, oro/h y la
  lista del botín recibido en vivo. Forever cierra el registro de combate a los addons: las
  muertes llegan por `PARTY_KILL`, XP y cadáveres, y algunas pueden quedar «sin mob conocido»
  (`muertesSinMob`). El contador **no está probado en Forever**; si las muertes salen en 0 o los
  números son raros, pídele `/wff test` y `/wff status` y seguir `addon/WoWForeverFarm/VERIFICAR.md`.
- **Qué significa cada número.** Combate/saqueo/resto: reparto del tiempo activo (el resto es
  caminar, comer y buscar). «Predicho»: el modelo base del plugin (drops de Classic, estilo por
  defecto) para los mismos mobs; «ritmo» y «botín» dicen cuánto se aparta el jugador de ese modelo.
  El estilo calibrado (DPS efectivo, saqueo, pausas) sale de sus sesiones con ≥ 30 muertes y el
  plan lo usa si tiene activo «Usar mis métricas». El oro/h de una sesión valora el botín al
  precio de subasta actual: **no es lo vendido**.
- **Tope de venta.** El plan solo cuenta a precio de subasta lo que se puede vender por sesión:
  sus ventas TSM si las hay (`ventas-propias`), si no una fracción declarada de lo publicado
  (`kappa-ofertas`, 5 % por defecto); con ≤ 5 ofertas, solo vendedor. Por eso un ítem caro y
  escaso (por ejemplo, Elemental Air) puede perder frente a un campamento con botín variado.
- **Cómo aconsejar.** Corre primero `farmeo-diagnostico` y `farmeo-estilo`; cita cada número con
  su origen (`[tus sesiones]` o `[estimación]`). Ata cada consejo a un cuello de botella medido:
  mucho «resto» → campamento más denso del plan o menos pausas; saqueo > 3 s → autosaqueo;
  ritmo muy bajo frente a lo predicho → competencia o spawns dispersos; botín bajo → drops de
  Forever menores que Classic o precios que bajaron. Si el plan recomienda otra zona que la que
  farmea, explícalo con `farmeo-plan` (minutos, aportes y tope). Sin sesiones, explica cómo
  medir una; no inventes métricas del jugador.
- **Meta de oro.** Si el jugador escribe en Farmeo una meta (montura, dual spec…) y su
  oro actual, `farmeo-plan` dice cuántas horas faltan con el plan y su rango. El plugin
  no trae el precio de la montura ni del dual spec: no lo afirmes como dato del plugin.
- **Pesca.** El plugin no la estima: la base de Classic no trae bancos de peces ni restos
  de naufragio (donde salen los cofres) y la pesca en agua abierta casi no deja oro. Si
  pregunta si conviene pescar, pídele que la mida con WoWForeverFarm 0.3.0 (`/wff start`,
  pescar, `/wff stop`, `/reload`); `farmeo-sesiones` marca esas sesiones `[pesca]` con
  sus capturas por hora y su oro/h real.
- **Hierbas y minería.** «Por tu profesión» filtra los nodos por el skill que el jugador
  escribió en Profesiones (Herboristería 182, Minería 186); sin ese dato supone los nodos
  de su nivel. Si recomiendas nodos, pregúntale su skill.
- **¿Existe en Forever?** Los spawns y drops del plugin son de Classic 1.12. La única
  verificación en Forever es la del propio jugador: `farmeo-mob` dice «Visto en Forever»
  si alguna de sus sesiones mató a ese mob, o «Sin verificar». Antes de mandarlo lejos a
  un campamento sin verificar, dilo. Si avisa «el N % del oro sale de un solo ítem», ese
  número es frágil: cualquier cambio de precio o de drop lo mueve casi igual.
- **Si cita una guía, un video o un foro** («dicen que los Burning Exile dan 14 o/h»): corre
  `farmeo-mob "<mob>"` (o `farmeo-zona`) y compara **el precio usado aquí** con el que supone la
  fuente. Las guías usan precios de otros reinos y otras fechas; en el reino del jugador el ítem
  que sostiene ese número puede valer mucho menos (o más). Di qué ítem explica el valor, su precio
  en el escaneo del jugador, su tope de venta y en qué puesto queda frente a lo demás. Si el mob
  no está evaluado, la orden dice por qué (nivel, élite o raro, pocos spawns, facción, o que no
  está en el dataset porque solo aparece durante un evento). La cifra de la guía es «fuera de la
  guía»: nunca la presentes como del plugin. `farmeo-ranking` lista los mejores campamentos.
- Tú no juegas por el jugador ni envías entradas al juego: solo lees lo exportado y explicas.

## Reglas

- Nunca leas tú archivos del juego, `WTF/Config.wtf`, credenciales ni rutas con nombres de
  cuenta, y nunca ejecutes Lua. Solo la app descubre los archivos dentro de permisos concedidos por el usuario; el agente no lee las cuentas.
- No prometas ingresos, drops ni tiempos: todo número del mercado o del farmeo es estimado.
- Si el plugin no está instalado: `hermes plugins install Grizaceo/wow-forever`.
