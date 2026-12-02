// bridge.js — contrato del diario del addon WoWForeverBridge (addon propio del
// repo, addon/WoWForeverBridge). El addon captura cada escaneo de Auctionator
// en WoWForeverBridge.lua (SavedVariables) con semántica diaria h/l/a; aquí se
// valida como DATOS (parser restringido compartido, nunca eval) y se adapta al
// snapshot crudo que ya consumen planImportacion/commitV2.
//
// El puente es transporte, no exportador verificado: la procedencia sigue
// siendo la guardia de Auctionator sin verificar (confidence unknown). No se
// inventa identidad ni se promociona confianza.
import HunterMarket from '../../standalone/market.js'
import { parsePawnCaptura } from './pawn.js'
import { parsePawnCatalogo } from './item-stats.js'

export const BRIDGE_FILE = 'WoWForeverBridge.lua'
export const BRIDGE_MAX_BYTES = 8 * 1024 * 1024
const MAX_ENTRIES = 62
const MAX_ITEMS_PER_ENTRY = 100000
const MAX_OBS_TOTAL = 250000
const DAY_MAX = 100000
const MAX_SAFE = Number.MAX_SAFE_INTEGER

function fail(msg) { throw new Error(msg) }
function isInt(v) { return Number.isInteger(v) }

// Observación del diario: tabla {d,m,hi,lo,av} (addon ≤1.3) o cadena compacta
// "d,m,hi,lo,av" (formato 2 del addon 1.4.0; av vacío = desconocido).
const OBS_RE = /^(\d{1,6}),(\d{1,16}),(\d{1,16}),(\d{1,16}),(\d{0,16})$/
function obsDe(v) {
  if (typeof v === 'string') {
    const m = OBS_RE.exec(v)
    if (!m) fail('invalid item')
    return { d: Number(m[1]), m: Number(m[2]), hi: Number(m[3]), lo: Number(m[4]), av: m[5] === '' ? null : Number(m[5]) }
  }
  if (!v || typeof v !== 'object') fail('invalid item')
  return v
}

// Bloque `casas` del addon 1.4.0: precios vistos por el propio addon en la casa
// abierta (Horde, Alliance o Neutral). Cada ítem es "m,lo,hi,av,n".
const CASAS = ['Horde', 'Alliance', 'Neutral']
const CASA_RE = /^(\d{1,16}),(\d{1,16}),(\d{1,16}),(\d{1,16}),(\d{1,6})$/
const MAX_CASAS_DIAS = 62, MAX_SLOTS_DIA = 12, MAX_CASAS_OBS = 250000
const CLAVES_PROHIBIDAS = new Set(['__proto__', 'constructor', 'prototype'])
function textoCorto(v, max = 60) { return typeof v === 'string' && v.length >= 1 && v.length <= max && !/[\u0000-\u001f\u007f]/.test(v) }
export function grupoValido(g) { return textoCorto(g) && !CLAVES_PROHIBIDAS.has(g) }

