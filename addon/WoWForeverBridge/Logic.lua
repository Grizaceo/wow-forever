-- WoW Forever Bridge — lógica pura (sin API de WoW). Testeable con lua5.1.
-- Formato de datos: el global público AUCTIONATOR_PRICE_DATABASE de Auctionator
-- (__dbversion 8, reino version 2, campos m/h/l/a documentados en el parser
-- propio market.js del repo). Este addon NO usa código de Auctionator.
--
-- Diario: WoWForeverBridgeDB = { version=1, formato=2, retentionDays=14,
--   entries = { [día] = { day=día, at=unix, realm=nombre,
--     items = { [sourceKey] = "d,m,hi,lo,av" } } },
--   casas = { v=1, dias = { [día] = { [grupo|casa] = { grupo, casa, fj, at, c,
--     items = { [itemID] = "m,lo,hi,av,n" } } } }, ultima = {...} } }
-- Una entrada por día de reloj; los ítems llevan su propio día de observación.
-- Semántica diaria idéntica a Auctionator: hi=max de mínimos, lo=min, av=max
-- disponible, m=último mínimo visto. El plugin fusiona el diario en su histórico.
--
-- Formato 2 (1.4.0): cada observación es una cadena compacta y el diario solo
-- guarda claves de ítem simples (ID numérico) observadas hoy o ayer. Las
-- variantes de equipo ("g:"/"gr:") siguen llegando al plugin desde
-- Auctionator.lua; copiarlas cada día llevó el archivo a decenas de MB, por
-- encima de lo que el plugin acepta leer (8 MiB).
--
-- `casas` (1.4.0): precios vistos por el propio addon en la casa de subastas
-- abierta, separados por casa (Horde, Alliance o Neutral). Auctionator guarda
-- todo en una sola clave por facción del personaje ("PvP Horde"), así que ahí
-- la casa neutral y la de tu facción quedan mezcladas.

local Logic = {}

local EPOCH = 1577836800 -- 2020-01-01 UTC (SCAN_DAY_0 de Auctionator)
local DAY = 86400

function Logic.dayOf(ts)
  return math.floor((ts - EPOCH) / DAY)
end

-- Observación más reciente de un ítem {m, h={[día]=precio}, l, a}.
-- Acepta claves de día numéricas o string numérico. Sin h fechado -> nil.
function Logic.latestObs(item)
  if type(item) ~= 'table' or type(item.h) ~= 'table' then return nil end
  local maxDay, hi = nil, nil
  for d, p in pairs(item.h) do
    local dn = tonumber(d)
    if dn and type(p) == 'number' and p > 0 and dn >= 0 then
      if maxDay == nil or dn > maxDay then maxDay, hi = dn, p end
    end
  end
  if maxDay == nil then return nil end
  local lo = hi
  if type(item.l) == 'table' then
    local lv = item.l[maxDay]
    if lv == nil then lv = item.l[tostring(maxDay)] end
    if type(lv) == 'number' and lv > 0 then lo = lv end
  end
  if lo > hi then lo = hi end
  local av = nil
  if type(item.a) == 'table' then
    local a = item.a[maxDay]
    if a == nil then a = item.a[tostring(maxDay)] end
    if type(a) == 'number' and a >= 0 then av = a end
  end
  local m = item.m
  if type(m) ~= 'number' or m <= 0 then m = hi end
  return { d = maxDay, m = m, hi = hi, lo = lo, av = av }
end

-- Huella barata del reino: cambia cuando cualquier observación cambia.
function Logic.fingerprint(realm)
  if type(realm) ~= 'table' then return nil end
  local n, sum = 0, 0
  for k, item in pairs(realm) do
    if k ~= 'version' and type(item) == 'table' then
      local obs = Logic.latestObs(item)
      if obs then
        n = n + 1
        sum = sum + obs.d + obs.m + obs.hi + obs.lo + (obs.av or 0)
      end
    end
  end
  return n .. ':' .. sum
