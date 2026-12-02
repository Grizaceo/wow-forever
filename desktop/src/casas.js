// casas.js — precios por casa de subastas (tu facción frente a la neutral).
//
// El addon WoWForeverBridge 1.4.0 identifica la casa abierta por el subastador
// y anota aparte lo que esa casa muestra. Auctionator, en cambio, guarda las dos
// mezcladas bajo una sola clave ("PvP Horde"). Este módulo:
//   - fusiona los días del addon en un historial durable propio (casas-{a,b}.json);
//   - compara, ítem por ítem, la casa de tu facción con la neutral descontando
//     la comisión de cada una;
//   - escribe casas-agente.json para `consultar.py casas`.
//
// Comisión: el juego no la expone por API. Por decisión del usuario se usa un
// SUPUESTO editable (5 % facción, 15 % neutral, los valores de Classic) y la
// interfaz lo rotula como tal. Puro salvo createCasasStore/exportarCasasAgente.

export const CASAS = ['Horde', 'Alliance', 'Neutral']
export const COMISION_SUPUESTA = Object.freeze({ faccionBps: 500, neutralBps: 1500 })
export const CLAVE_COMISION = 'casas-comision'
export const ARCHIVO_AGENTE_CASAS = 'casas-agente.json'
export const DIAS_HISTORIAL = 45
export const VENTANA_DIAS = 7
export const UMBRAL_PARECIDO = 0.05
const MAX_BYTES = 3500 * 1024
const MAX_GRUPOS = 20

const isInt = (v, min = 0, max = Number.MAX_SAFE_INTEGER) => Number.isSafeInteger(v) && v >= min && v <= max
const isObj = v => v !== null && typeof v === 'object' && !Array.isArray(v)
const texto = (v, max = 60) => typeof v === 'string' && v.length >= 1 && v.length <= max && !/[\u0000-\u001f\u007f]/.test(v)

const PROHIBIDAS = new Set(['__proto__', 'constructor', 'prototype'])

export function storeVacio() { return { v: 1, grupos: {}, ultima: null } }

// Fila del historial: [día, m, lo, hi, av, n] con días estrictamente crecientes.
export function validCasasStore(s) {
  if (!isObj(s) || s.v !== 1 || !isObj(s.grupos)) return false
  const ks = Object.keys(s)
  if (!ks.every(k => ['v', 'grupos', 'ultima'].includes(k))) return false
  if (s.ultima !== null && s.ultima !== undefined && !isObj(s.ultima)) return false
  const gs = Object.keys(s.grupos)
  if (gs.length > MAX_GRUPOS) return false
  let total = 0
  for (const g of gs) {
    const grupo = s.grupos[g]
    if (!texto(g) || PROHIBIDAS.has(g) || !isObj(grupo) || !isObj(grupo.casas)) return false
    if (grupo.fj != null && grupo.fj !== 'Horde' && grupo.fj !== 'Alliance') return false
    for (const casa of Object.keys(grupo.casas)) {
      const c = grupo.casas[casa]
      if (!CASAS.includes(casa) || !isObj(c) || !isObj(c.items) || !Array.isArray(c.completos)) return false
      if (!c.completos.every(d => isInt(d, 0, 100000))) return false
      for (const key of Object.keys(c.items)) {
        if (!/^[1-9]\d{0,8}$/.test(key)) return false
        const rows = c.items[key]
        if (!Array.isArray(rows) || rows.length > 400) return false
        total += rows.length
        if (total > 600000) return false
        let prev = -1
        for (const r of rows) {
          if (!Array.isArray(r) || r.length !== 6) return false
          const [d, m, lo, hi, av, n] = r
          if (!isInt(d, 0, 100000) || d <= prev || !isInt(m, 1) || !isInt(lo, 1) || !isInt(hi, lo) || !isInt(av) || !isInt(n, 1)) return false
          prev = d
        }
      }
    }
  }
  return true
}

