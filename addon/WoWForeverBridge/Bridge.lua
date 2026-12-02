-- WoW Forever Bridge — pegamento WoW. Captura cada escaneo de Auctionator en
-- WoWForeverBridgeDB (SavedVariables propio). El plugin WoW Forever de Hermes
-- lee ese diario desde la carpeta SavedVariables concedida y lo fusiona en su
-- histórico durable: aunque Auctionator pode días viejos, cada escaneo queda.
--
-- Solo lee el global público AUCTIONATOR_PRICE_DATABASE (nombre declarado en
-- el TOC de Auctionator) y la API pública de Blizzard. No usa código de
-- Auctionator, no toca otros addons y no envía nada fuera del PC.
--
-- Casas (1.4.0): al abrir la casa de subastas se identifica cuál es (la de tu
-- facción o una neutral) por el subastador, y los resultados que muestra la
-- propia casa (búsquedas, escaneo resumido y escaneo completo) se anotan
-- aparte por casa. Auctionator guarda las dos mezcladas en "PvP Horde".
-- Toda la API de la casa se llama con pcall: si el cliente no la tiene, el
-- diario de Auctionator sigue funcionando igual.

local Logic = WoWForeverBridgeLogic

local frame = CreateFrame('Frame')
frame:RegisterEvent('PLAYER_ENTERING_WORLD')
frame:RegisterEvent('PLAYER_LOGOUT')
frame:RegisterEvent('PLAYER_QUITING')
frame:RegisterEvent('AUCTION_HOUSE_CLOSED')
-- Eventos de la casa moderna (C_AuctionHouse): un cliente sin ellos lanza error
-- al registrarlos, así que cada uno va con pcall.
for _, ev in ipairs({
  'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED', 'AUCTION_HOUSE_BROWSE_RESULTS_ADDED',
  'COMMODITY_SEARCH_RESULTS_UPDATED', 'ITEM_SEARCH_RESULTS_UPDATED', 'REPLICATE_ITEM_LIST_UPDATE',
}) do pcall(frame.RegisterEvent, frame, ev) end

local lastFp = nil
local elapsed = 0
local warned = false
local lastChat = 0

local function chat(msg)
  DEFAULT_CHAT_FRAME:AddMessage('|cFF00FF00WoW Forever|r ' .. msg)
end

-- Reino actual: la resolución vive en Logic.currentRealm (compartida con la
-- cosecha de stats de Pawn.lua): clave GetRealmName(); si no está (reinos
-- conectados), única entrada de reino que sea tabla plana version 2.
local function currentRealm(db)
  return Logic.currentRealm(db, GetRealmName())
end

local function capture(force)
  local ok, err = pcall(function()
    local db = AUCTIONATOR_PRICE_DATABASE
    if type(db) ~= 'table' or db.__dbversion ~= 8 then return end
    local realm, realmName = currentRealm(db)
    if not realm then return end
    local fp = Logic.fingerprint(realm)
    if not force and fp == lastFp then return end
    local now = time()
    local day = Logic.dayOf(now)
    local j = WoWForeverBridgeDB
    local entry = j.entries[day]
    if entry == nil then
      entry = { day = day, items = {} }
      j.entries[day] = entry
    end
    local changed = Logic.mergeEntry(entry, realm, now, realmName, day - 1)
    lastFp = fp
    Logic.prune(j, day, 60)
    if changed > 0 and (now - lastChat) >= 60 then
      lastChat = now
      chat('escaneo capturado: ' .. changed .. ' ítems (' .. realmName .. '). El diario se guarda con /reload o al salir.')
    end
  end)
  if not ok and not warned then
    warned = true
    chat('aviso: el puente no pudo capturar (' .. tostring(err) .. '). El juego no se ve afectado.')
  end
end

-- ===== Casas de subasta =====
local casaActual = nil   -- { casa, metodo, npc, grupo, fj } mientras la casa está abierta
local replica = nil      -- escaneo completo en proceso: { i, n, acc }
local avisoCasa = false
local REPLICA_PASO = 500

local function secreto(v)
  return issecretvalue ~= nil and issecretvalue(v) == true
