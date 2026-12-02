// Precios por casa de subastas (addon WoWForeverBridge 1.4.0): el diario en
// formato compacto, el bloque `casas`, su historial durable y la comparación
// facción/neutral con la comisión supuesta y editable.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { parseBridge, parseCasas } from '../desktop/src/bridge.js'
import {
  fusionarCasas, compararCasas, compararItem, veredicto, resumenCasa, normalizarComision,
  validCasasStore, podarCasas, storeVacio, contextoAgenteCasas, createCasasStore, grupoPorDefecto, diaDe,
  COMISION_SUPUESTA,
} from '../desktop/src/casas.js'

const enc = s => new TextEncoder().encode(s)
const q = JSON.stringify

// Diario formato 2 con bloque casas, como lo escribiría el SavedVariables.
function luaDiario({ entries = {}, casas = null } = {}) {
  const ents = Object.entries(entries).map(([day, e]) =>
    `[${day}]={day=${day},at=${e.at},realm=${q(e.realm)},items={${Object.entries(e.items).map(([k, v]) => `[${q(k)}]=${q(v)}`).join(',')}}}`).join(',')
  let cs = ''
  if (casas) {
    const dias = Object.entries(casas.dias).map(([day, slots]) =>
      `[${day}]={${Object.entries(slots).map(([k, s]) =>
        `[${q(k)}]={grupo=${q(s.grupo)},casa=${q(s.casa)},at=${s.at}${s.fj ? `,fj=${q(s.fj)}` : ''}${s.c ? ',c=1' : ''},items={${Object.entries(s.items).map(([ik, iv]) => `[${q(ik)}]=${q(iv)}`).join(',')}}}`).join(',')}}`).join(',')
    const u = casas.ultima ? `,ultima={casa=${q(casas.ultima.casa)},metodo=${q(casas.ultima.metodo)},npc=${casas.ultima.npc},grupo=${q(casas.ultima.grupo)},fj=${q(casas.ultima.fj)},at=${casas.ultima.at}}` : ''
    cs = `,casas={v=1,dias={${dias}}${u}}`
  }
  return `WoWForeverBridgeDB={version=1,formato=2,retentionDays=14,entries={${ents}}${cs}}`
}

const slot = (grupo, casa, at, items, extra = {}) => ({ grupo, casa, at, fj: 'Horde', items, ...extra })

test('parseBridge: lee observaciones compactas "d,m,hi,lo,av" junto a las de tabla', () => {
  const p = parseBridge(enc(luaDiario({ entries: { 2525: { at: 1765000000, realm: 'PvP Horde', items: { '2589': '2525,140,160,120,7', '2592': '2524,20,20,20,' } } } })))
  assert.deepEqual(p.entries[0].items['2589'], { d: 2525, m: 140, hi: 160, lo: 120, av: 7 })
  assert.equal(p.entries[0].items['2592'].av, null)
  assert.equal(p.casas, null)
  assert.throws(() => parseBridge(enc(luaDiario({ entries: { 2525: { at: 1, realm: 'PvP Horde', items: { '2589': '2525,140,160' } } } }))), /invalid item/)
  assert.throws(() => parseBridge(enc(luaDiario({ entries: { 2525: { at: 1, realm: 'PvP Horde', items: { '2589': '2525,140,100,120,1' } } } }))), /range/)
})

test('parseBridge: bloque casas con dos casas el mismo día y evidencia de la última casa', () => {
  const p = parseBridge(enc(luaDiario({
    casas: {
      dias: { 2525: {
        'PvP|Neutral': slot('PvP', 'Neutral', 1765000100, { 4306: '90,80,100,35,3' }, { c: 1 }),
        'PvP|Horde': slot('PvP', 'Horde', 1765000200, { 4306: '70,70,70,50,1' }),
      } },
      ultima: { casa: 'Neutral', metodo: 'id+faccion', npc: 8661, grupo: 'PvP', fj: 'Horde', at: 1765000100 },
    },
  })))
  assert.equal(p.casas.dias.length, 2)
  const n = p.casas.dias.find(d => d.casa === 'Neutral')
  assert.deepEqual(n.items['4306'], { m: 90, lo: 80, hi: 100, av: 35, n: 3 })
  assert.equal(n.completo, true)
  assert.equal(p.casas.dias.find(d => d.casa === 'Horde').completo, false)
  assert.equal(p.casas.ultima.npc, 8661)
  assert.equal(p.casas.ultima.casa, 'Neutral')
})