// Día de juego del addon: días desde 2020-01-01 UTC (Logic.dayOf del puente).
export function diaDe(ms = Date.now()) { return Math.floor((ms - Date.UTC(2020, 0, 1)) / 86400000) }

// Fusiona los días del addon (parseCasas) en el historial. El día del addon es
// el agregado completo de ese día en esa casa: reemplaza la fila del mismo día.
// Devuelve { store, cambios }.
export function fusionarCasas(store, casasAddon, { hoy = null, dias = DIAS_HISTORIAL } = {}) {
  const out = validCasasStore(store) ? structuredClone(store) : storeVacio()
  if (!casasAddon || !Array.isArray(casasAddon.dias)) return { store: out, cambios: 0 }
  let cambios = 0
  for (const slot of casasAddon.dias) {
    if (!texto(slot.grupo) || PROHIBIDAS.has(slot.grupo)) continue
    let g = Object.hasOwn(out.grupos, slot.grupo) ? out.grupos[slot.grupo] : null
    if (!g) {
      if (Object.keys(out.grupos).length >= MAX_GRUPOS) continue
      g = out.grupos[slot.grupo] = { fj: null, at: 0, casas: {} }
    }
    if (slot.fj && slot.at >= (g.at || 0)) { g.fj = slot.fj; g.at = slot.at }
    const c = g.casas[slot.casa] || (g.casas[slot.casa] = { completos: [], items: {} })
    if (slot.completo && !c.completos.includes(slot.day)) { c.completos.push(slot.day); c.completos.sort((a, b) => a - b) }
    for (const key of Object.keys(slot.items)) {
      const o = slot.items[key]
      const fila = [slot.day, o.m, o.lo, o.hi, o.av, o.n]
      const rows = c.items[key] || (c.items[key] = [])
      const ix = rows.findIndex(r => r[0] === slot.day)
      if (ix >= 0) {
        if (rows[ix].join() !== fila.join()) { rows[ix] = fila; cambios++ }
      } else {
        rows.push(fila); rows.sort((a, b) => a[0] - b[0]); cambios++
      }
    }
  }
  if (casasAddon.ultima && (!out.ultima || casasAddon.ultima.at >= out.ultima.at)) out.ultima = { ...casasAddon.ultima }
  podarCasas(out, hoy ?? ultimoDia(out), dias)
  return { store: out, cambios }
}

function ultimoDia(store) {
  let max = 0
  for (const g of Object.values(store.grupos)) for (const c of Object.values(g.casas)) for (const rows of Object.values(c.items)) {
    if (rows.length && rows[rows.length - 1][0] > max) max = rows[rows.length - 1][0]
  }
  return max
}

// Ventana de días y tope de tamaño del archivo (quita días viejos completos).
export function podarCasas(store, hoy, dias = DIAS_HISTORIAL) {
  let desde = hoy - dias
  const cortar = () => {
    for (const g of Object.values(store.grupos)) for (const c of Object.values(g.casas)) {
      c.completos = c.completos.filter(d => d > desde)
      for (const key of Object.keys(c.items)) {
        const rows = c.items[key].filter(r => r[0] > desde)
        if (rows.length) c.items[key] = rows
        else delete c.items[key]
      }
    }
  }
  cortar()
  while (new TextEncoder().encode(JSON.stringify(store)).length > MAX_BYTES && desde < hoy) {
    desde++
    cortar()
  }
  return desde
}

function mediana(xs) {
  if (!xs.length) return null
  const s = [...xs].sort((a, b) => a - b)
  const h = s.length >> 1
  return s.length % 2 ? s[h] : Math.round((s[h - 1] + s[h]) / 2)
}

