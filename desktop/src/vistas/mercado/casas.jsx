// ¿Dónde vender? Tu facción frente a la casa neutral, con los precios que el
// addon WoWForeverBridge (1.4.0) vio en cada casa. Auctionator los mezcla en una
// sola clave, así que esta comparación no usa su tabla.
//
// La comisión es un SUPUESTO editable (5 % facción, 15 % neutral, los valores
// de Classic): el juego no la expone y la interfaz lo dice.
import { useEffect, useMemo, useState } from 'react'
import { Button, SegmentedControl } from '@hermes/plugin-sdk'
import { C, S } from '../../estilos.js'
import { D } from '../../datos.js'
import { Dinero, IconoItem, Tarjeta } from '../../ui.jsx'
import { nombreItem } from '../../mercado-logica.js'
import {
  compararCasas, diaDe, guardarComision, leerComision, COMISION_SUPUESTA, VENTANA_DIAS, UMBRAL_PARECIDO,
} from '../../casas.js'

const cp = (lang, es, en) => (lang === 'en' ? en : es)
const FILAS = 25

export function nombreCasa(casa, lang) {
  if (casa === 'Neutral') return cp(lang, 'neutral', 'neutral')
  if (casa === 'Horde') return cp(lang, 'Horda', 'Horde')
  if (casa === 'Alliance') return cp(lang, 'Alianza', 'Alliance')
  return cp(lang, 'sin identificar', 'unidentified')
}

// «la casa de la Horda» / «la casa de tu facción» cuando la facción no llegó.
export function casaDeFaccion(faccion, lang, mayuscula = false) {
  const t = faccion === 'Horde' || faccion === 'Alliance'
    ? cp(lang, `la casa de la ${nombreCasa(faccion, lang)}`, `the ${nombreCasa(faccion, lang)} house`)
    : cp(lang, 'la casa de tu facción', 'your faction’s house')
  return mayuscula ? t[0].toUpperCase() + t.slice(1) : t
}

const METODO = {
  'id+faccion': ['por el subastador y su facción', 'by the auctioneer and its faction'],
  id: ['por el subastador', 'by the auctioneer'],
  faccion: ['por la facción del subastador', 'by the auctioneer’s faction'],
  conflicto: ['el subastador y su facción no coinciden', 'auctioneer and faction disagree'],
  'sin-subastador': ['sin subastador a la vista', 'no auctioneer in view'],
}

export function textoVeredicto(v, faccion, lang) {
  const f = casaDeFaccion(faccion, lang)
  switch (v?.tipo) {
    case 'neutral': return cp(lang, 'Vende en la neutral', 'Sell at the neutral house')
    case 'faccion': return cp(lang, `Vende en ${f}`, `Sell at ${f}`)
    case 'parecido': return cp(lang, 'Da casi igual', 'About the same')
    case 'falta-neutral': return cp(lang, 'Falta mirar la neutral', 'Check the neutral house')
    case 'falta-faccion': return cp(lang, `Falta mirar ${f}`, `Check ${f}`)
    case 'sin-ofertas-neutral': return cp(lang, 'Nadie lo vende en la neutral', 'Nobody lists it at the neutral house')
    case 'sin-ofertas-faccion': return cp(lang, `Nadie lo vende en ${f}`, `Nobody lists it at ${f}`)
    default: return cp(lang, 'Sin datos', 'No data')
  }
}

const colorVeredicto = tipo => (tipo === 'neutral' || tipo === 'faccion' ? C.verde : tipo === 'parecido' ? C.texto2 : C.amarillo)
const pct = v => `${v > 0 ? '+' : ''}${Math.round(v * 100)}%`

// Suscripción al estado del puente: historial por casa + comisión guardada.
export function useCasas(ctx, puente) {
  const [st, setSt] = useState(() => puente?.getState?.() || {})
  useEffect(() => (puente?.subscribe ? puente.subscribe(setSt) : undefined), [puente])
  const [comision, setComision] = useState(null)
  useEffect(() => { let vivo = true; void leerComision(ctx).then(c => { if (vivo) setComision(c) }); return () => { vivo = false } }, [ctx])
  return { store: st.casas || null, error: st.casasError || null, aviso: st.casasAviso || null, comision, setComision }
}

function Precio({ lado }) {
  if (!lado) return <span style={S.sub}>—</span>
  return <Dinero cobre={lado.mediana} />
}