end

-- Clave de ítem simple: ID numérico decimal (sin variantes "g:"/"gr:").
function Logic.esClaveSimple(k)
  if type(k) == 'number' then return k > 0 and k == math.floor(k) end
  return type(k) == 'string' and #k <= 9 and string.match(k, '^[1-9]%d*$') ~= nil
end

local function entero(v)
  return type(v) == 'number' and v == math.floor(v) and v >= 0
end

-- Observación del diario <-> cadena "d,m,hi,lo,av" (av vacío = desconocido).
function Logic.encodeObs(o)
  return o.d .. ',' .. o.m .. ',' .. o.hi .. ',' .. o.lo .. ',' .. (o.av ~= nil and o.av or '')
end

function Logic.decodeObs(v)
  if type(v) == 'table' then
    if entero(v.d) and entero(v.m) and entero(v.hi) and entero(v.lo) and v.m > 0 and v.lo > 0 and v.lo <= v.hi then
      return { d = v.d, m = v.m, hi = v.hi, lo = v.lo, av = entero(v.av) and v.av or nil }
    end
    return nil
  end
  if type(v) ~= 'string' then return nil end
  local d, m, hi, lo, av = string.match(v, '^(%d+),(%d+),(%d+),(%d+),(%d*)$')
  if not d then return nil end
  d, m, hi, lo = tonumber(d), tonumber(m), tonumber(hi), tonumber(lo)
  if m <= 0 or lo <= 0 or lo > hi then return nil end
  return { d = d, m = m, hi = hi, lo = lo, av = (av ~= '' and tonumber(av) or nil) }
end

-- Fusiona el estado actual del reino en la entrada del día en curso.
-- Solo claves simples y observaciones con d >= minDay (hoy o ayer: el día de
-- Auctionator se cuenta desde la medianoche local y el del diario desde la
-- UTC). Devuelve el nº de ítems añadidos o cambiados.
function Logic.mergeEntry(entry, realm, ts, realmName, minDay)
  local changed = 0
  local desde = type(minDay) == 'number' and minDay or -1
  entry.at = ts
  entry.realm = realmName
  entry.items = entry.items or {}
  for k, item in pairs(realm) do
    if k ~= 'version' and Logic.esClaveSimple(k) then
      local key = type(k) == 'number' and tostring(k) or k
      local obs = Logic.latestObs(item)
      if obs and obs.d >= desde then
        local old = Logic.decodeObs(entry.items[key])
        if old == nil or obs.d > old.d then
          entry.items[key] = Logic.encodeObs(obs)
          changed = changed + 1
        elseif obs.d == old.d then
          local hi = math.max(old.hi, obs.hi)
          local lo = math.min(old.lo, obs.lo)
          local av = old.av
          if obs.av ~= nil then av = (av == nil) and obs.av or math.max(av, obs.av) end
          if hi ~= old.hi or lo ~= old.lo or av ~= old.av or obs.m ~= old.m then
            entry.items[key] = Logic.encodeObs({ d = obs.d, m = obs.m, hi = hi, lo = lo, av = av })
            changed = changed + 1
          end
        end
        -- obs.d < old.d: observación más vieja; el histórico del plugin ya la tiene.
      end
    end
  end
  return changed
end

-- Migración formato 1 -> 2: el diario viejo copiaba cada día la base entera
-- de Auctionator (todas las variantes de equipo y observaciones de días
-- anteriores). Se conservan solo claves simples observadas en el día de la
-- entrada o el anterior, ya como cadena. Devuelve las observaciones quitadas.
function Logic.migrar(journal)
  if journal.formato == 2 then return 0 end
  local quitadas = 0
  for day, e in pairs(journal.entries) do
    local items = {}
    if type(e) == 'table' and type(e.items) == 'table' and type(day) == 'number' then
      for k, it in pairs(e.items) do
        local obs = Logic.esClaveSimple(k) and Logic.decodeObs(it) or nil
        if obs and obs.d >= day - 1 then
          items[type(k) == 'number' and tostring(k) or k] = Logic.encodeObs(obs)
        else
          quitadas = quitadas + 1
        end
      end
      e.items = items
    end
  end
  journal.formato = 2
  return quitadas