test('parseCasas: omite registros inválidos sin tumbar el bloque y los cuenta', () => {
  const base = () => ({ v: 1, dias: { 2525: { 'PvP|Neutral': { grupo: 'PvP', casa: 'Neutral', at: 5, items: { 4306: '1,1,1,0,1', 2589: '2,2,2,0,1' } } } } })
  const ok = parseCasas(base())
  assert.equal(ok.dias.length, 1); assert.equal(ok.descartados, 0)
  const con = f => { const c = base(); f(c.dias[2525]['PvP|Neutral'], c); return parseCasas(c) }
  // Casa, clave, facción o grupo inválidos: se omite esa casa del día.
  for (const f of [s => { s.casa = 'Goblin' }, (s, c) => { c.dias[2525] = { 'PvP|Horde': s } }, s => { s.fj = 'Goblin' }, s => { s.at = 0 }]) {
    const r = con(f)
    assert.equal(r.dias.length, 0); assert.equal(r.descartados, 1)
  }
  // Un precio malo: se omite solo ese ítem.
  for (const v of ['2,3,1,0,1', '1,1,1,0,0', '1.5e+14,1,1,0,1']) {
    const r = con(s => { s.items[4306] = v })
    assert.deepEqual(Object.keys(r.dias[0].items), ['2589']); assert.equal(r.descartados, 1)
  }
  assert.deepEqual(Object.keys(con(s => { s.items['gr:1:x'] = '1,1,1,0,1' }).dias[0].items).sort(), ['2589', '4306'].sort())
  // Un grupo «__proto__» nunca llega al historial.
  const proto = { v: 1, dias: { 2525: { ['__proto__|Neutral']: { grupo: '__proto__', casa: 'Neutral', at: 5, items: { 4306: '1,1,1,0,1' } } } } }
  assert.equal(parseCasas(JSON.parse(JSON.stringify(proto))).dias.length, 0)
  assert.throws(() => parseCasas({ v: 2, dias: {} }))
  assert.equal(parseCasas(undefined), null)
  // En parseBridge un bloque con un registro malo conserva el resto y el diario.
  const p = parseBridge(enc(luaDiario({ entries: { 2525: { at: 1765000000, realm: 'PvP Horde', items: { '2589': '2525,1,1,1,1' } } },
    casas: { dias: { 2525: { 'PvP|Neutral': slot('PvP', 'Goblin', 1, { 1: '1,1,1,1,1' }), 'PvP|Horde': slot('PvP', 'Horde', 2, { 4306: '1,1,1,1,1' }) } } } })))
  assert.equal(p.casas.dias.length, 1); assert.equal(p.casas.descartados, 1); assert.equal(p.casasErro, null)
  assert.equal(p.entries.length, 1)
})

test('parseCasas: con más de 12 casas en un día conserva las más recientes', () => {
  const slots = {}
  for (let i = 0; i < 15; i++) slots[`R${i}|Horde`] = { grupo: `R${i}`, casa: 'Horde', at: 100 + i, items: { 4306: '1,1,1,0,1' } }
  const r = parseCasas({ v: 1, dias: { 2525: slots } })
  assert.equal(r.dias.length, 12); assert.equal(r.descartados, 3)
  assert.ok(r.dias.every(d => d.at >= 103), 'se descartan las tres más antiguas')
})

test('parseBridge: un bloque casas rechazado se informa en casasErro (no parece un addon viejo)', () => {
  const dias = {}
  for (let d = 2400; d < 2470; d++) dias[d] = { 'PvP|Horde': slot('PvP', 'Horde', 1, { 4306: '1,1,1,1,1' }) }
  const p = parseBridge(enc(luaDiario({ entries: { 2525: { at: 1765000000, realm: 'PvP Horde', items: { '2589': '2525,1,1,1,1' } } }, casas: { dias } })))
  assert.equal(p.casas, null); assert.match(p.casasErro, /too many house days/)
  assert.equal(p.entries.length, 1)
  assert.equal(parseBridge(enc(luaDiario({ entries: { 2525: { at: 1765000000, realm: 'PvP Horde', items: { '2589': '2525,1,1,1,1' } } } }))).casasErro, null)
})