// Bloque para el detalle de un ítem.
export function DondeVender({ comparacion, sourceKey, lang }) {
  // Equipo con variantes (claves «g:…») y mascotas: el addon no los compara por casa.
  if (!/^[1-9]\d*$/.test(String(sourceKey ?? ''))) return null
  const fila = comparacion?.filas?.find(f => f.sourceKey === String(sourceKey)) || null
  if (!comparacion?.faccion && !fila) return null
  const fac = comparacion?.faccion
  return (
    <Tarjeta data-testid="donde-vender" titulo={cp(lang, '¿Dónde vender este ítem?', 'Where to sell this item?')}>
      {!fila ? (
        <p style={S.sub}>{cp(lang,
          `El addon no lo vio en ninguna casa en los últimos ${VENTANA_DIAS} días. Si es de comercio o consumible, búscalo en la casa de tu facción y en una neutral (Bahía del Botín, Gadgetzan o Vista Eterna). Las armas, armaduras y mascotas no se comparan por casa.`,
          `The addon has not seen it at any house in the last ${VENTANA_DIAS} days. If it is a trade good or consumable, search it at your faction house and at a neutral one (Booty Bay, Gadgetzan or Everlook). Weapons, armor and pets are not compared by house.`)}</p>
      ) : (
        <>
          <p data-testid="donde-vender-veredicto" style={{ margin: 0, fontWeight: 600, color: colorVeredicto(fila.veredicto.tipo) }}>
            {textoVeredicto(fila.veredicto, fac, lang)}
            {fila.veredicto.ventaja != null && fila.veredicto.tipo !== 'parecido'
              ? ` · ${cp(lang, 'neto', 'net')} ${pct(fila.veredicto.ventaja)} ${cp(lang, 'en la neutral', 'at the neutral house')}` : ''}
            {fila.veredicto.ventaja != null && !fila.veredicto.firme ? ` · ${cp(lang, 'indicio (pocos días)', 'early sign (few days)')}` : ''}
          </p>
          <table style={{ ...S.tabla, minWidth: 0 }}>
            <thead><tr>
              <th style={S.th}>{cp(lang, 'Casa', 'House')}</th>
              <th style={S.th}>{cp(lang, 'Mínimo típico', 'Typical lowest')}</th>
              <th style={S.th}>{cp(lang, 'Neto', 'Net')}</th>
              <th style={S.th}>{cp(lang, 'Unidades a la venta', 'Units listed')}</th>
              <th style={S.th}>{cp(lang, 'Días vistos', 'Days seen')}</th>
            </tr></thead>
            <tbody>
              {[[fac, fila.faccion, fila.veredicto.netoF], ['Neutral', fila.neutral, fila.veredicto.netoN]].map(([casa, lado, neto]) => (
                <tr key={casa || 'faccion'}>
                  <td style={S.td}>{casa === 'Neutral' ? nombreCasa(casa, lang) : casaDeFaccion(casa, lang, true)}</td>
                  <td style={S.td}><Precio lado={lado} />{lado && lado.ultimo !== lado.mediana ? <span style={S.sub}> ({cp(lang, 'último', 'last')} <Dinero cobre={lado.ultimo} />)</span> : null}</td>
                  <td style={S.td}>{neto != null ? <Dinero cobre={neto} /> : '—'}</td>
                  <td style={S.td}>{lado ? lado.oferta : '—'}</td>
                  <td style={S.td}>{lado ? lado.dias : 0}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {fila.veredicto.empateNeutral != null ? (
            <p style={S.sub}>
              {cp(lang, 'Para que la neutral te deje lo mismo que tu facción, tendría que venderse a ', 'For the neutral house to pay you the same as your faction house, it would have to sell at ')}
              <Dinero cobre={fila.veredicto.empateNeutral} />{cp(lang, ' o más.', ' or more.')}
            </p>
          ) : null}
          <NotaComision comision={fila.veredicto.comision} lang={lang} />
        </>
      )}
    </Tarjeta>
  )
}

function NotaComision({ comision, lang }) {
  if (!comision) return null
  return (
    <p data-testid="casas-comision-nota" style={S.sub}>
      {cp(lang,
        `Neto = mínimo típico (mediana de ${VENTANA_DIAS} días) menos la comisión: ${comision.faccionBps / 100} % en tu facción y ${comision.neutralBps / 100} % en la neutral. `,
        `Net = typical lowest (${VENTANA_DIAS}-day median) minus the cut: ${comision.faccionBps / 100}% at your faction house and ${comision.neutralBps / 100}% at the neutral one. `)}
      {comision.supuesta ? cp(lang,
        'Son los valores de Classic, un supuesto: el juego no los informa. El depósito no se cuenta (se devuelve si vendes; en la neutral es mayor y se pierde si expira).',
        'These are Classic’s values, an assumption: the game does not report them. The deposit is not counted (refunded if it sells; higher at the neutral house and lost if it expires).') : ''}
      {cp(lang, ' Un precio publicado no garantiza la venta.', ' A listed price does not guarantee a sale.')}
    </p>
  )
}

export function TarjetaCasas({ ctx, puente, lang, comparacion, comision, setComision, store, error, aviso, onElegir }) {
  const [filtro, setFiltro] = useState('ambas')
  const [borrador, setBorrador] = useState(null)
  const c = comision || { ...COMISION_SUPUESTA, supuesta: true }
  const val = borrador || { f: String(c.faccionBps / 100), n: String(c.neutralBps / 100) }
  const filas = useMemo(() => {
    const todas = comparacion?.filas || []
    return filtro === 'ambas' ? todas.filter(f => f.faccion && f.neutral) : todas
  }, [comparacion, filtro])
  const ultima = store?.ultima
  // Un campo vacío no es 0 %: Number('') daría 0 y guardaría una comisión nula.
  const aBps = s => (String(s).trim() === '' || !Number.isFinite(Number(s)) ? NaN : Math.round(Number(s) * 100))
  const bpsF = aBps(val.f), bpsN = aBps(val.n)
  const valido = [bpsF, bpsN].every(b => Number.isSafeInteger(b) && b >= 0 && b <= 9900)
  const guardar = async () => {
    const f = bpsF, n = bpsN
    if (!valido) return
    try {
      setComision(await guardarComision(ctx, { faccionBps: f, neutralBps: n }))
      setBorrador(null)
      void puente?.exportarCasas?.()
    } catch { /* storage no disponible: se queda el borrador */ }
  }
  const restaurar = async () => { setBorrador(null); try { setComision(await guardarComision(ctx, COMISION_SUPUESTA)); void puente?.exportarCasas?.() } catch {} }
  const r = comparacion?.resumen

  return (
    <Tarjeta data-testid="tarjeta-casas" titulo={cp(lang, '¿Dónde vender? Tu facción o la neutral', 'Where to sell? Your faction or neutral')}>
      <p style={S.sub}>
        {cp(lang,
          'Auctionator mezcla la casa neutral con la de tu facción. El addon WoWForeverBridge (1.4.0 o más nuevo) reconoce la casa que abres y anota aparte lo que muestra: búsquedas, escaneo resumido y escaneo completo. Escanea o busca en las dos casas para comparar.',
          'Auctionator mixes the neutral house with your faction’s. The WoWForeverBridge addon (1.4.0 or newer) recognizes the house you open and records what it shows separately: searches, summary scan and full scan. Scan or search at both houses to compare.')}
      </p>
      {error ? <p data-testid="casas-error" style={S.aviso}>{error}</p> : null}
      {aviso ? <p data-testid="casas-aviso" style={S.sub}>{cp(lang,
        `${aviso} registro(s) por casa del addon venían dañados y se omitieron; el resto se leyó.`,
        `${aviso} per-house record(s) from the addon were damaged and skipped; the rest was read.`)}</p> : null}
      <p data-testid="casas-ultima" style={S.sub}>
        {ultima
          ? cp(lang,
            `Última casa abierta: ${nombreCasa(ultima.casa, lang)} (${(METODO[ultima.metodo] || [ultima.metodo || '?'])[0]}${ultima.npc ? `, subastador ${ultima.npc}` : ''}).`,
            `Last house opened: ${nombreCasa(ultima.casa, lang)} (${(METODO[ultima.metodo] || [, ultima.metodo || '?'])[1]}${ultima.npc ? `, auctioneer ${ultima.npc}` : ''}).`)
          : cp(lang, 'Todavía no hay datos por casa: actualiza el addon WoWForeverBridge, abre una casa de subastas y haz /reload.',
            'No per-house data yet: update the WoWForeverBridge addon, open an auction house and /reload.')}
      </p>

      <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', alignItems: 'center' }}>
        <span style={S.etiqueta}>{cp(lang, 'Comisión (supuesto)', 'Cut (assumption)')}</span>
        <span style={S.etiqueta}>{cp(lang, 'tu facción', 'your faction')}</span>
        <input data-testid="casas-comision-faccion" aria-label="casas-comision-faccion" type="number" min="0" max="99" step="0.5"
          value={val.f} style={{ width: 64 }} onChange={e => setBorrador({ ...val, f: e.target.value })} />
        <span style={S.etiqueta}>% · {cp(lang, 'neutral', 'neutral')}</span>
        <input data-testid="casas-comision-neutral" aria-label="casas-comision-neutral" type="number" min="0" max="99" step="0.5"
          value={val.n} style={{ width: 64 }} onChange={e => setBorrador({ ...val, n: e.target.value })} />
        <span style={S.etiqueta}>%</span>
        <Button data-testid="casas-comision-guardar" variant="outline" size="xs" disabled={!borrador || !valido} onClick={guardar}>{cp(lang, 'Aplicar', 'Apply')}</Button>
        <Button variant="ghost" size="xs" onClick={restaurar}>{cp(lang, 'Volver a 5 % / 15 %', 'Reset to 5% / 15%')}</Button>
      </div>

      {comparacion?.faccion || filas.length ? (
        <>
          {r ? (
            <p data-testid="casas-resumen" style={S.sub}>
              {cp(lang,
                `${r.ambas} ítem(s) vistos en las dos casas en ${VENTANA_DIAS} días: conviene la neutral en ${r.neutral}, tu facción en ${r.faccion}, da casi igual (±${UMBRAL_PARECIDO * 100} % de neto) en ${r.parecido}.`,
                `${r.ambas} item(s) seen at both houses in ${VENTANA_DIAS} days: neutral wins on ${r.neutral}, your faction on ${r.faccion}, about the same (±${UMBRAL_PARECIDO * 100}% net) on ${r.parecido}.`)}
            </p>
          ) : null}
          <div><SegmentedControl value={filtro} onChange={setFiltro}
            options={[{ id: 'ambas', label: cp(lang, 'Vistos en las dos', 'Seen at both') }, { id: 'todas', label: cp(lang, 'Todos', 'All') }]} /></div>
          <div style={{ overflowX: 'auto' }}>
            <table style={S.tabla} data-testid="casas-tabla">
              <thead><tr>
                <th style={S.th}>{cp(lang, 'Ítem', 'Item')}</th>
                <th style={S.th}>{casaDeFaccion(comparacion?.faccion, lang, true)}</th>
                <th style={S.th}>{cp(lang, 'Neutral', 'Neutral')}</th>
                <th style={S.th}>{cp(lang, 'Neto facción / neutral', 'Net faction / neutral')}</th>
                <th style={S.th}>{cp(lang, 'Conviene', 'Best')}</th>
              </tr></thead>
              <tbody>
                {filas.slice(0, FILAS).map(f => (
                  <tr key={f.sourceKey} data-testid="casas-fila">
                    <td style={S.td}>
                      <button type="button" onClick={() => onElegir?.(f.sourceKey)}
                        style={{ background: 'none', border: 0, padding: 0, color: C.texto, cursor: 'pointer', display: 'inline-flex', gap: 6, alignItems: 'center' }}>
                        <IconoItem id={f.itemId} size={18} />
                        {nombreItem({ itemId: f.itemId }, D.items, null, lang)}
                      </button>
                    </td>
                    <td style={S.td}><Precio lado={f.faccion} /></td>
                    <td style={S.td}><Precio lado={f.neutral} /></td>
                    <td style={S.td}>
                      {f.veredicto.netoF != null ? <Dinero cobre={f.veredicto.netoF} /> : '—'}{' / '}
                      {f.veredicto.netoN != null ? <Dinero cobre={f.veredicto.netoN} /> : '—'}
                    </td>
                    <td style={{ ...S.td, color: colorVeredicto(f.veredicto.tipo) }}>
                      {textoVeredicto(f.veredicto, comparacion?.faccion, lang)}
                      {f.veredicto.ventaja != null && f.veredicto.tipo !== 'parecido' ? ` (${pct(f.veredicto.ventaja)})` : ''}
                      {f.veredicto.ventaja != null && !f.veredicto.firme ? <span style={S.sub}> · {cp(lang, 'indicio', 'early')}</span> : null}
                    </td>
                  </tr>
                ))}
                {!filas.length ? <tr><td style={S.td} colSpan={5}>{cp(lang, 'Ningún ítem visto en las dos casas todavía.', 'No item seen at both houses yet.')}</td></tr> : null}
              </tbody>
            </table>
          </div>
          {filas.length > FILAS ? <p style={S.sub}>{cp(lang, `Mostrando ${FILAS} de ${filas.length}: los de mayor diferencia de neto.`, `Showing ${FILAS} of ${filas.length}: the largest net differences.`)}</p> : null}
          <NotaComision comision={c} lang={lang} />
        </>
      ) : null}
    </Tarjeta>
  )
}

// Comparación memorizada para la vista (día de juego del addon).
export function useComparacionCasas(store, comision) {
  return useMemo(() => (store ? compararCasas(store, { hoy: diaDe(), comision }) : null), [store, comision])
}
