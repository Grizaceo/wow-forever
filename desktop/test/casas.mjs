// Chromium + plugin generado: precios por casa (facción / neutral) del addon
// WoWForeverBridge 1.4.0 con datos sintéticos. Verifica la tarjeta «¿Dónde
// vender?», la comisión supuesta y editable, el bloque del detalle y el
// contexto del agente. Nunca lee archivos del juego.
import { iniciar, PERFILES } from './arnes.mjs'

const a = await iniciar()
const { check } = a
const SV = 'WTF/Account/SYNTHETIC/SavedVariables/'
const hoy = Math.floor((Date.now() - Date.UTC(2020, 0, 1)) / 86400000)
const at = Math.floor(Date.now() / 1000) - 60

const auction = `AUCTIONATOR_PRICE_DATABASE={__dbversion=8,["PvP Horde"]={version=2,` +
  `["4306"]={m=110,h={["${hoy}"]=110},l={["${hoy}"]=100},a={["${hoy}"]=40}},` +
  `["2589"]={m=50,h={["${hoy}"]=50},l={["${hoy}"]=50},a={["${hoy}"]=200}}}}`
const slot = (casa, items, extra = '') =>
  `["PvP|${casa}"]={grupo="PvP",casa="${casa}",fj="Horde",at=${at}${extra},items={${Object.entries(items).map(([k, v]) => `["${k}"]="${v}"`).join(',')}}}`
const diario = `WoWForeverBridgeDB={version=1,formato=2,retentionDays=14,` +
  `entries={[${hoy}]={day=${hoy},at=${at},realm="PvP Horde",items={["4306"]="${hoy},110,110,100,40",["2589"]="${hoy},50,50,50,200"}}},` +
  `casas={v=1,dias={` +
  `[${hoy - 1}]={${slot('Horde', { 4306: '100,100,100,40,1', 2589: '50,50,50,200,1' })},${slot('Neutral', { 4306: '140,140,140,6,1', 2589: '52,52,52,30,1' })}},` +
  `[${hoy}]={${slot('Horde', { 4306: '100,95,100,35,2', 2589: '50,50,50,180,1' })},${slot('Neutral', { 4306: '140,140,140,5,1', 2589: '52,52,52,25,1' }, ',c=1')}}` +
  `},ultima={casa="Neutral",metodo="id+faccion",npc=8661,grupo="PvP",fj="Horde",at=${at}}}}`

const { p, cerrar } = await a.abrir('claro', { perfil: PERFILES.cazadorHorda })
await p.click('[data-tab="mercado"]')
const tarjeta = p.locator('[data-testid="tarjeta-casas"]')
await tarjeta.waitFor()
check('tarjeta visible sin datos, con instrucción para el addon', await tarjeta.locator('[data-testid="casas-ultima"]').innerText().then(t => t.includes('actualiza el addon WoWForeverBridge')))

await p.evaluate(({ j, au, sv }) => {
  window.carpetaConcedida = { name: 'SavedVariables', files: { [sv + 'WoWForeverBridge.lua']: j, [sv + 'Auctionator.lua']: au } }
}, { j: diario, au: auction, sv: SV })
await p.getByRole('button', { name: 'Leer Auctionator.lua', exact: true }).click()
await p.waitForFunction(() => window.selectorAbierto === 1)
await p.evaluate(() => window.sondeos.forEach(t => t.fn()))
const resumen = tarjeta.locator('[data-testid="casas-resumen"]')
await resumen.filter({ hasText: '2 ítem(s)' }).waitFor({ timeout: 10000 })
check('resumen: neutral gana en uno y la facción en otro', await resumen.innerText().then(t => t.includes('conviene la neutral en 1, tu facción en 1')))
check('evidencia de la casa detectada', await tarjeta.locator('[data-testid="casas-ultima"]').innerText().then(t => t.includes('neutral') && t.includes('subastador 8661')))
const filas = tarjeta.locator('[data-testid="casas-fila"]')
check('tabla con los dos ítems vistos en ambas casas', await filas.count() === 2)
check('primera fila: mayor diferencia, conviene la neutral', await filas.first().innerText().then(t => t.includes('Vende en la neutral')))
check('segunda fila: conviene la Horda', await filas.nth(1).innerText().then(t => t.includes('Vende en la casa de la Horda')))
check('la comisión se rotula como supuesto', await tarjeta.locator('[data-testid="casas-comision-nota"]').innerText().then(t => t.includes('5 %') && t.includes('15 %') && t.includes('supuesto')))
await p.waitForFunction(() => archivosData.has('casas-agente.json'), null, { timeout: 10000 })
const ag = JSON.parse(await p.evaluate(() => archivosData.get('casas-agente.json')))
check('contexto del agente con veredictos y comisión supuesta', ag.comision.supuesta === true && ag.grupos.PvP.faccion === 'Horde' && ag.grupos.PvP.items[0].veredicto === 'neutral')

// Editar la comisión neutral al 5 %: la lana (2589) pasa a «da casi igual».
await tarjeta.locator('[data-testid="casas-comision-neutral"]').fill('5')
await tarjeta.locator('[data-testid="casas-comision-guardar"]').click()
await resumen.filter({ hasText: 'tu facción en 0' }).waitFor()
check('comisión editada cambia el veredicto', await resumen.innerText().then(t => t.includes('conviene la neutral en 1, tu facción en 0, da casi igual (±5 % de neto) en 1')))
await p.waitForFunction(() => JSON.parse(archivosData.get('casas-agente.json')).comision.neutralBps === 500, null, { timeout: 10000 })
check('el agente recibe la comisión editada', true)
// Un campo vacío no se guarda como 0 %: Aplicar queda desactivado.
await tarjeta.locator('[data-testid="casas-comision-neutral"]').fill('')
check('comisión vacía no se puede aplicar', await tarjeta.locator('[data-testid="casas-comision-guardar"]').isDisabled())
await tarjeta.locator('[data-testid="casas-comision-neutral"]').fill('5')

// Detalle del ítem: bloque «¿Dónde vender este ítem?».
await filas.first().getByRole('button').click()
const dv = p.locator('[data-testid="donde-vender"]')
await dv.waitFor()
check('detalle muestra el veredicto del ítem', await dv.locator('[data-testid="donde-vender-veredicto"]').innerText().then(t => t.includes('Vende en la neutral')))
check('detalle explica el precio de empate', await dv.innerText().then(t => t.includes('tendría que venderse a')))

await cerrar()
await a.terminar('casas')