// Resumen de una casa para un ítem dentro de la ventana [hoy-ventana+1, hoy].
export function resumenCasa(rows, hoy, ventana = VENTANA_DIAS) {
  const en = (rows || []).filter(r => r[0] > hoy - ventana && r[0] <= hoy)
  if (!en.length) return null
  const ult = en[en.length - 1]
  return {
    dias: en.length,
    ultimoDia: ult[0],
    ultimo: ult[1],
    mediana: mediana(en.map(r => r[1])),
    minimo: Math.min(...en.map(r => r[2])),
    oferta: mediana(en.map(r => r[4])),
    vecesVisto: en.reduce((n, r) => n + r[5], 0),
  }
}

export function normalizarComision(c) {
  const ok = v => isInt(v, 0, 9900)
  return {
    faccionBps: ok(c?.faccionBps) ? c.faccionBps : COMISION_SUPUESTA.faccionBps,
    neutralBps: ok(c?.neutralBps) ? c.neutralBps : COMISION_SUPUESTA.neutralBps,
    supuesta: !(c && c.verificada === true),
  }
}

const neto = (precio, bps) => Math.floor(precio * (10000 - bps) / 10000)

// Veredicto de un ítem. faccion/neutral: resumenCasa o null.
export function veredicto(faccion, neutral, comision, { completosNeutral = [], completosFaccion = [], hoy, ventana = VENTANA_DIAS } = {}) {
  const cm = normalizarComision(comision)
  // «Nadie lo vende» exige un escaneo completo de la otra casa dentro de la ventana
  // y no anterior a la última vez que el ítem se vio en esta (con un día de margen).
  const escaneoTras = (ds, desde) => ds.some(d => d > hoy - ventana && d <= hoy && d >= desde - 1)
  if (faccion && neutral) {
    const netoF = neto(faccion.mediana, cm.faccionBps)
    const netoN = neto(neutral.mediana, cm.neutralBps)
    const ventaja = netoF > 0 ? (netoN - netoF) / netoF : 0
    const firme = faccion.dias >= 2 && neutral.dias >= 2 && Math.abs(faccion.ultimoDia - neutral.ultimoDia) <= 3
    // Precio que debería tener la neutral para empatar con tu facción tras comisiones.
    const empateNeutral = Math.ceil(netoF * 10000 / (10000 - cm.neutralBps))
    const tipo = Math.abs(ventaja) < UMBRAL_PARECIDO ? 'parecido' : ventaja > 0 ? 'neutral' : 'faccion'
    return { tipo, firme, netoF, netoN, ventaja, empateNeutral, comision: cm }
  }
  if (faccion) {
    return { tipo: escaneoTras(completosNeutral, faccion.ultimoDia) ? 'sin-ofertas-neutral' : 'falta-neutral', firme: false, netoF: neto(faccion.mediana, cm.faccionBps), netoN: null, ventaja: null, empateNeutral: null, comision: cm }
  }
  if (neutral) {
    return { tipo: escaneoTras(completosFaccion, neutral.ultimoDia) ? 'sin-ofertas-faccion' : 'falta-faccion', firme: false, netoF: null, netoN: neto(neutral.mediana, cm.neutralBps), ventaja: null, empateNeutral: null, comision: cm }
  }
  return { tipo: 'sin-datos', firme: false, netoF: null, netoN: null, ventaja: null, empateNeutral: null, comision: cm }
}

// Grupo por defecto: el de la última casa abierta; si no, el de datos más recientes.
export function grupoPorDefecto(store) {
  if (!validCasasStore(store)) return null
  const gs = Object.keys(store.grupos)
  if (store.ultima?.grupo && gs.includes(store.ultima.grupo)) return store.ultima.grupo
  let best = null, bestAt = -1
  for (const g of gs) if ((store.grupos[g].at || 0) > bestAt) { best = g; bestAt = store.grupos[g].at || 0 }
  return best
}

