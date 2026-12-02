# Mercado, procedencia y comparación de venta

## Qué sabemos y qué no

Una clave de Auctionator como `PvE` o `PvP` no demuestra la región ni si un precio vino de una casa capital o neutral. Tampoco lo demuestra la ubicación del personaje al exportar. Una base histórica completa puede contener observaciones de varias visitas.

La casa neutral y la de cada facción muestran ofertas distintas en Forever (observado por el usuario, 2026-12-01). Auctionator no lo refleja: guarda todo bajo `<reglas> <facción del personaje>` (p. ej. `PvP Horde`, código de Auctionator 357 `Source_ModernAH/Variables/Main.lua`), así que en su archivo los escaneos de Bahía del Botín, Gadgetzan o Vista Eterna quedan mezclados con los de tu capital. Para separarlas, el addon WoWForeverBridge 1.4.0 anota por su cuenta lo que muestra cada casa (sección **Precios por casa** abajo).

La inspección del paquete público [Auctionator 340](https://curseforge.com/wow/addons/auctionator/files/9037876) describe separación regional por ruleset, no una clave explícita neutral/capital. No demuestra la versión instalada del usuario.

## Precios por casa (WoWForeverBridge 1.4.0)

Al abrir una casa de subastas, el addon la identifica con dos señales que no dependen del idioma del cliente:

- el **ID del subastador** (`UnitGUID("npc")`), comparado con la lista de subastadores de Classic de CMaNGOS classic-db (`creature_template` con `NpcFlags` 4096). Son neutrales los de facción 120 (Bahía del Botín: 9858, 15677, 15681), 474 (Gadgetzan: 8661) y 855 (Vista Eterna: 9857);
- la **facción del subastador** (`UnitFactionGroup("npc")`): `Horde`/`Alliance` en las capitales y `nil` en los goblins neutrales (documentado en warcraft.wiki.gg, API_UnitFactionGroup).

Si las dos señales discrepan, o no hay subastador a la vista, la casa queda sin identificar y sus precios solo van al diario general. Con la casa identificada, el addon anota los resultados que esa casa muestra (búsquedas, escaneo resumido de Auctionator y escaneo completo replicado), uno por ítem simple (sin armas, armaduras, mascotas ni variantes con sufijo), con la semántica diaria del diario: último mínimo, mínimo y máximo del día, unidades y veces visto. La evidencia de la última detección (casa, método, ID del subastador) viaja con el diario y se muestra en Mercado.

El plugin guarda esos días en un historial propio (`casas-{a,b}.json`, 45 días, ≤3,5 MB) aparte del almacén de mercado, y compara la casa de tu facción con la neutral en la tarjeta **¿Dónde vender?**.

**Comisión: supuesto editable.** El juego no expone la comisión por API (no hay función en `C_AuctionHouse` que la devuelva). Por decisión del usuario (2026-12-01), la comparación por casa usa los valores de Classic, **5 % en la casa de facción y 15 % en la neutral**, rotulados siempre como supuesto y editables en la tarjeta. El depósito no se cuenta: se devuelve si el ítem se vende y se pierde si expira (en la neutral es mayor). Medir la comisión real desde las facturas del correo queda como mejora posible.

Esta excepción vale solo para la comparación por casa del addon. La comparación capital/neutral de **fuentes aisladas importadas a mano** (abajo) mantiene su regla: sin tasa verificada, el neto es un escenario.

## Regla de confianza

- Conservar la clave original de origen y las variantes exactas.
- No identificar una economía a partir de nombres, ciudad o facción.
- Datos históricos sin prueba de origen permanecen **sin identificar**.
- Una observación nueva identificada no convierte retroactivamente todo el histórico en identificado.
- Los datos de regiones y rulesets distintos no son alternativas para la venta del mismo personaje.

Si capital y neutral comparten ofertas, hay una sola serie económica; las comisiones pueden describir canales de publicación distintos. Si tienen ofertas separadas, hacen falta capturas realmente separadas. Ninguna migración puede reconstruir información que el exportador no conservó.

## Cómo interpretar la comparación

El último mínimo anunciado no es un precio de venta garantizado. La fecha efectiva pertenece a cada observación, no al momento de importar el archivo. Una ausencia significa falta de datos, no precio cero.

El neto por una venta, cuando la comisión está acreditada, resta solo esa comisión del precio bruto. Viaje, fabricación y pérdidas por expiración son costes aparte. Un depósito reembolsado al vender no es un gasto definitivo. Los ingresos personales de TSM se mantienen separados: no se les vuelve a descontar una comisión de forma automática.

Cuando faltan procedencia, tasas o fechas compatibles, la interfaz debe explicar el bloqueo en lugar de recomendar dónde vender. Un escenario hipotético debe rotularse como tal y no autoriza recomendaciones.

## Seguimiento local

La actualización automática sondea **cada 30 s** tres fuentes locales dentro de la carpeta concedida a la app: `Auctionator.lua` (precios anunciados), `TradeSkillMaster.lua` (contabilidad personal, como datos CSV) y el diario `WoWForeverBridge.lua` (una entrada por día que sobrevive la poda de ~21 días de Auctionator). No consulta todos los mercados en vivo. Después de escanear en el juego, `/reload` o cerrar sesión permite que el addon escriba sus SavedVariables. Importar hoy un histórico antiguo no vuelve recientes sus observaciones. El puente es **transporte, no exportador verificado**: sus precios, como los de un Auctionator real sin exportador, se etiquetan **UNKNOWN** por diseño.

El agente no necesita abrir archivos privados de cuenta para probar estas reglas. Las pruebas automatizadas usan fixtures sintéticas y un SDK simulado; no certifican el comportamiento del servidor.

## Comprobación pendiente dentro del juego

Con el addon 1.4.0, `/wfb casa` dice qué casa detectó y con qué señal; tras buscar el mismo ítem en tu capital y en una casa neutral, la tarjeta **¿Dónde vender?** debe mostrar dos precios distintos. Pasos en `addon/WoWForeverBridge/VERIFICAR.md`.

Para fuentes aisladas importadas a mano, la regla anterior sigue igual. Para cerrar la duda neutral/capital, obtener búsquedas de varias ofertas identificables en ambas ubicaciones, misma región y ruleset, próximas en el tiempo. Un precio mínimo idéntico o distinto por sí solo no basta: las ofertas cambian continuamente. Contrastar también lo que el exportador conserva por cada observación.

No es necesario publicar, cancelar, comprar ni transferir oro para esta comprobación. Si no hay evidencia reproducible, la conclusión sigue siendo **no determinado**.

## Interfaz de comparación (pestaña Mercado)

La vista Mercado muestra un aviso **UNKNOWN** cuando los precios provienen de un Auctionator real sin exportador verificado, aunque el guardado esté en esquema antiguo. En ese estado la comparación capital/neutral aparece bloqueada con el motivo, sin sugerir dónde vender.

Las observaciones aisladas se eligen por su **identidad verificada** (región, ruleset, piscina, canal y ventana declarada), nunca por el nombre del reino: dos fuentes distintas pueden usar el mismo nombre. Las etiquetas son declaradas y validadas por esquema; un JSON autodeclarado «verified» no se acredita sin un adaptador de confianza configurado.

La tabla de comparación distingue bruto, neto y su fecha de observación. El neto sólo se calcula con una comisión verificada, etiquetada, fechada y no futura; si falta, se rotula **escenario**. Las filas ausentes en un lado se explican como falta de datos, nunca como precio cero, y cada fila muestra sus motivos. No se muestran porcentajes inventados (5 %/15 %) ni afirmaciones de liquidez o beneficio garantizado.

Dos ámbitos de la **misma piscina** no se cuentan como dos fuentes: se muestran como una sola serie con canales alternativos y sin delta. Sólo se comparan entre sí piscinas distintas dentro de la misma región, ruleset y ámbito de observación. El botón de restauración del respaldo previo a v2 exige una confirmación explícita en dos pasos. Ese respaldo (`pre-v2-backup.json`) se guarda **troceado en partes ≤3 MiB + manifiesto** cuando supera el tope de 4 MiB por archivo del host (`electron/plugin-files-ops.ts`); `readBackupDoc` reensambla el documento lógico al leer. Si el rollback falla, el respaldo nunca se sobrescribe: es la única copia del estado v1.