const addon = (...dias) => ({ dias, ultima: null })
const dia = (day, casa, items, extra = {}) => ({ day, grupo: 'PvP', casa, fj: 'Horde', at: 1765000000 + day, completo: false, items, ...extra })
const o = (m, av = 10, lo = m, hi = m, n = 1) => ({ m, lo, hi, av, n })

test('fusionarCasas: acumula días, reemplaza el mismo día y conserva la facción del personaje', () => {
  let { store, cambios } = fusionarCasas(null, addon(dia(2520, 'Neutral', { 4306: o(100) }), dia(2520, 'Horde', { 4306: o(80) })), { hoy: 2525 })
  assert.equal(cambios, 2)
  assert.ok(validCasasStore(store))
  assert.equal(store.grupos.PvP.fj, 'Horde')
  ;({ store, cambios } = fusionarCasas(store, addon(dia(2520, 'Neutral', { 4306: o(95, 12, 90, 100, 2) }), dia(2521, 'Neutral', { 4306: o(110) })), { hoy: 2525 }))
  assert.equal(cambios, 2)
  assert.deepEqual(store.grupos.PvP.casas.Neutral.items['4306'], [[2520, 95, 90, 100, 12, 2], [2521, 110, 110, 110, 10, 1]])
  ;({ cambios } = fusionarCasas(store, addon(dia(2521, 'Neutral', { 4306: o(110) })), { hoy: 2525 }))
  assert.equal(cambios, 0, 'mismo agregado: sin cambios')
  const { store: s3 } = fusionarCasas(store, addon(dia(2522, 'Neutral', {}, { completo: true })), { hoy: 2525 })
  assert.deepEqual(s3.grupos.PvP.casas.Neutral.completos, [2522])
})

test('podarCasas: ventana de días y nunca deja filas vacías', () => {
  const { store } = fusionarCasas(null, addon(dia(2400, 'Neutral', { 1: o(5) }), dia(2500, 'Neutral', { 1: o(6), 2: o(7) })), { hoy: 2525, dias: 45 })
  assert.deepEqual(store.grupos.PvP.casas.Neutral.items['1'], [[2500, 6, 6, 6, 10, 1]])
  podarCasas(store, 2560, 45)
  assert.equal(Object.keys(store.grupos.PvP.casas.Neutral.items).length, 0)
})

test('resumenCasa: mediana del mínimo diario dentro de la ventana', () => {
  const rows = [[2510, 999, 999, 999, 1, 1], [2519, 100, 90, 110, 20, 2], [2520, 120, 120, 120, 30, 1], [2521, 80, 70, 80, 10, 4]]
  const r = resumenCasa(rows, 2521, 7)
  assert.equal(r.dias, 3)
  assert.equal(r.mediana, 100)
  assert.equal(r.ultimo, 80)
  assert.equal(r.minimo, 70)
  assert.equal(r.oferta, 20)
  assert.equal(r.vecesVisto, 7)
  assert.equal(resumenCasa(rows, 2530, 7), null)
})