// Compara tu facción con la neutral para todos los ítems de un grupo.
export function compararCasas(store, { grupo = null, hoy, ventana = VENTANA_DIAS, comision = null } = {}) {
  const g0 = grupo || grupoPorDefecto(store)
  const g = validCasasStore(store) && g0 ? store.grupos[g0] : null
  if (!g) return { grupo: g0, faccion: null, filas: [], resumen: { ambas: 0, neutral: 0, faccion: 0, parecido: 0 } }
  // Facción del personaje: la anotada; si no llegó (valor secreto), la de la última
  // casa abierta en este grupo; si no, la única casa de facción con datos.
  let fj = g.fj
  if (!fj && store.ultima?.grupo === g0 && store.ultima.fj) fj = store.ultima.fj
  if (!fj) { const fs = ['Horde', 'Alliance'].filter(c => g.casas[c]); if (fs.length === 1) fj = fs[0] }
  const cf = fj ? g.casas[fj] : null
  const cn = g.casas.Neutral || null
  const claves = new Set([...Object.keys(cf?.items || {}), ...Object.keys(cn?.items || {})])
  const filas = []
  const resumen = { ambas: 0, neutral: 0, faccion: 0, parecido: 0 }
  for (const key of claves) {
    const f = resumenCasa(cf?.items[key], hoy, ventana)
    const n = resumenCasa(cn?.items[key], hoy, ventana)
    if (!f && !n) continue
    const v = veredicto(f, n, comision, { completosNeutral: cn?.completos || [], completosFaccion: cf?.completos || [], hoy, ventana })
    if (f && n) {
      resumen.ambas++
      if (v.tipo === 'neutral') resumen.neutral++
      else if (v.tipo === 'faccion') resumen.faccion++
      else resumen.parecido++
    }
    filas.push({ sourceKey: key, itemId: Number(key), faccion: f, neutral: n, veredicto: v })
  }
  // Primero los ítems con datos en ambas casas, por la diferencia de neto (absoluta).
  const peso = r => (r.faccion && r.neutral ? 1e15 : 0) + Math.abs((r.veredicto.netoN ?? 0) - (r.veredicto.netoF ?? 0))
  filas.sort((a, b) => peso(b) - peso(a) || a.itemId - b.itemId)
  return { grupo: g0, faccion: fj, filas, resumen }
}

export function compararItem(store, sourceKey, opts) {
  const r = compararCasas(store, opts)
  return { grupo: r.grupo, faccion: r.faccion, fila: r.filas.find(f => f.sourceKey === String(sourceKey)) || null }
}

// Contexto para el agente (consultar.py casas). Sin nombres de personaje.
export function contextoAgenteCasas(store, { hoy, comision = null, nombres = {}, max = 400 } = {}) {
  const cm = normalizarComision(comision)
  const grupos = {}
  for (const g of Object.keys(validCasasStore(store) ? store.grupos : {})) {
    const r = compararCasas(store, { grupo: g, hoy, comision: cm })
    grupos[g] = {
      faccion: r.faccion,
      resumen: r.resumen,
      items: r.filas.slice(0, max).map(f => ({
        id: f.itemId, nombre: nombres[f.sourceKey] || null,
        faccion: f.faccion, neutral: f.neutral,
        veredicto: f.veredicto.tipo, firme: f.veredicto.firme,
        netoFaccion: f.veredicto.netoF, netoNeutral: f.veredicto.netoN,
        ventaja: f.veredicto.ventaja === null ? null : Math.round(f.veredicto.ventaja * 1000) / 1000,
        precioEmpateNeutral: f.veredicto.empateNeutral,
      })),
    }
  }
  return {
    v: 1, hoy, ventanaDias: VENTANA_DIAS, umbralParecido: UMBRAL_PARECIDO,
    comision: { faccionBps: cm.faccionBps, neutralBps: cm.neutralBps, supuesta: cm.supuesta },
    ultimaCasa: store?.ultima || null,
    grupos,
    escritoEn: new Date().toISOString(),
  }
}