end

-- ===== Casas de subasta (facción / neutral) =====
-- Subastadores de Classic por ID de criatura (CMaNGOS classic-db,
-- creature_template con NpcFlags 4096) y la casa que les asigna el servidor
-- según su facción: 120 Bahía del Botín, 474 Gadgetzan y 855 Vista Eterna son
-- neutrales; 12/55/80 Alianza; 29/68/104 Horda.
Logic.SUBASTADORES = {
  [9858] = 'Neutral', [15677] = 'Neutral', [15681] = 'Neutral', -- Bahía del Botín
  [8661] = 'Neutral', -- Gadgetzan
  [9857] = 'Neutral', -- Vista Eterna
  [8670] = 'Alliance', [8719] = 'Alliance', [15519] = 'Alliance', [15659] = 'Alliance',
  [8671] = 'Alliance', [8720] = 'Alliance', [9859] = 'Alliance', [15518] = 'Alliance',
  [8669] = 'Alliance', [8723] = 'Alliance', [15678] = 'Alliance', [15679] = 'Alliance',
  [8673] = 'Horde', [8724] = 'Horde', [9856] = 'Horde',
  [8672] = 'Horde', [8721] = 'Horde', [15675] = 'Horde', [15676] = 'Horde', [15680] = 'Horde',
  [15682] = 'Horde', [15683] = 'Horde', [15684] = 'Horde', [15686] = 'Horde',
  [8674] = 'Horde', [8722] = 'Horde',
}

-- ID de criatura de un GUID "Creature-0-<srv>-<inst>-<zona>-<id>-<spawn>".
function Logic.npcIdDeGuid(guid)
  if type(guid) ~= 'string' then return nil end
  local tipo, id = string.match(guid, '^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')
  if tipo ~= 'Creature' then return nil end
  return tonumber(id)
end

-- Casa abierta a partir del subastador. Dos señales independientes del idioma:
-- su ID conocido y su facción (UnitFactionGroup da nil para los goblins de las
-- casas neutrales). Si discrepan no se adivina.
--   npcId: número o nil; npcFaccion: 'Horde'|'Alliance'|'Neutral'|nil;
--   faccionLegible: true si UnitFactionGroup('npc') se pudo leer (no secreto,
--   y el NPC existe), de modo que un nil significa «sin facción».
-- Devuelve casa ('Horde'|'Alliance'|'Neutral'|nil) y método.
function Logic.casaDe(npcId, npcFaccion, faccionLegible)
  local porId = npcId and Logic.SUBASTADORES[npcId] or nil
  local porFaccion = nil
  if npcFaccion == 'Horde' or npcFaccion == 'Alliance' then
    porFaccion = npcFaccion
  elseif faccionLegible and (npcFaccion == nil or npcFaccion == 'Neutral') then
    porFaccion = 'Neutral'
  end
  if porId and porFaccion then
    if porId == porFaccion then return porId, 'id+faccion' end
    return nil, 'conflicto'
  end
  if porId then return porId, 'id' end
  if porFaccion then return porFaccion, 'faccion' end
  return nil, 'sin-subastador'
end

-- Nombre del grupo de casas igual que Auctionator en Forever (nombres de reino
-- regionales: las casas se agrupan por reglas).
function Logic.nombreRuleset(pvp, rp, hc)
  if pvp and rp then return 'RPPvP' end
  if pvp then return 'PvP' end
  if rp then return 'RP' end
  if hc then return 'HC' end
  return 'PvE'
end