end

local function grupoActual()
  local ok, g = pcall(function()
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() and C_GameRules and Enum and Enum.GameRule then
      local R = Enum.GameRule
      local function on(rule) return rule ~= nil and C_GameRules.IsGameRuleActive(rule) == true end
      return Logic.nombreRuleset(on(R.PvPRuleset), on(R.RPRuleset), on(R.HardcoreRuleset))
    end
    return (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName()
  end)
  if ok and type(g) == 'string' and g ~= '' and not secreto(g) then return g end
  local r = GetRealmName and GetRealmName() or nil
  return type(r) == 'string' and r ~= '' and r or nil
end

local function detectarCasa()
  local hay = UnitExists and UnitExists('npc')
  if secreto(hay) then hay = false end
  local guid = hay and UnitGUID and UnitGUID('npc') or nil
  if secreto(guid) then guid = nil end
  local fac, legible = nil, false
  if hay and UnitFactionGroup then
    fac = UnitFactionGroup('npc')
    legible = not secreto(fac)
    if not legible then fac = nil end
  end
  local npc = Logic.npcIdDeGuid(guid)
  local casa, metodo = Logic.casaDe(npc, fac, legible)
  local fj = UnitFactionGroup and UnitFactionGroup('player') or nil
  if secreto(fj) then fj = nil end
  return { casa = casa, metodo = metodo, npc = npc, grupo = grupoActual(), fj = fj }
end

local function nombreCasa(casa)
  if casa == 'Neutral' then return 'neutral' end
  if casa == 'Horde' then return 'de la Horda' end
  if casa == 'Alliance' then return 'de la Alianza' end
  return 'sin identificar'
end

local function casasDB()
  WoWForeverBridgeDB = Logic.ensure(WoWForeverBridgeDB)
  local c = Logic.ensureCasas(WoWForeverBridgeDB.casas)
  WoWForeverBridgeDB.casas = c
  return c
end

local function itemSimple(itemID)
  if type(itemID) ~= 'number' or itemID <= 0 then return false end
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not f then return false end
  local ok, _, _, _, _, _, classID = pcall(f, itemID)
  return ok and Logic.claseSimple(classID)
end

local function observar(itemID, precio, cantidad)
  local ca = casaActual
  if not ca or not ca.casa or not ca.grupo then return false end
  if secreto(precio) or secreto(cantidad) or not itemSimple(itemID) then return false end
  return Logic.observarCasa(casasDB(), Logic.dayOf(time()), ca.grupo, ca.casa, ca.fj, itemID, precio, cantidad, time())
end

local function marcarCompleto()
  local ca = casaActual
  if not ca or not ca.casa or not ca.grupo then return end
  local dia = casasDB().dias[Logic.dayOf(time())]
  local s = dia and dia[ca.grupo .. '|' .. ca.casa]
  if s then s.c = 1 end
end

local function observarResultados(lista)
  if type(lista) ~= 'table' then return 0 end
  local n = 0
  for _, r in ipairs(lista) do
    local k = type(r) == 'table' and r.itemKey or nil
    if type(k) == 'table' and (k.itemSuffix or 0) == 0 and (k.battlePetSpeciesID or 0) == 0 then
      if observar(k.itemID, r.minPrice, r.totalQuantity) then n = n + 1 end
    end
  end
  return n
end

local function abrirCasa()
  casaActual = detectarCasa()
  replica = nil
  local c = casasDB()
  c.ultima = {
    casa = casaActual.casa, metodo = casaActual.metodo, npc = casaActual.npc,
    grupo = casaActual.grupo, fj = casaActual.fj, at = time(),
  }
  if not avisoCasa or not casaActual.casa then
    avisoCasa = true
    if casaActual.casa then
      chat('casa de subastas ' .. nombreCasa(casaActual.casa) .. ': sus precios se anotan aparte (/wfb casa).')
    else
      chat('no pude identificar esta casa de subastas (' .. tostring(casaActual.metodo) .. '); sus precios solo quedan en el diario general.')
    end
  end
end

local function eventoCasa(event, ...)
  if not casaActual or not casaActual.casa or not C_AuctionHouse then return end
  local arg = ...
  if event == 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED' then
    -- Una búsqueda resumida puede venir filtrada (categoría, texto): nunca marca la
    -- casa como escaneada entera. Solo el escaneo replicado lo hace (pasoReplica).
    local ok, lista = pcall(C_AuctionHouse.GetBrowseResults)
    if ok then observarResultados(lista) end
  elseif event == 'AUCTION_HOUSE_BROWSE_RESULTS_ADDED' then
    observarResultados(arg)
  elseif event == 'COMMODITY_SEARCH_RESULTS_UPDATED' then
    if type(arg) == 'number' then
      local ok, info = pcall(C_AuctionHouse.GetCommoditySearchResultInfo, arg, 1)
      local okQ, q = pcall(C_AuctionHouse.GetCommoditySearchResultsQuantity, arg)
      if ok and type(info) == 'table' then observar(arg, info.unitPrice, okQ and q or nil) end
    end
  elseif event == 'ITEM_SEARCH_RESULTS_UPDATED' then
    local k = arg
    if type(k) == 'table' and (k.itemSuffix or 0) == 0 and (k.battlePetSpeciesID or 0) == 0 then
      local okN, n = pcall(C_AuctionHouse.GetNumItemSearchResults, k)
      local min, qty = nil, 0
      for i = 1, (okN and type(n) == 'number' and math.min(n, 2000) or 0) do
        local ok, r = pcall(C_AuctionHouse.GetItemSearchResultInfo, k, i)
        local b, q = ok and type(r) == 'table' and r.buyoutAmount or nil, ok and type(r) == 'table' and r.quantity or nil
        if type(b) == 'number' and b > 0 and type(q) == 'number' and q > 0 then
          -- En la casa moderna buyoutAmount de una búsqueda de ítem ya es por unidad:
          -- Auctionator lo guarda tal cual (SaleItem.lua, ProcessItemResults). Solo el
          -- escaneo replicado entrega el precio del lote entero.
          local u = math.floor(b)
          if min == nil or u < min then min = u end
          qty = qty + q
        end
      end
      if min then observar(k.itemID, min, qty) end
    end
  elseif event == 'REPLICATE_ITEM_LIST_UPDATE' then
    local ok, n = pcall(C_AuctionHouse.GetNumReplicateItems)
    if ok and type(n) == 'number' and n > 0 then replica = { i = 0, n = n, acc = {} } end
  end
end

-- Escaneo completo en tandas de REPLICA_PASO por cuadro (sin tirones).
local function pasoReplica()
  local job = replica
  if not job or not casaActual or not casaActual.casa then replica = nil; return end
  local hasta = math.min(job.i + REPLICA_PASO, job.n)
  for i = job.i, hasta - 1 do
    local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = pcall(C_AuctionHouse.GetReplicateItemInfo, i)
    if ok and not secreto(buyout) then Logic.acumular(job.acc, itemID, buyout, count) end
  end
  job.i = hasta
  if job.i >= job.n then
    replica = nil
    local n = 0
    for itemID, a in pairs(job.acc) do
      if observar(itemID, a[1], a[2]) then n = n + 1 end
    end
    if n > 0 then
      marcarCompleto()
      chat('escaneo completo en la casa ' .. nombreCasa(casaActual.casa) .. ': ' .. n .. ' ítems anotados.')
    end
  end
end

frame:SetScript('OnUpdate', function(_, dt)
  if replica then pcall(pasoReplica) end
  elapsed = elapsed + dt
  if elapsed >= 20 then
    elapsed = 0
    capture(false)
  end
end)

local function podarTodo()
  local j = WoWForeverBridgeDB
  local hoy = Logic.dayOf(time())
  Logic.prune(j, hoy, 60)
  if type(j.casas) == 'table' then Logic.podarCasas(Logic.ensureCasas(j.casas), hoy, j.retentionDays) end
  return Logic.podarPorTamano(j, hoy)
end

frame:SetScript('OnEvent', function(_, event, ...)
  if event == 'PLAYER_ENTERING_WORLD' then
    WoWForeverBridgeDB = Logic.ensure(WoWForeverBridgeDB)
    local ok, quitadas = pcall(Logic.migrar, WoWForeverBridgeDB)
    if ok and quitadas > 0 then
      chat('diario compactado (formato 2): ' .. quitadas .. ' copias repetidas o variantes de equipo fuera; esas siguen llegando desde Auctionator.')
    end
    pcall(podarTodo)
    lastFp = nil
    capture(true)
  elseif event == 'AUCTION_HOUSE_SHOW' then
    local ok, err = pcall(abrirCasa)
    if not ok and not warned then
      warned = true
      chat('aviso: no pude identificar la casa (' .. tostring(err) .. '). El juego no se ve afectado.')
    end
  elseif event == 'AUCTION_HOUSE_CLOSED' then
    capture(true)
    casaActual = nil
    replica = nil
  elseif event == 'PLAYER_LOGOUT' or event == 'PLAYER_QUITING' then
    -- Captura final y tope de tamaño antes del flush de SavedVariables.
    capture(true)
    if type(WoWForeverBridgeDB) == 'table' then pcall(podarTodo) end
  else
    local ok = pcall(eventoCasa, event, ...)
    if not ok and not warned then
      warned = true
      chat('aviso: no pude leer un resultado de la casa. El juego no se ve afectado.')
    end
  end
end)

SLASH_WOWFOREVERBRIDGE1 = '/wfb'
SlashCmdList['WOWFOREVERBRIDGE'] = function(msg)
  local cmd, arg = string.match(msg or '', '^(%S*)%s*(.-)$')
  cmd = string.lower(cmd or '')
  WoWForeverBridgeDB = Logic.ensure(WoWForeverBridgeDB)
  local j = WoWForeverBridgeDB
  if cmd == 'capture' then
    capture(true)
    chat('captura manual hecha.')
  elseif cmd == 'days' then
    local n = tonumber(arg)
    if n and n >= 1 and n <= 60 then
      j.retentionDays = math.floor(n)
      chat('retención del diario: ' .. j.retentionDays .. ' días.')
    else
      chat('uso: /wfb days 1..60')
    end
  elseif cmd == 'purge' then
    j.entries = {}
    j.casas = nil
    lastFp = nil
    chat('diario del puente vacío.')
  elseif cmd == 'casa' then
    local c = Logic.ensureCasas(j.casas)
    local u = casaActual or c.ultima
    if u then
      chat((casaActual and 'casa abierta: ' or 'última casa abierta: ') .. nombreCasa(u.casa) ..
        ' (método ' .. tostring(u.metodo) .. (u.npc and (', subastador ' .. u.npc) or '') ..
        ', grupo ' .. tostring(u.grupo) .. ').')
    else
      chat('todavía no abriste ninguna casa de subastas con el addon activo.')
    end
    local porCasa = {}
    for _, dia in pairs(c.dias) do
      for _, s in pairs(dia) do
        local k = tostring(s.casa)
        local t = porCasa[k] or { dias = 0, obs = 0 }
        t.dias = t.dias + 1
        for _ in pairs(s.items or {}) do t.obs = t.obs + 1 end
        porCasa[k] = t
      end
    end
    for casa, t in pairs(porCasa) do
      chat('  ' .. nombreCasa(casa) .. ': ' .. t.dias .. ' día(s), ' .. t.obs .. ' precios anotados.')
    end
  else
    local n, items, minD, maxD = 0, 0, nil, nil
    for day, e in pairs(j.entries) do
      n = n + 1
      for _ in pairs(e.items or {}) do items = items + 1 end
      if minD == nil or day < minD then minD = day end
      if maxD == nil or day > maxD then maxD = day end
    end
    chat('diario: ' .. n .. ' días, ' .. items .. ' observaciones' ..
      (minD and (' (días ' .. minD .. '..' .. maxD .. ')') or '') ..
      ', retención ' .. j.retentionDays .. ' días. Comandos: /wfb capture|casa|days N|purge')
  end
end