export async function exportarCasasAgente(ctx, payload) {
  if (typeof ctx?.files?.writeText !== 'function') return false
  try {
    const r = await ctx.files.writeText('data', ARCHIVO_AGENTE_CASAS, JSON.stringify(payload))
    return !!r?.ok
  } catch { return false }
}

// Almacén A/B (mismo patrón que tsm-sync): índice en ctx.storage, archivo en la
// carpeta de datos del plugin, escritura confirmada antes de mover el índice.
export function createCasasStore(ctx) {
  let cached, pointer = null, poisoned = false
  async function read() {
    if (poisoned) throw Error('Casas: guardado sin confirmar. Recarga la vista antes de continuar.')
    if (cached !== undefined) return structuredClone(cached)
    pointer = await ctx.storage.get('casas-pointer')
    if (pointer == null) {
      for (const slot of ['a', 'b']) {
        const r = await ctx.files.readText('data', `casas-${slot}.json`)
        if (r?.ok || (typeof r?.text === 'string' && r.text.length)) throw Error('Casas: índice ausente pero hay archivos guardados. No se sobrescribió nada.')
      }
      cached = null; return null
    }
    if (!isObj(pointer) || Object.keys(pointer).sort().join(',') !== 'revision,slot' || !['a', 'b'].includes(pointer.slot) || !isInt(pointer.revision, 1)) throw Error('Casas: índice guardado inválido. No se sobrescribió.')
    const r = await ctx.files.readText('data', `casas-${pointer.slot}.json`)
    if (!r?.ok || typeof r.text !== 'string' || r.text.length > 4 * 1024 * 1024) throw Error('Casas: no se pudo leer el historial por casa.')
    let record
    try { record = JSON.parse(r.text) } catch { throw Error('Casas: historial ilegible. No se sobrescribió.') }
    if (!isObj(record) || record.revision !== pointer.revision || !validCasasStore(record.store)) throw Error('Casas: historial inválido. No se sobrescribió.')
    cached = record.store; return structuredClone(cached)
  }
  return {
    read,
    reset() { cached = undefined; pointer = null; poisoned = false },
    async save(store) {
      const limpio = { v: 1, grupos: store.grupos, ultima: store.ultima ?? null }
      if (!validCasasStore(limpio)) throw Error('Casas: historial inválido. No se guardó.')
      await read()
      const slot = pointer?.slot === 'a' ? 'b' : 'a', revision = (pointer?.revision || 0) + 1
      const body = JSON.stringify({ revision, store: limpio })
      if (new TextEncoder().encode(body).length > 4 * 1024 * 1024) throw Error('Casas: historial demasiado grande.')
      const wrote = await ctx.files.writeText('data', `casas-${slot}.json`, body)
      if (!wrote?.ok) throw Error('Casas: no se pudo guardar. Se conserva la versión anterior.')
      const check = await ctx.files.readText('data', `casas-${slot}.json`)
      if (!check?.ok || check.text !== body) throw Error('Casas: archivo no confirmado. Se conserva la versión anterior.')
      const next = { slot, revision }
      try {
        await ctx.storage.set('casas-pointer', next)
        if (JSON.stringify(await ctx.storage.get('casas-pointer')) !== JSON.stringify(next)) throw Error('unconfirmed')
      } catch { poisoned = true; throw Error('Casas: índice sin confirmar; recarga la vista.') }
      cached = structuredClone(limpio); pointer = next
      return limpio
    },
  }
}

export async function leerComision(ctx) {
  try { return normalizarComision(await ctx?.storage?.get(CLAVE_COMISION)) } catch { return normalizarComision(null) }
}

export async function guardarComision(ctx, { faccionBps, neutralBps }) {
  const c = normalizarComision({ faccionBps, neutralBps })
  await ctx.storage.set(CLAVE_COMISION, { faccionBps: c.faccionBps, neutralBps: c.neutralBps })
  return c
}