-- Clases de ítem con variantes (sufijo, nivel) que no se comparan por ID base:
-- 2 armas, 4 armaduras, 17 mascotas de duelo. classID nil = ítem desconocido.
function Logic.claseSimple(classID)
  return type(classID) == 'number' and classID ~= 2 and classID ~= 4 and classID ~= 17
end

function Logic.encodeCasa(o)
  return o.m .. ',' .. o.lo .. ',' .. o.hi .. ',' .. o.av .. ',' .. o.n
end

function Logic.decodeCasa(v)
  if type(v) ~= 'string' then return nil end
  local m, lo, hi, av, n = string.match(v, '^(%d+),(%d+),(%d+),(%d+),(%d+)$')
  if not m then return nil end
  m, lo, hi, av, n = tonumber(m), tonumber(lo), tonumber(hi), tonumber(av), tonumber(n)
  if m <= 0 or lo <= 0 or lo > hi or n < 1 then return nil end
  return { m = m, lo = lo, hi = hi, av = av, n = n }
end

function Logic.ensureCasas(c)
  if type(c) ~= 'table' or c.v ~= 1 then return { v = 1, dias = {} } end
  if type(c.dias) ~= 'table' then c.dias = {} end
  return c
end

-- Anota una observación (precio unitario mínimo y unidades a la venta) de un
-- ítem simple en la casa abierta. Semántica diaria del diario: m = último
-- mínimo visto, lo/hi = mínimo/máximo de los mínimos, av = máximo de unidades,
-- n = veces visto. Devuelve true si anotó.
function Logic.observarCasa(casas, day, grupo, casa, fj, key, precio, cantidad, ts)
  if casa ~= 'Horde' and casa ~= 'Alliance' and casa ~= 'Neutral' then return false end
  if type(grupo) ~= 'string' or grupo == '' or #grupo > 60 then return false end
  if not Logic.esClaveSimple(key) then return false end
  if type(precio) ~= 'number' or precio < 1 or precio > 1e13 then return false end
  local p = math.floor(precio)
  local q = (type(cantidad) == 'number' and cantidad >= 0) and math.floor(cantidad) or 0
  key = type(key) == 'number' and tostring(key) or key
  local dia = casas.dias[day]
  if dia == nil then dia = {}; casas.dias[day] = dia end
  local slotKey = grupo .. '|' .. casa
  local s = dia[slotKey]
  if s == nil then
    s = { grupo = grupo, casa = casa, items = {} }
    dia[slotKey] = s
  end
  s.at = ts
  if fj == 'Horde' or fj == 'Alliance' then s.fj = fj end
  local old = Logic.decodeCasa(s.items[key])
  if old == nil then
    s.items[key] = Logic.encodeCasa({ m = p, lo = p, hi = p, av = q, n = 1 })
  else
    s.items[key] = Logic.encodeCasa({
      m = p, lo = math.min(old.lo, p), hi = math.max(old.hi, p),
      av = math.max(old.av, q), n = math.min(old.n + 1, 999999),
    })
  end
  return true
end

-- Escaneo completo (lista replicada): mínimo unitario y unidades por ítem.
function Logic.acumular(acc, itemID, buyout, count)
  if type(itemID) ~= 'number' or type(buyout) ~= 'number' or type(count) ~= 'number' then return end
  if buyout <= 0 or count <= 0 then return end
  local unit = math.floor(buyout / count)
  if unit < 1 then return end
  local a = acc[itemID]
  if a == nil then
    acc[itemID] = { unit, count }
  else
    if unit < a[1] then a[1] = unit end
    a[2] = a[2] + count
  end
end

function Logic.podarCasas(casas, nowDay, ret)
  local r = type(ret) == 'number' and ret or 14
  local removed = 0
  for day in pairs(casas.dias) do
    if type(day) ~= 'number' or day < nowDay - r then
      casas.dias[day] = nil
      removed = removed + 1
    end
  end
  return removed
end