test('veredicto: descuenta la comisión supuesta (5 % facción, 15 % neutral) y explica el empate', () => {
  const f = { dias: 3, ultimoDia: 2521, mediana: 100, ultimo: 100 }
  const nCara = { dias: 3, ultimoDia: 2521, mediana: 130, ultimo: 130 }
  const v = veredicto(f, nCara, null, { hoy: 2521 })
  assert.equal(v.netoF, 95)
  assert.equal(v.netoN, 110)
  assert.equal(v.tipo, 'neutral')
  assert.equal(v.firme, true)
  assert.equal(v.empateNeutral, 112, 'la neutral necesita ≥112 para igualar 95 netos con 15 %')
  assert.equal(v.comision.supuesta, true)
  // 5 % más cara en bruto no compensa la comisión neutral (89 netos contra 95).
  assert.equal(veredicto(f, { ...nCara, mediana: 105 }, null, { hoy: 2521 }).tipo, 'faccion')
  // Dentro del 5 %: parecido.
  assert.equal(veredicto(f, { ...nCara, mediana: 113 }, null, { hoy: 2521 }).tipo, 'parecido')
  // Comisión editada a 5 %/5 %: ahora conviene la neutral aunque sea solo 10 % más cara.
  assert.equal(veredicto(f, { ...nCara, mediana: 110 }, { faccionBps: 500, neutralBps: 500 }, { hoy: 2521 }).tipo, 'neutral')
  // Pocos días o días lejanos: indicio, no firme.
  assert.equal(veredicto({ ...f, dias: 1 }, nCara, null, { hoy: 2521 }).firme, false)
  assert.equal(veredicto(f, { ...nCara, ultimoDia: 2515 }, null, { hoy: 2521 }).firme, false)
})

test('veredicto: una sola casa distingue «sin ofertas» (escaneo completo) de «falta dato»', () => {
  const f = { dias: 2, ultimoDia: 2521, mediana: 100 }
  assert.equal(veredicto(f, null, null, { hoy: 2521 }).tipo, 'falta-neutral')
  assert.equal(veredicto(f, null, null, { hoy: 2521, completosNeutral: [2520] }).tipo, 'sin-ofertas-neutral')
  assert.equal(veredicto(f, null, null, { hoy: 2521, completosNeutral: [2500] }).tipo, 'falta-neutral', 'escaneo viejo no cuenta')
  assert.equal(veredicto(f, null, null, { hoy: 2521, completosNeutral: [2516] }).tipo, 'falta-neutral', 'escaneo anterior a verlo en tu facción no cuenta')
  assert.equal(veredicto(null, { ...f, ultimoDia: 2519 }, null, { hoy: 2521, completosFaccion: [2516] }).tipo, 'falta-faccion', 'lo mismo del lado de tu facción')
  assert.equal(veredicto(null, f, null, { hoy: 2521, completosFaccion: [2521] }).tipo, 'sin-ofertas-faccion')
  assert.equal(veredicto(null, null, null, { hoy: 2521 }).tipo, 'sin-datos')
})

test('normalizarComision: valores fuera de rango vuelven al supuesto', () => {
  assert.deepEqual(normalizarComision(null), { ...COMISION_SUPUESTA, supuesta: true })
  assert.equal(normalizarComision({ faccionBps: -1, neutralBps: 1000 }).faccionBps, 500)
  assert.equal(normalizarComision({ faccionBps: 300, neutralBps: 99999 }).neutralBps, 1500)
  assert.equal(normalizarComision({ faccionBps: 300, neutralBps: 1000 }).faccionBps, 300)
})

test('compararCasas: tu facción frente a la neutral, ítems con ambas casas primero', () => {
  const { store } = fusionarCasas(null, addon(
    dia(2520, 'Horde', { 4306: o(100), 2589: o(50), 14047: o(40) }),
    dia(2521, 'Horde', { 4306: o(100) }),
    dia(2520, 'Neutral', { 4306: o(150), 2589: o(52) }),
    dia(2521, 'Neutral', { 4306: o(140), 8831: o(500) }),
    dia(2520, 'Alliance', { 4306: o(1) }),
  ), { hoy: 2521 })
  const r = compararCasas(store, { hoy: 2521 })
  assert.equal(r.grupo, 'PvP')
  assert.equal(r.faccion, 'Horde')
  assert.deepEqual(r.resumen, { ambas: 2, neutral: 1, faccion: 1, parecido: 0 })
  assert.equal(r.filas[0].sourceKey, '4306', 'mayor diferencia de neto entre las de ambas casas')
  assert.equal(r.filas[0].veredicto.tipo, 'neutral')
  assert.equal(r.filas[1].sourceKey, '2589')
  assert.equal(r.filas[1].veredicto.tipo, 'faccion')
  assert.ok(r.filas.slice(2).every(f => !(f.faccion && f.neutral)))
  assert.ok(!r.filas.some(f => f.faccion?.mediana === 1), 'la casa de la otra facción no se usa')
  assert.equal(compararItem(store, 8831, { hoy: 2521 }).fila.veredicto.tipo, 'falta-faccion')
  assert.equal(compararItem(store, 999, { hoy: 2521 }).fila, null)
  assert.equal(grupoPorDefecto(store), 'PvP')
  assert.deepEqual(compararCasas(storeVacio(), { hoy: 2521 }).filas, [])
})