export function parseCasas(c) {
  if (c == null) return null
  if (typeof c !== 'object' || c.v !== 1 || !c.dias || typeof c.dias !== 'object') fail('invalid houses block')
  const diasK = Object.keys(c.dias)
  if (diasK.length > MAX_CASAS_DIAS) fail('too many house days')
  // Un registro malo (casa, día o precio) se omite y se cuenta en `descartados`:
  // no tumba el resto del bloque. Solo la forma del bloque y su tamaño lo rechazan.
  const dias = []
  let total = 0, descartados = 0
  for (const dk of diasK) {
    const day = Number(dk)
    const slots = c.dias[dk]
    if (!isInt(day) || day < 0 || day > DAY_MAX || !slots || typeof slots !== 'object') { descartados++; continue }
    const delDia = []
    for (const k of Object.keys(slots)) {
      const s = slots[k]
      const valido = s && typeof s === 'object' && grupoValido(s.grupo) && CASAS.includes(s.casa) && k === `${s.grupo}|${s.casa}` &&
        isInt(s.at) && s.at > 0 && (s.fj == null || s.fj === 'Horde' || s.fj === 'Alliance') && s.items && typeof s.items === 'object'
      if (!valido) { descartados++; continue }
      const keys = Object.keys(s.items)
      total += keys.length
      if (total > MAX_CASAS_OBS) fail('too many house observations')
      const items = Object.create(null)
      for (const key of keys) {
        const m = /^[1-9]\d{0,8}$/.test(key) && typeof s.items[key] === 'string' ? CASA_RE.exec(s.items[key]) : null
        const o = m && { m: Number(m[1]), lo: Number(m[2]), hi: Number(m[3]), av: Number(m[4]), n: Number(m[5]) }
        if (!o || o.m <= 0 || o.lo <= 0 || o.lo > o.hi || o.n < 1 || ![o.m, o.lo, o.hi, o.av].every(Number.isSafeInteger)) { descartados++; continue }
        items[key] = o
      }
      delDia.push({ day, grupo: s.grupo, casa: s.casa, fj: s.fj ?? null, at: s.at, completo: s.c === 1, items })
    }
    // Muchas casas el mismo día (alts en varios reinos): se quedan las más recientes.
    delDia.sort((a, b) => b.at - a.at)
    descartados += Math.max(0, delDia.length - MAX_SLOTS_DIA)
    dias.push(...delDia.slice(0, MAX_SLOTS_DIA))
  }
  dias.sort((a, b) => a.day - b.day || a.at - b.at)
  let ultima = null
  const u = c.ultima
  if (u && typeof u === 'object' && isInt(u.at) && u.at > 0) {
    ultima = {
      casa: CASAS.includes(u.casa) ? u.casa : null,
      metodo: textoCorto(u.metodo, 40) ? u.metodo : null,
      npc: isInt(u.npc) && u.npc > 0 ? u.npc : null,
      grupo: grupoValido(u.grupo) ? u.grupo : null,
      fj: u.fj === 'Horde' || u.fj === 'Alliance' ? u.fj : null,
      at: u.at,
    }
  }
  return { dias, ultima, descartados }
}