-- Observaciones guardadas en el diario y en las casas.
function Logic.contarObservaciones(journal)
  local n = 0
  for _, e in pairs(journal.entries or {}) do
    for _ in pairs(type(e) == 'table' and e.items or {}) do n = n + 1 end
  end
  local c = journal.casas
  if type(c) == 'table' and type(c.dias) == 'table' then
    for _, dia in pairs(c.dias) do
      for _, s in pairs(type(dia) == 'table' and dia or {}) do
        for _ in pairs(type(s) == 'table' and s.items or {}) do n = n + 1 end
      end
    end
  end
  return n
end

-- Tope de tamaño: el plugin no lee un diario de más de 8 MiB. Cada observación
-- ocupa unos 46 bytes en el archivo; se quitan los días más viejos (de ambos
-- bloques a la vez) hasta quedar en maxObs, sin tocar el día en curso.
-- Devuelve los días quitados.
Logic.MAX_OBS = 140000
function Logic.podarPorTamano(journal, nowDay, maxObs)
  local tope = maxObs or Logic.MAX_OBS
  local quitados = 0
  local total = Logic.contarObservaciones(journal)
  while total > tope do
    local viejo = nil
    for day in pairs(journal.entries or {}) do
      if type(day) == 'number' and day < nowDay and (viejo == nil or day < viejo) then viejo = day end
    end
    local c = journal.casas
    if type(c) == 'table' and type(c.dias) == 'table' then
      for day in pairs(c.dias) do
        if type(day) == 'number' and day < nowDay and (viejo == nil or day < viejo) then viejo = day end
      end
    end
    if viejo == nil then break end
    if journal.entries then journal.entries[viejo] = nil end
    if type(c) == 'table' and type(c.dias) == 'table' then c.dias[viejo] = nil end
    quitados = quitados + 1
    total = Logic.contarObservaciones(journal)
  end
  return quitados
end