test('contextoAgenteCasas: resumen sin nombres de personaje y comisión rotulada', () => {
  const { store } = fusionarCasas(null, { ...addon(dia(2521, 'Horde', { 4306: o(100) }), dia(2521, 'Neutral', { 4306: o(140) })),
    ultima: { casa: 'Neutral', metodo: 'id', npc: 8661, grupo: 'PvP', fj: 'Horde', at: 1 } }, { hoy: 2521 })
  const c = contextoAgenteCasas(store, { hoy: 2521 })
  assert.equal(c.comision.supuesta, true)
  assert.equal(c.grupos.PvP.faccion, 'Horde')
  assert.equal(c.grupos.PvP.items[0].veredicto, 'neutral')
  assert.equal(c.grupos.PvP.items[0].precioEmpateNeutral, 112)
  assert.equal(c.ultimaCasa.npc, 8661)
  assert.ok(!/Grizaceo|playerName|owner/.test(JSON.stringify(c)))
})

test('diaDe: mismo día de juego que el addon (2020-01-01 UTC)', () => {
  assert.equal(diaDe(Date.UTC(2020, 0, 1)), 0)
  assert.equal(diaDe(Date.UTC(2026, 11, 1, 12)), Math.floor((Date.UTC(2026, 11, 1, 12) - Date.UTC(2020, 0, 1)) / 86400000))
})

function ctxFalso() {
  const storage = new Map(), files = new Map()
  return {
    storage: { get: async k => (storage.has(k) ? structuredClone(storage.get(k)) : undefined), set: async (k, v) => { storage.set(k, structuredClone(v)) } },
    files: {
      readText: async (_, p) => (files.has(p) ? { ok: true, text: files.get(p) } : { ok: false }),
      writeText: async (_, p, t) => { files.set(p, t); return { ok: true } },
    },
    _files: files,
  }
}

test('createCasasStore: guarda en A/B con revisión y rechaza un índice huérfano', async () => {
  const ctx = ctxFalso()
  const st = createCasasStore(ctx)
  assert.equal(await st.read(), null)
  const { store } = fusionarCasas(null, addon(dia(2521, 'Neutral', { 4306: o(140) })), { hoy: 2521 })
  await st.save(store)
  await st.save(store)
  assert.deepEqual([...ctx._files.keys()].sort(), ['casas-a.json', 'casas-b.json'])
  st.reset()
  assert.deepEqual((await st.read()).grupos.PvP.casas.Neutral.items['4306'][0], [2521, 140, 140, 140, 10, 1])
  const huerfano = ctxFalso()
  huerfano._files.set('casas-a.json', '{}')
  await assert.rejects(() => createCasasStore(huerfano).read(), /índice ausente/)
})

test('compararCasas: sin facción anotada usa la de la última casa o la única con datos', () => {
  const items = { 4306: [[2520, 100, 100, 100, 5, 1], [2521, 100, 100, 100, 5, 1]] }
  const base = () => ({ v: 1, grupos: { PvP: { fj: null, at: 0, casas: { Alliance: { completos: [], items }, Neutral: { completos: [], items: { 4306: [[2521, 150, 150, 150, 2, 1]] } } } } }, ultima: null })
  assert.equal(compararCasas(base(), { hoy: 2521 }).faccion, 'Alliance', 'única casa de facción con datos')
  const conUltima = { ...base(), ultima: { casa: 'Neutral', metodo: 'id+faccion', npc: 8661, grupo: 'PvP', fj: 'Horde', at: 9 } }
  assert.equal(compararCasas(conUltima, { hoy: 2521 }).faccion, 'Horde', 'la facción de la última casa abierta manda')
  assert.equal(validCasasStore({ v: 1, grupos: JSON.parse('{"__proto__":{"fj":null,"at":0,"casas":{}}}'), ultima: null }), false)
})