// parseBridge(bytes) -> { version, retentionDays, entries:[{day, at, realm, items}] }
// entries ordenadas por día de reloj ascendente. Lanza mensajes genéricos.
export function parseBridge(bytes) {
  if (!(bytes instanceof Uint8Array) || !bytes.length || bytes.length > BRIDGE_MAX_BYTES) fail('invalid input size')
  const db = HunterMarket.parseSavedVariables(bytes, 'WoWForeverBridgeDB')
  if (!db || db.version !== 1) fail('unsupported bridge version')
  if (!db.entries || typeof db.entries !== 'object') fail('missing entries')
  const days = Object.keys(db.entries)
  if (days.length > MAX_ENTRIES) fail('too many entries')
  let total = 0
  const entries = []
  for (const dk of days) {
    const day = Number(dk)
    const e = db.entries[dk]
    if (!isInt(day) || day < 0 || day > DAY_MAX) fail('invalid entry day')
    if (!e || typeof e !== 'object') fail('invalid entry')
    if (!isInt(e.at) || e.at <= 0) fail('invalid entry timestamp')
    if (typeof e.realm !== 'string' || !e.realm || e.realm.length > 200) fail('invalid entry realm')
    if (!e.items || typeof e.items !== 'object') fail('invalid entry items')
    const keys = Object.keys(e.items)
    if (keys.length > MAX_ITEMS_PER_ENTRY) fail('too many items')
    total += keys.length
    if (total > MAX_OBS_TOTAL) fail('too many observations')
    const items = Object.create(null)
    for (const k of keys) {
      if (!k || k.length > 200 || k === '__proto__' || k === 'constructor' || k === 'prototype') fail('invalid item key')
      const it = obsDe(e.items[k])
      if (!isInt(it.d) || it.d < 0 || it.d > DAY_MAX) fail('invalid item day')
      for (const f of ['m', 'hi', 'lo']) {
        if (!isInt(it[f]) || it[f] <= 0 || it[f] > MAX_SAFE) fail('invalid item price')
      }
      if (it.lo > it.hi) fail('invalid item price range')
      if (it.av != null && (!isInt(it.av) || it.av < 0 || it.av > MAX_SAFE)) fail('invalid item quantity')
      items[k] = { d: it.d, m: it.m, hi: it.hi, lo: it.lo, av: it.av == null ? null : it.av }
    }
    entries.push({ day, at: e.at, realm: e.realm, items })
  }
  entries.sort((a, b) => a.day - b.day || a.at - b.at)
  const retentionDays = isInt(db.retentionDays) && db.retentionDays >= 1 && db.retentionDays <= 60 ? db.retentionDays : 14
  // Bloque del personaje (Personaje.lua): último export SimC válido y último
  // intento fallido. Se acota aquí; el sync decide qué guardar.
  const PERSONAGEM_MAX = 512 * 1024
  let personagem = null
  const pj = db.personagem
  if (pj && typeof pj === 'object' && typeof pj.simc === 'string' && pj.simc.length > 0 && pj.simc.length <= PERSONAGEM_MAX) {
    personagem = {
      simc: pj.simc,
      capturado: isInt(pj.capturado) && pj.capturado > 0 ? pj.capturado : null,
      origem: 'addon',
    }
  }
  let personagemErro = null
  const pe = db.personagemErro
  if (pe && typeof pe === 'object' && typeof pe.erro === 'string' && pe.erro.length > 0 && pe.erro.length <= 4096) {
    personagemErro = {
      erro: pe.erro,
      capturado: isInt(pe.capturado) && pe.capturado > 0 ? pe.capturado : null,
    }
  }
  // Bloque Pawn (Pawn.lua del addon): escala activa, pesos por stat y valor del
  // equipo puesto. Se normaliza con el parser puro; entrada inválida -> null.
  const pawn = parsePawnCaptura(db.pawn)
  let pawnErro = null
  const pwe = db.pawnErro
  if (pwe && typeof pwe === 'object' && typeof pwe.erro === 'string' && pwe.erro.length > 0 && pwe.erro.length <= 4096) {
    pawnErro = {
      erro: pwe.erro,
      capturado: isInt(pwe.capturado) && pwe.capturado > 0 ? pwe.capturado : null,
    }
  }
  // Catálogo de stats por ítem (Pawn.lua del addon cosecha C_Item.GetItemStats
  // para los ids del snapshot). Sin bloque -> null: la vista lo dirá, no lo finge.
  const pawnCatalogo = parsePawnCatalogo(db.pawnCatalogo)
  // Precios por casa (addon 1.4.0). Un bloque corrupto no tumba el diario.
  let casas = null, casasErro = null
  try { casas = parseCasas(db.casas) } catch (e) { casas = null; casasErro = String(e?.message || e).slice(0, 120) }
  return { version: 1, retentionDays, entries, personagem, personagemErro, pawn, pawnErro, pawnCatalogo, casas, casasErro }
}

// bridgeToSnapshot(journal) -> snapshot crudo schemaVersion 1 (mismo formato
// que parseAuctionator). Una fila de histórico por día observado e ítem; la
// entrada de reloj más reciente manda en m/observedDay y reemplaza filas del
// mismo día (mergeRows del histórico hace lo mismo aguas abajo).
export function bridgeToSnapshot(journal, { now = new Date() } = {}) {
  const realms = new Map()
  for (const e of journal.entries) {
    let r = realms.get(e.realm)
    if (!r) { r = { name: e.realm, items: new Map() }; realms.set(e.realm, r) }
    for (const k of Object.keys(e.items)) {
      const it = e.items[k]
      let cur = r.items.get(k)
      if (!cur) {
        cur = { sourceKey: k, itemId: /^\d+$/.test(k) ? Number(k) : null, unitPriceCopper: it.m, observedDay: it.d, history: [] }
        r.items.set(k, cur)
      }
      if (it.d >= cur.observedDay) { cur.unitPriceCopper = it.m; cur.observedDay = it.d }
      const row = { day: it.d, low: it.lo, high: it.hi, available: it.av }
      const ix = cur.history.findIndex(h => h.day === row.day)
      if (ix >= 0) cur.history[ix] = row
      else cur.history.push(row)
    }
  }
  const out = { schemaVersion: 1, importedAt: now.toISOString(), sourceVersion: 8, realms: [], warnings: [] }
  for (const r of realms.values()) {
    const items = [...r.items.values()]
    for (const it of items) it.history.sort((a, b) => a.day - b.day)
    out.realms.push({ name: r.name, items })
  }
  return out
}