-- Poda por retención (días) y tope duro de entradas (conserva las recientes).
function Logic.prune(journal, nowDay, maxEntries)
  local ret = journal.retentionDays or 14
  local removed = 0
  for day in pairs(journal.entries) do
    if type(day) ~= 'number' or day < nowDay - ret then
      journal.entries[day] = nil
      removed = removed + 1
    end
  end
  local days = {}
  for day in pairs(journal.entries) do days[#days + 1] = day end
  table.sort(days)
  local cap = maxEntries or 60
  while #days > cap do
    journal.entries[days[1]] = nil
    table.remove(days, 1)
    removed = removed + 1
  end
  return removed
end

-- Saneamiento al cargar: un SavedVariables corrupto nunca rompe el addon.
function Logic.ensure(journal)
  if type(journal) ~= 'table' or journal.version ~= 1 then
    return { version = 1, formato = 2, retentionDays = 14, entries = {} }
  end
  if type(journal.entries) ~= 'table' then journal.entries = {} end
  local r = journal.retentionDays
  if type(r) ~= 'number' or r < 1 or r > 60 then journal.retentionDays = 14 end
  return journal
end

-- Reino actual: clave GetRealmName(); si no está (reinos conectados), única
-- entrada de reino que sea tabla plana version 2 (las demás son blobs CBOR).
-- Ambigüedad: no se adivina.
function Logic.currentRealm(db, name)
  if type(db) ~= 'table' then return nil, nil end
  local realm = name ~= nil and db[name] or nil
  if type(realm) == 'table' and realm.version == 2 then return realm, name end
  local found, foundName = nil, nil
  for k, v in pairs(db) do
    if k ~= '__dbversion' and type(v) == 'table' and v.version == 2 then
      if found then return nil, nil end
      found, foundName = v, k
    end
  end
  return found, foundName
end

-- ===== Cosecha del catálogo de stats (itemID -> stats) =====
-- Matemática pura, sin API de WoW: se prueba con lua5.1.

-- Ids numéricos de un reino de Auctionator: solo claves decimales positivas,
-- ASC y sin duplicados (un número y su cadena son el mismo ítem).
function Logic.idsDaFonte(realm)
  local ids, vistos = {}, {}
  if type(realm) ~= 'table' then return ids end
  for k in pairs(realm) do
    local s = nil
    if type(k) == 'number' then s = tostring(k) elseif type(k) == 'string' then s = k end
    if s and #s <= 9 and string.match(s, '^%d+$') then
      local id = tonumber(s)
      if id and id > 0 and not vistos[id] then
        vistos[id] = true
        ids[#ids + 1] = id
      end
    end
  end
  table.sort(ids)
  return ids
end

-- Siguiente lote a cosechar: recorre `ids` (ASC) desde el primer id > cursor,
-- salta los ya resueltos y devuelve hasta `maxLote` ids pendientes. Al llegar
-- al final da una vuelta (volta=true) para reintentar los no cacheados.
-- Nunca da más de una vuelta completa por lote: el bucle está acotado por #ids.
function Logic.loteColheita(ids, cursor, resolvidos, maxLote)
  local lote, n = {}, type(ids) == 'table' and #ids or 0
  local cur = type(cursor) == 'number' and cursor or 0
  if n == 0 or type(maxLote) ~= 'number' or maxLote < 1 then
    return { ids = lote, cursor = cur, volta = false }
  end
  local pos, tentativas, volta = 1, 0, false
  while pos <= n and ids[pos] <= cur do pos = pos + 1 end
  local novoCursor = cur
  while #lote < maxLote and tentativas < n do
    if pos > n then
      volta = true
      pos = 1
      novoCursor = 0
    end
    local id = ids[pos]
    if not (type(resolvidos) == 'table' and resolvidos[id] ~= nil) then
      lote[#lote + 1] = id
    end
    novoCursor = id
    pos = pos + 1
    tentativas = tentativas + 1
  end
  return { ids = lote, cursor = novoCursor, volta = volta }
end

-- Poda del catálogo: quita los ítems que ya no están en la fuente.
function Logic.podarCatalogo(itens, ids)
  local fonte, podados = {}, 0
  for i = 1, #(ids or {}) do fonte[ids[i]] = true end
  for id in pairs(itens or {}) do
    local n = tonumber(id)
    if not (n and fonte[n]) then
      itens[id] = nil
      podados = podados + 1
    end
  end
  return podados
end

-- Normaliza la tabla de C_Item.GetItemStats: solo claves string con números
-- distintos de 0, ordenadas y acotadas (determinismo byte a byte). Los valores
-- se redondean a 2 decimales (hay floats reales: DAMAGE_PER_SECOND_SHORT).
function Logic.normalizarStats(stats, maxStats)
  local out, truncado, claves = {}, false, {}
  if type(stats) ~= 'table' then return out, truncado end
  for k, v in pairs(stats) do
    if type(k) == 'string' and k ~= '' and type(v) == 'number' and v ~= 0 then
      claves[#claves + 1] = k
    end
  end
  table.sort(claves)
  local max = tonumber(maxStats) or 40
  for i = 1, #claves do
    if i > max then truncado = true break end
    out[claves[i]] = math.floor(stats[claves[i]] * 100 + 0.5) / 100
  end
  return out, truncado
end

-- Saneamiento del bloque pawnCatalogo (SavedVariables puede venir corrupto).
function Logic.ensureCatalogo(cat)
  if type(cat) ~= 'table' or cat.v ~= 1 then
    return { v = 1, itens = {} }
  end
  if type(cat.itens) ~= 'table' then cat.itens = {} end
  if type(cat.cursor) ~= 'number' or cat.cursor < 0 then cat.cursor = 0 end
  if type(cat.volta) ~= 'number' or cat.volta < 0 then cat.volta = 0 end
  if type(cat.ciclo) ~= 'number' or cat.ciclo < 0 then cat.ciclo = 0 end
  return cat
end

WoWForeverBridgeLogic = Logic
