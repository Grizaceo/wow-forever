# WoW Forever Bridge 1.4.0 — verificación en el juego

La detección de casa y la captura por casa están probadas con la API de WoW simulada
(`addon/tests/test_bridge.lua`), **no en el cliente de Forever**. Esta lista confirma en
el juego lo que la simulación no puede: que el subastador se ve como unidad `npc`, que
su facción no llega como valor secreto y que los eventos de la casa moderna
(`C_AuctionHouse`) llegan al addon.

## Instalar

1. Cierra el juego o haz `/reload` después de copiar.
2. Reemplaza `World of Warcraft/_forever_/Interface/AddOns/WoWForeverBridge` por la carpeta
   `addon/WoWForeverBridge` del repo.
3. Al entrar con un diario viejo, el chat avisa «diario compactado (formato 2)». Es
   normal: quita las copias repetidas y las variantes de equipo, que siguen llegando al
   plugin desde `Auctionator.lua`. Tras el primer `/reload`, `WoWForeverBridge.lua` debería
   bajar de decenas de MB a unos pocos.

## Comprobar la detección

1. Abre la casa de subastas de tu capital. El chat dice «casa de subastas de la Horda»
   (o «de la Alianza»). `/wfb casa` muestra el método: lo esperado es `id+faccion`.
2. Abre una casa neutral (Bahía del Botín, Gadgetzan o Vista Eterna). El chat dice «casa
   de subastas neutral»; `/wfb casa` también debería mostrar `id+faccion` y el subastador
   (9858, 15677, 15681, 8661 o 9857).
3. Si sale «no pude identificar esta casa» o el método es `conflicto`, anota el subastador
   y la ciudad: puede ser un subastador nuevo de Forever, fuera de la lista de Classic.

## Comprobar la captura

1. En cada casa, busca el mismo ítem de comercio (por ejemplo Paño de seda) o lanza el
   escaneo de Auctionator.
2. `/wfb casa` cuenta los precios anotados por casa.
3. `/reload` y abre Hermes Desktop → WoW Forever → Mercado. La tarjeta **¿Dónde vender?**
   muestra el ítem con un precio por casa y cuál conviene.

Si un escaneo completo termina, el chat dice «escaneo completo en la casa …: N ítems
anotados». Si no aparece, el cliente no entregó la lista replicada y solo cuentan las
búsquedas y el escaneo resumido. Eso basta para comparar.

## Qué no hace

- No compra, no publica, no cancela ni envía nada: solo lee lo que la casa ya muestra.
- Las armas, armaduras y mascotas no se comparan por casa porque sus variantes (sufijo
  «of the Monkey», nivel de objeto) comparten ID.
- La comisión de cada casa no se lee del juego. El plugin usa 5 % y 15 % como supuesto
  editable.
