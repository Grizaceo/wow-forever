-- Tests del puente WoW Forever Bridge. Ejecutar: lua5.1 addon/tests/test_bridge.lua
-- (desde la raíz del repo). Sin WoW: API mockeada; solo lógica y pegamento.
local failures, checks = 0, 0
local function ok(cond, msg)
  checks = checks + 1
  if not cond then failures = failures + 1; print('FAIL: ' .. msg) end
end
local function eq(a, b, msg) ok(a == b, msg .. ' (esperado ' .. tostring(b) .. ', obtenido ' .. tostring(a) .. ')') end

dofile('addon/WoWForeverBridge/Logic.lua')
local L = WoWForeverBridgeLogic

-- dayOf: epoch 2020-01-01 UTC, igual que SCAN_DAY_0 de Auctionator.
eq(L.dayOf(1577836800), 0, 'dayOf epoch')
eq(L.dayOf(1577836800 + 86400 * 2500), 2500, 'dayOf 2500')
eq(L.dayOf(1577836800 + 86399), 0, 'dayOf borde inferior')

-- latestObs: semántica h/l/a; claves numéricas y string.
local item = { m = 140, h = { [2500] = 150, [2501] = 140 }, l = { [2501] = 120 }, a = { [2501] = 7 } }
local o = L.latestObs(item)
eq(o.d, 2501, 'latestObs día más reciente'); eq(o.hi, 140, 'latestObs hi=h[max]')
eq(o.lo, 120, 'latestObs lo=l[max]'); eq(o.av, 7, 'latestObs av'); eq(o.m, 140, 'latestObs m')
local o2 = L.latestObs({ m = 90, h = { ['2500'] = 90 } })
eq(o2.d, 2500, 'latestObs clave string'); eq(o2.lo, 90, 'latestObs lo=h sin l'); eq(o2.av, nil, 'latestObs av ausente')
ok(L.latestObs({ m = 90 }) == nil, 'latestObs sin h -> nil')
ok(L.latestObs({ h = {} }) == nil, 'latestObs h vacío -> nil')
local o3 = L.latestObs({ h = { [2500] = 100 }, l = { [2500] = 500 } })
eq(o3.lo, 100, 'latestObs lo>hi se recorta a hi')
local o4 = L.latestObs({ h = { [2500] = 100 }, m = 0 })
eq(o4.m, 100, 'latestObs m inválido cae a hi')

-- fingerprint: estable ante el mismo estado, cambia ante precio/día/cantidad.
local realm = { version = 2, ['2589'] = item, ['1000'] = { m = 50, h = { [2500] = 50 }, a = { [2500] = 3 } } }
local fp1 = L.fingerprint(realm)
eq(L.fingerprint(realm), fp1, 'fingerprint estable')
realm['1000'].a[2500] = 9
ok(L.fingerprint(realm) ~= fp1, 'fingerprint cambia con cantidad')
realm['1000'].a[2500] = 3
realm['2589'].h[2502] = 130
ok(L.fingerprint(realm) ~= fp1, 'fingerprint cambia con nuevo día')

-- mergeEntry: extremos diarios hi=max lo=min av=max m=último; día nuevo reemplaza.
local entry = { day = 2501, items = {} }
local r1 = { version = 2, ['2589'] = { m = 140, h = { [2501] = 140 }, l = { [2501] = 120 }, a = { [2501] = 7 } } }
eq(L.mergeEntry(entry, r1, 100, 'PvP'), 1, 'mergeEntry añade ítem nuevo')
local r2 = { version = 2, ['2589'] = { m = 135, h = { [2501] = 160 }, l = { [2501] = 110 }, a = { [2501] = 9 } } }
eq(L.mergeEntry(entry, r2, 200, 'PvP'), 1, 'mergeEntry actualiza mismo día')
local it = L.decodeObs(entry.items['2589'])
eq(it.hi, 160, 'merge hi=max'); eq(it.lo, 110, 'merge lo=min'); eq(it.av, 9, 'merge av=max'); eq(it.m, 135, 'merge m=último')
eq(entry.at, 200, 'merge at'); eq(entry.realm, 'PvP', 'merge realm')
eq(L.mergeEntry(entry, r2, 300, 'PvP'), 0, 'merge idéntico no cuenta cambio')
local r3 = { version = 2, ['2589'] = { m = 100, h = { [2502] = 100 } } }
L.mergeEntry(entry, r3, 400, 'PvP')
eq(L.decodeObs(entry.items['2589']).d, 2502, 'merge día nuevo reemplaza')
local r4 = { version = 2, ['2589'] = { m = 999, h = { [2499] = 999 } } }
L.mergeEntry(entry, r4, 500, 'PvP')
eq(L.decodeObs(entry.items['2589']).d, 2502, 'merge día viejo no retrocede')

-- prune: retención y tope.
local j = { version = 1, retentionDays = 14, entries = {} }
for d = 2490, 2505 do j.entries[d] = { day = d, items = {} } end
L.prune(j, 2505, 60)
ok(j.entries[2490] == nil, 'prune poda fuera de retención')
ok(j.entries[2491] ~= nil, 'prune conserva dentro de retención (2505-14=2491)')
local j2 = { version = 1, retentionDays = 60, entries = {} }
for d = 1, 80 do j2.entries[d] = { day = d, items = {} } end
L.prune(j2, 80, 60)
local n = 0; for _ in pairs(j2.entries) do n = n + 1 end
eq(n, 60, 'prune tope duro'); ok(j2.entries[1] == nil and j2.entries[80] ~= nil, 'prune conserva las recientes')

-- ensure: corrupto -> diario nuevo; retención inválida -> 14.
local fresh = L.ensure(nil)
eq(fresh.version, 1, 'ensure nil'); eq(fresh.retentionDays, 14, 'ensure retención por defecto')
eq(L.ensure({ version = 2 }).version, 1, 'ensure versión desconocida')
local bad = L.ensure({ version = 1, retentionDays = 999, entries = 'x' })
eq(bad.retentionDays, 14, 'ensure retención inválida'); ok(type(bad.entries) == 'table', 'ensure entries inválidas')

-- ===== Pegamento Bridge.lua con API de WoW mockeada =====
local events, scripts = {}, {}
local chatLog = {}
local nowValue = 1577836800 + 86400 * 2501 + 3600
_G.CreateFrame = function()
  local f = {}
  function f:RegisterEvent(e) events[e] = true end
  function f:SetScript(h, fn) scripts[h] = fn end
  return f
end
_G.GetRealmName = function() return 'PvP' end
_G.time = function() return nowValue end
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatLog[#chatLog + 1] = m end }
_G.SlashCmdList = {}
_G.AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, ['PvP'] = { version = 2, ['2589'] = { m = 140, h = { [2501] = 140 }, a = { [2501] = 5 } } } }
dofile('addon/WoWForeverBridge/Bridge.lua')
ok(events['PLAYER_ENTERING_WORLD'] and events['AUCTION_HOUSE_CLOSED'] and events['PLAYER_LOGOUT'], 'Bridge registra eventos clave')
ok(type(SlashCmdList['WOWFOREVERBRIDGE']) == 'function', 'Bridge registra /wfb')

-- Login: inicializa diario y captura el estado cargado.
scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
ok(type(WoWForeverBridgeDB) == 'table' and WoWForeverBridgeDB.version == 1, 'login crea diario')
local day = L.dayOf(nowValue)
ok(WoWForeverBridgeDB.entries[day] ~= nil, 'login captura estado inicial')
eq(L.decodeObs(WoWForeverBridgeDB.entries[day].items['2589']).m, 140, 'login captura precio')

-- Escaneo: cambia la DB; el ticker (20 s) la captura.
AUCTIONATOR_PRICE_DATABASE['PvP']['2589'].h[2501] = 150
AUCTIONATOR_PRICE_DATABASE['PvP']['2589'].m = 150
scripts['OnUpdate'](nil, 21)
eq(L.decodeObs(WoWForeverBridgeDB.entries[day].items['2589']).hi, 150, 'ticker captura escaneo')

-- Mismo estado: el ticker no duplica trabajo (sin cambio de huella).
local atBefore = WoWForeverBridgeDB.entries[day].at
scripts['OnUpdate'](nil, 21)
eq(WoWForeverBridgeDB.entries[day].at, atBefore, 'ticker sin cambios no re-fusiona')

-- Cierre de AH: captura final aunque la huella no cambie (force).
nowValue = nowValue + 10
scripts['OnEvent'](nil, 'AUCTION_HOUSE_CLOSED')
eq(WoWForeverBridgeDB.entries[day].at, nowValue, 'cierre AH captura final')

-- Nuevo día de reloj: entrada nueva; la vieja se conserva (histórico).
nowValue = nowValue + 86400
AUCTIONATOR_PRICE_DATABASE['PvP']['2589'].h[2502] = 120
scripts['OnUpdate'](nil, 21)
ok(WoWForeverBridgeDB.entries[day + 1] ~= nil, 'nuevo día crea entrada nueva')
ok(WoWForeverBridgeDB.entries[day] ~= nil, 'día anterior se conserva en el diario')

-- /wfb days y purge.
SlashCmdList['WOWFOREVERBRIDGE']('days 7')
eq(WoWForeverBridgeDB.retentionDays, 7, '/wfb days fija retención')
SlashCmdList['WOWFOREVERBRIDGE']('purge')
ok(next(WoWForeverBridgeDB.entries) == nil, '/wfb purge vacía el diario')

-- DB ausente o versión desconocida: no rompe, no captura.
AUCTIONATOR_PRICE_DATABASE = nil
scripts['OnUpdate'](nil, 21)
scripts['OnEvent'](nil, 'PLAYER_LOGOUT')
ok(true, 'sin DB el puente no revienta')
AUCTIONATOR_PRICE_DATABASE = { __dbversion = 99 }
scripts['OnUpdate'](nil, 21)
ok(true, 'versión desconocida se ignora')

-- ===== Personaje.lua (captura SimC) =====
events, scripts = {}, {}
_G.SimulationcraftAPI = {
  GetSimcProfile = function(_, debug, noBags, showMerchant)
    assert(debug == false and noBags == true and showMerchant == false, 'GetSimcProfile args (debug/noBags/showMerchant)')
    return 'hunter="T"\nlevel=30\nrace=human\nserver=reino\nspec=unknown\n# Checksum: x\n', nil
  end,
}
local simcCalls = 0
local realGet = SimulationcraftAPI.GetSimcProfile
SimulationcraftAPI.GetSimcProfile = function(...)
  simcCalls = simcCalls + 1
  return realGet(...)
end
dofile('addon/WoWForeverBridge/Personaje.lua')
ok(events['PLAYER_ENTERING_WORLD'] and events['PLAYER_LOGOUT'] and events['PLAYER_QUITING'], 'Personaje registra eventos')
ok(type(SlashCmdList['WOWFOREVERBRIDGE2']) == 'function', 'Personaje registra /wfbp')

scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
ok(type(WoWForeverBridgeDB.personagem) == 'table', 'PEW captura export')
eq(WoWForeverBridgeDB.personagem.capturado, nowValue, 'personagem capturado=now')
eq(WoWForeverBridgeDB.personagem.origem, 'addon', 'personagem origem')
ok(WoWForeverBridgeDB.personagem.simc:find('level=30', 1, true) ~= nil, 'simc contiene level=30')
local calls1 = simcCalls

nowValue = nowValue + 60
scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
eq(simcCalls, calls1, 'throttle 300s no recaptura')

SlashCmdList['WOWFOREVERBRIDGE2']('personagem')
eq(simcCalls, calls1 + 1, '/wfbp personagem fuerza captura')

-- API que lanza error: se conserva el último export bueno y se registra o erro.
SimulationcraftAPI.GetSimcProfile = function() error('boom simc') end
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_LOGOUT')
ok(WoWForeverBridgeDB.personagem.simc:find('level=30', 1, true) ~= nil, 'export bueno se conserva tras erro')
ok(type(WoWForeverBridgeDB.personagemErro) == 'table', 'personagemErro registrado')
eq(WoWForeverBridgeDB.personagemErro.capturado, nowValue, 'personagemErro capturado=now')
ok(tostring(WoWForeverBridgeDB.personagemErro.erro):find('boom', 1, true) ~= nil, 'personagemErro mensaje')

-- SimC devolviendo erro na 2a saida: também vai p/ personagemErro.
SimulationcraftAPI.GetSimcProfile = function() return nil, 'spec no escolhida' end
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_QUITING')
eq(WoWForeverBridgeDB.personagemErro.erro, 'spec no escolhida', 'erro da API de 2a saida')
ok(WoWForeverBridgeDB.personagem.simc:find('level=30', 1, true) ~= nil, 'export bom segue intacto')

-- SimulationcraftAPI ausente: silencio, sem erro novo, sem quebrar.
_G.SimulationcraftAPI = nil
local erroAntes = WoWForeverBridgeDB.personagemErro.capturado
SlashCmdList['WOWFOREVERBRIDGE2']('simc')
eq(WoWForeverBridgeDB.personagemErro.capturado, erroAntes, 'sem API nao grava erro novo')
ok(true, 'sem SimulationcraftAPI no revienta')

-- ===== Pawn.lua (captura de escala Pawn) =====
events, scripts = {}, {}
_G.UnitClass = function() return 'Cazador', 'Cazador', 3 end
_G.VgerCore = { SpecsExist = true }
_G.GetSpecialization = function() return 2 end
_G.PawnCommon = {
  Scales = {
    ['"Classic":HUNTER1'] = { LocalizedName = 'Hunter: BM', Provider = 'Classic', ProviderActive = true, ClassID = 3, SpecID = 1, Role = 'DAMAGER',
      Values = { Agility = 1.4, Strength = 1, Aninhada = { x = 1 }, Texto = 'no' } },
    ['"Classic":HUNTER2'] = { LocalizedName = 'Hunter: MM', Provider = 'Classic', ProviderActive = true, ClassID = 3, SpecID = 2, Role = 'DAMAGER',
      Values = { Agility = 1.5, Crit = 0.8 } },
    ['"Classic":MAGE1'] = { LocalizedName = 'Mage', Provider = 'Classic', ProviderActive = true, ClassID = 8, SpecID = 1, Role = 'DAMAGER' },
  },
}
_G.PawnGetAllStatValues = function(nome) return PawnCommon.Scales[nome] and PawnCommon.Scales[nome].Values or nil end
_G.PawnGetInventoryItemValues = function()
  return { { '"Classic":HUNTER2', 12.5, 0, 'Hunter: MM' }, { '"Classic":HUNTER2', 8, 0, nil } }, 2, 33
end
dofile('addon/WoWForeverBridge/Pawn.lua')
ok(events['PLAYER_ENTERING_WORLD'] and events['PLAYER_LOGOUT'] and events['PLAYER_QUITING'], 'Pawn registra eventos')
ok(events['PLAYER_LEAVING_WORLD'], 'Pawn registra PLAYER_LEAVING_WORLD (antes del logout)')
ok(type(scripts['OnUpdate']) == 'function', 'Pawn registra OnUpdate para reintentar el equipo')
ok(type(SlashCmdList['WOWFOREVERBRIDGE3']) == 'function', 'Pawn registra /wfbpawn')
ok(type(SlashCmdList['WOWFOREVERBRIDGE2']) == 'function', 'Pawn mantém /wfbp (wrapper)')

scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
local pw = WoWForeverBridgeDB.pawn
ok(type(pw) == 'table', 'PEW captura pawn')
eq(pw.v, 1, 'pawn v=1')
eq(pw.origem, 'addon', 'pawn origem')
eq(pw.escala, '"Classic":HUNTER2', 'pawn prefere SpecID=2 (GetSpecialization)')
eq(pw.localized, 'Hunter: MM', 'pawn localized')
eq(pw.pesos.Agility, 1.5, 'pawn peso Agility')
eq(pw.pesos.Crit, 0.8, 'pawn peso Crit')
eq(pw.pesos.Aninhada, nil, 'pawn descarta sub-tabela')
eq(pw.pesos.Texto, nil, 'pawn descarta no-numérico')
eq(pw.equipo.ilvl, 33, 'pawn ilvl')
eq(pw.equipo.valores[1].valor, 12.5, 'pawn valor de escala')
eq(pw.equipo.valores[1].escala, '"Classic":HUNTER2', 'pawn escala do valor')
eq(pw.truncado, false, 'pawn sin truncado')
eq(pw.capturado, nowValue, 'pawn capturado=now')
ok(type(pw.candidatas) == 'table' and #pw.candidatas <= 3, 'pawn candidatas <=3')
eq(WoWForeverBridgeDB.pawnErro, nil, 'pawnErro limpo tras captura boa')

-- /wfbpawn fuerza recaptura; /wfbp pawn também (wrapper).
nowValue = nowValue + 400
SlashCmdList['WOWFOREVERBRIDGE3']('pawn')
eq(WoWForeverBridgeDB.pawn.capturado, nowValue, '/wfbpawn fuerza captura')
nowValue = nowValue + 400
SlashCmdList['WOWFOREVERBRIDGE2']('pawn')
eq(WoWForeverBridgeDB.pawn.capturado, nowValue, '/wfbp pawn fuerza captura')

-- /wfbp personagem segue intacto (delega al handler original).
_G.SimulationcraftAPI = { GetSimcProfile = function() return 'level=30\n', nil end }
nowValue = nowValue + 400
SlashCmdList['WOWFOREVERBRIDGE2']('personagem')
ok(type(WoWForeverBridgeDB.personagem) == 'table', '/wfbp personagem sigue funcionando')

-- pcall que falla: conserva la captura buena y registra pawnErro.
_G.UnitClass = function() error('boom unitclass') end
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_QUITING')
ok(type(WoWForeverBridgeDB.pawn) == 'table' and WoWForeverBridgeDB.pawn.capturado ~= nowValue, 'captura boa de pawn se conserva tras erro')
ok(type(WoWForeverBridgeDB.pawnErro) == 'table', 'pawnErro registrado')
ok(tostring(WoWForeverBridgeDB.pawnErro.erro):find('boom', 1, true) ~= nil, 'pawnErro mensaje')
_G.UnitClass = function() return 'Cazador', 'Cazador', 3 end

-- Regresión: Pawn se apaga al salir (PawnOnLogout -> PawnUnitializePlugins deja
-- ProviderActive y Values en nil). Antes eso grababa "sem escala para classID 3"
-- en cada logout y el plugin lo mostraba como fallo permanente.
local function apagarPawn()
  for _, escala in pairs(PawnCommon.Scales) do
    if escala.Provider then escala.ProviderActive = nil; escala.Values = nil end
  end
end
local function ligarPawn()
  PawnCommon.Scales['"Classic":HUNTER1'].ProviderActive = true
  PawnCommon.Scales['"Classic":HUNTER1'].Values = { Agility = 1.4, Strength = 1 }
  PawnCommon.Scales['"Classic":HUNTER2'].ProviderActive = true
  PawnCommon.Scales['"Classic":HUNTER2'].Values = { Agility = 1.5, Crit = 0.8 }
  PawnCommon.Scales['"Classic":MAGE1'].ProviderActive = true
end

local capturaAntes = WoWForeverBridgeDB.pawn.capturado
WoWForeverBridgeDB.pawnErro = nil
apagarPawn()
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_LOGOUT')
eq(WoWForeverBridgeDB.pawn.capturado, capturaAntes, 'logout con Pawn apagado no recaptura')
eq(WoWForeverBridgeDB.pawnErro, nil, 'logout con Pawn apagado no graba error falso')
ok(type(WoWForeverBridgeDB.pawn) == 'table', 'captura buena sobrevive al logout')

nowValue = nowValue + 400
SlashCmdList['WOWFOREVERBRIDGE3']('pawn')
eq(WoWForeverBridgeDB.pawnErro, nil, '/wfbpawn con Pawn apagado tampoco inventa error')
eq(WoWForeverBridgeDB.pawn.capturado, capturaAntes, '/wfbpawn con Pawn apagado no recaptura')

-- Con Pawn vivo, PLAYER_LEAVING_WORLD sí es la captura final (antes del apagado).
ligarPawn()
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_LEAVING_WORLD')
eq(WoWForeverBridgeDB.pawn.capturado, nowValue, 'PLAYER_LEAVING_WORLD captura con Pawn vivo')
eq(WoWForeverBridgeDB.pawn.escala, '"Classic":HUNTER2', 'captura final respeta la spec activa')

-- Error real (Pawn vivo, ninguna escala con el ClassID): se declara con contexto.
_G.UnitClass = function() return 'X', 'X', 99 end
nowValue = nowValue + 400
SlashCmdList['WOWFOREVERBRIDGE3']('pawn')
ok(type(WoWForeverBridgeDB.pawnErro) == 'table', 'Pawn vivo sin escala sí registra error')
ok(tostring(WoWForeverBridgeDB.pawnErro.erro):find('classID 99', 1, true) ~= nil, 'el error real declara el classID')
ok(tostring(WoWForeverBridgeDB.pawnErro.erro):find('escalas=', 1, true) ~= nil, 'el error real incluye el conteo de escalas')
eq(WoWForeverBridgeDB.pawn.capturado, nowValue - 400, 'un error real no pisa la captura buena')
_G.UnitClass = function() return 'Cazador', 'Cazador', 3 end

-- Reintento del equipo: en PEW Pawn devuelve ilvl sin valores (datos de ítem sin
-- cachear). Un reintento a los 45 s los recupera; nunca entra en bucle.
local inventarioBom = _G.PawnGetInventoryItemValues
_G.PawnGetInventoryItemValues = function() return {}, 0, 33 end
nowValue = nowValue + 400
scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
eq(#WoWForeverBridgeDB.pawn.equipo.valores, 0, 'PEW temprano: equipo con ilvl y sin valores')
_G.PawnGetInventoryItemValues = inventarioBom
local capturadoCedo = WoWForeverBridgeDB.pawn.capturado
nowValue = nowValue + 21
scripts['OnUpdate'](nil, 21)
eq(WoWForeverBridgeDB.pawn.capturado, capturadoCedo, 'OnUpdate no captura antes del plazo')
nowValue = nowValue + 30
scripts['OnUpdate'](nil, 30)
ok(WoWForeverBridgeDB.pawn.capturado > capturadoCedo, 'el reintento recaptura pasado el plazo')
ok(#WoWForeverBridgeDB.pawn.equipo.valores > 0, 'el reintento recupera los valores del equipo')
local capturadoRetry = WoWForeverBridgeDB.pawn.capturado
scripts['OnUpdate'](nil, 500)
eq(WoWForeverBridgeDB.pawn.capturado, capturadoRetry, 'sin equipo incompleto ya no reintenta')

-- PawnCommon ausente: silencio, sem erro novo, sem quebrar.
_G.PawnCommon = nil
local erroAntes = WoWForeverBridgeDB.pawnErro
SlashCmdList['WOWFOREVERBRIDGE3']('')
eq(WoWForeverBridgeDB.pawnErro, erroAntes, 'sem PawnCommon nao grava erro novo')
ok(true, 'sem PawnCommon no revienta')

-- ===== Cosecha del catálogo de stats: lógica pura (sin API) =====

-- idsDaFonte: solo claves decimales positivas; ASC, sin duplicados.
local idsFonte = L.idsDaFonte({ version = 2, ['2589'] = {}, [1000] = {}, ['1000'] = {},
  ['12345:0:0:0'] = {}, abc = {}, ['0'] = {} })
eq(#idsFonte, 2, 'idsDaFonte cuenta solo ids numéricos')
eq(idsFonte[1], 1000, 'idsDaFonte ASC (primero)')
eq(idsFonte[2], 2589, 'idsDaFonte ASC (segundo)')
eq(#L.idsDaFonte(nil), 0, 'idsDaFonte nil -> vacío')
eq(#L.idsDaFonte({ version = 2 }), 0, 'idsDaFonte sin ids -> vacío')

-- loteColheita: cursor ASC, salta resueltos, acota por maxLote y da una vuelta.
local idsSeq = { 10, 20, 30, 40, 50 }
local lote = L.loteColheita(idsSeq, 0, {}, 2)
eq(#lote.ids, 2, 'lote respeta maxLote')
eq(lote.ids[1], 10, 'lote empieza en el menor'); eq(lote.ids[2], 20, 'lote sigue ASC')
eq(lote.cursor, 20, 'lote avanza cursor al último intentado')
eq(lote.volta, false, 'lote sin vuelta a mitad de lista')
local res2 = { [10] = { i = 1 }, [20] = { i = 1 } }
local lote2 = L.loteColheita(idsSeq, 0, res2, 2)
eq(lote2.ids[1], 30, 'lote salta ids ya resueltos'); eq(lote2.cursor, 40, 'lote salta pero avanza cursor')
local lote3 = L.loteColheita(idsSeq, 40, res2, 5)
eq(lote3.volta, true, 'lote marca vuelta al llegar al final')
eq(lote3.ids[1], 50, 'lote sirve el último pendiente antes de envolver')
local vistos, dup = {}, false
for i = 1, #lote3.ids do
  if vistos[lote3.ids[i]] then dup = true end
  vistos[lote3.ids[i]] = true
end
ok(not dup, 'lote no repite ids en la misma vuelta')
local loteCheio = L.loteColheita(idsSeq, 0, { [10] = {}, [20] = {}, [30] = {}, [40] = {}, [50] = {} }, 100)
eq(#loteCheio.ids, 0, 'lote sin pendientes -> vacío')
eq(loteCheio.volta, false, 'pase completo sin pendientes no envuelve: deja el cursor al final')
eq(loteCheio.cursor, 50, 'pase completo sin pendientes deja el cursor al final')
local loteEnvol = L.loteColheita(idsSeq, 50, { [10] = {}, [20] = {}, [30] = {}, [40] = {}, [50] = {} }, 100)
eq(loteEnvol.volta, true, 'lote ya en el final envuelve para reintentar')
eq(#loteEnvol.ids, 0, 'envolver sin pendientes no sirve ids')
eq(#L.loteColheita({}, 0, {}, 10).ids, 0, 'lote con fuente vacía -> vacío')
eq(#L.loteColheita(idsSeq, 0, {}, 0).ids, 0, 'lote con maxLote 0 -> vacío')

-- podarCatalogo: quita lo que ya no está en la fuente.
local itensPoda = { [10] = { k = {} }, [20] = { k = {} }, [30] = { k = {} } }
eq(L.podarCatalogo(itensPoda, { 10, 30 }), 1, 'podarCatalogo poda un ítem ausente')
ok(itensPoda[20] == nil and itensPoda[10] ~= nil, 'podarCatalogo respeta la fuente')
eq(L.podarCatalogo({}, { 1 }), 0, 'podarCatalogo vacío no poda nada')

-- normalizarStats: ordena, descarta 0/no numérico y redondea a 2 decimales.
local norm, trNorm = L.normalizarStats({ ITEM_MOD_STAMINA_SHORT = 12, ITEM_MOD_AGILITY_SHORT = 8.333,
  ITEM_MOD_X_SHORT = 0, Texto = 'no', Sub = {} })
eq(norm.ITEM_MOD_STAMINA_SHORT, 12, 'normalizarStats entero')
eq(norm.ITEM_MOD_AGILITY_SHORT, 8.33, 'normalizarStats redondea a 2 decimales')
eq(norm.ITEM_MOD_X_SHORT, nil, 'normalizarStats descarta 0')
eq(norm.Texto, nil, 'normalizarStats descarta no numérico')
eq(norm.Sub, nil, 'normalizarStats descarta sub-tabla')
eq(trNorm, false, 'normalizarStats sin truncado')
local normTrunc, trSi = L.normalizarStats({ B = 1, A = 2, C = 3 }, 2)
eq(trSi, true, 'normalizarStats marca truncado')
eq(normTrunc.A, 2, 'normalizarStats truncado conserva orden alfabético')
eq(normTrunc.C, nil, 'normalizarStats truncado corta el resto')
local normNada, trNada = L.normalizarStats(nil, 40)
eq(next(normNada), nil, 'normalizarStats nil -> vacío'); eq(trNada, false, 'normalizarStats nil sin truncado')

-- ensureCatalogo: corrupción nunca rompe.
local catNovo = L.ensureCatalogo(nil)
eq(catNovo.v, 1, 'ensureCatalogo crea v=1'); ok(type(catNovo.itens) == 'table', 'ensureCatalogo crea itens')
local catRoto = L.ensureCatalogo({ v = 1, itens = 'x', cursor = -5, volta = 'x' })
ok(type(catRoto.itens) == 'table', 'ensureCatalogo arregla itens')
eq(catRoto.cursor, 0, 'ensureCatalogo arregla cursor'); eq(catRoto.volta, 0, 'ensureCatalogo arregla volta')

-- ===== Cosecha del catálogo de stats: pegamento con API mockeada =====
events, scripts = {}, {}
_G.PawnCommon = {
  Scales = {
    ['"Classic":HUNTER1'] = { LocalizedName = 'Hunter: BM', Provider = 'Classic', ProviderActive = true,
      ClassID = 3, SpecID = 1, Role = 'DAMAGER', Values = { Agility = 1.4, Stamina = 0.2 } },
  },
}
_G.UnitClass = function() return 'Cazador', 'Cazador', 3 end
_G.GetSpecialization = function() return 1 end
_G.PawnGetAllStatValues = function(nome) return PawnCommon.Scales[nome] and PawnCommon.Scales[nome].Values or nil end
_G.PawnGetInventoryItemValues = function() return { { '"Classic":HUNTER1', 9.5, 0, 'Hunter: BM' } }, 1, 40 end
-- C_Item mockeado: 2001 y 2002 cacheados, 2003 no (GetItemInfo nil).
_G.C_Item = {
  GetItemInfo = function(arg)
    local id = tonumber(arg) or tonumber(string.match(tostring(arg), '^item:(%d+)$') or '')
    if id == 2001 or id == 2002 then
      return 'Ítem ' .. id, '|Hitem:' .. id .. ':0:0:0|h[x]|h', 3, 40, 30
    end
    return nil
  end,
  GetItemInfoInstant = function(link)
    local id = tonumber(string.match(tostring(link), 'item:(%d+)') or '')
    return id, 'x', 'x', 'INVTYPE_CHEST', 'icon', 4, 3
  end,
  GetDetailedItemLevelInfo = function(link)
    local id = tonumber(string.match(tostring(link), 'item:(%d+)') or '')
    return id == 2001 and 40 or 44
  end,
  GetItemStats = function(link)
    local id = tonumber(string.match(tostring(link), 'item:(%d+)') or '')
    if id == 2001 then return { ITEM_MOD_STAMINA_SHORT = 10, ITEM_MOD_AGILITY_SHORT = 5, SinPeso = 1 } end
    if id == 2002 then return { ITEM_MOD_AGILITY_SHORT = 12 } end
    return nil
  end,
}
_G.GetInventoryItemLink = function(_, slot)
  if slot == 5 then return '|Hitem:2002:0:0:0|h[x]|h' end
  return nil
end
_G.AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, ['PvP'] = { version = 2,
  ['2001'] = { m = 100, h = { [2501] = 100 } },
  [2002] = { m = 90, h = { [2501] = 90 } },
  ['2003'] = { m = 80, h = { [2501] = 80 } } } }
WoWForeverBridgeDB.pawnCatalogo = nil
dofile('addon/WoWForeverBridge/Pawn.lua')
SlashCmdList['WOWFOREVERBRIDGE3']('catalogo')
local cat = WoWForeverBridgeDB.pawnCatalogo
ok(type(cat) == 'table', '/wfbpawn catalogo crea pawnCatalogo')
eq(cat.v, 1, 'pawnCatalogo v=1'); eq(cat.fonte, 3, 'pawnCatalogo cuenta ids de la fuente')
eq(cat.resolvidos, 2, 'pawnCatalogo resuelve los cacheados')
eq(cat.pendentes, 1, 'pawnCatalogo declara el pendiente no cacheado')
ok(cat.itens[2003] == nil, 'ítem no cacheado no inventa stats')
eq(cat.itens[2001].i, 40, 'cosecha ilvl de 2001')
eq(cat.itens[2001].l, 'INVTYPE_CHEST', 'cosecha equipLoc')
eq(cat.itens[2001].c, 4, 'cosecha classID'); eq(cat.itens[2001].s, 3, 'cosecha subClassID')
eq(cat.itens[2001].k.ITEM_MOD_STAMINA_SHORT, 10, 'cosecha stat crudo')
eq(cat.itens[2001].k.SinPeso, 1, 'cosecha conserva stats sin peso conocido (el plugin decide)')
eq(cat.itens[2002].i, 44, 'ilvl real desde GetDetailedItemLevelInfo')
eq(cat.itens[2002].id, 2002, 'cosecha guarda el itemID')
eq(cat.colhido, nowValue, 'cosecha marca colhido')
eq(cat.cursor, 2003, 'cosecha avanza el cursor')
ok(WoWForeverBridgeDB.pawnCatalogo.itens[2001] ~= nil, 'segundo ciclo conserva lo ya cosechado')

-- /wfbp catalogo también cosecha (wrapper) y repite sin duplicar.
local antesCiclo = cat.ciclo
SlashCmdList['WOWFOREVERBRIDGE2']('catalogo')
eq(WoWForeverBridgeDB.pawnCatalogo.ciclo, antesCiclo + 1, '/wfbp catalogo cuenta un ciclo nuevo')
eq(WoWForeverBridgeDB.pawnCatalogo.resolvidos, 2, 'repetir cosecha no duplica ítems')

-- Sin API de stats: no se inventa nada.
_G.C_Item = nil
_G.GetItemStats = nil
WoWForeverBridgeDB.pawnCatalogo = nil
events, scripts = {}, {}
dofile('addon/WoWForeverBridge/Pawn.lua')
SlashCmdList['WOWFOREVERBRIDGE3']('catalogo')
eq(WoWForeverBridgeDB.pawnCatalogo, nil, 'sin API de stats no se crea catálogo')

-- Equipo por slot: se captura junto a la escala (delta contra lo equipado).
_G.C_Item = {
  GetItemInfoInstant = function(link)
    local id = tonumber(string.match(tostring(link), 'item:(%d+)') or '')
    return id, 'x', 'x', 'INVTYPE_CHEST', 'icon', 4, 3
  end,
  GetDetailedItemLevelInfo = function() return 44 end,
  GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 12 } end,
}
events, scripts = {}, {}
dofile('addon/WoWForeverBridge/Pawn.lua')
scripts['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
local pwEquip = WoWForeverBridgeDB.pawn
ok(type(pwEquip.equipado) == 'table', 'captura guarda equipo por slot')
eq(pwEquip.equipado[5].id, 2002, 'equipo por slot guarda itemID del slot 5')
eq(pwEquip.equipado[5].l, 'INVTYPE_CHEST', 'equipo por slot guarda equipLoc')
eq(pwEquip.equipado[5].k.ITEM_MOD_AGILITY_SHORT, 12, 'equipo por slot guarda stats')
eq(pwEquip.equipado[1], nil, 'equipo por slot omite slots vacíos')
ok(type(pwEquip.equipo.valores) == 'table', 'equipo.valores (Pawn) sigue intacto')

-- ===== 1.4.0: formato compacto, migración, casas y tope de tamaño =====
L = WoWForeverBridgeLogic
ok(L.esClaveSimple('2589') and L.esClaveSimple(2589), 'clave simple numérica')
ok(not L.esClaveSimple('gr:15502:of the Monkey') and not L.esClaveSimple('0') and not L.esClaveSimple('012'), 'variantes y ceros no son simples')
local enc = L.encodeObs({ d = 2525, m = 140, hi = 160, lo = 120, av = 7 })
eq(enc, '2525,140,160,120,7', 'encodeObs')
local dec = L.decodeObs(enc)
eq(dec.d, 2525, 'decodeObs d'); eq(dec.hi, 160, 'decodeObs hi'); eq(dec.av, 7, 'decodeObs av')
eq(L.decodeObs('2525,140,160,120,').av, nil, 'decodeObs av vacío = nil')
ok(L.decodeObs('2525,140,100,120,1') == nil, 'decodeObs lo>hi inválido')
ok(L.decodeObs('x') == nil and L.decodeObs(5) == nil, 'decodeObs basura')
eq(L.decodeObs({ d = 1, m = 5, hi = 5, lo = 5, av = 2 }).m, 5, 'decodeObs acepta tabla legacy')

-- mergeEntry 1.4.0: solo claves simples y observaciones desde minDay.
local e14 = { day = 2525, items = {} }
local r14 = { version = 2,
  ['2589'] = { m = 10, h = { [2525] = 10 } },
  ['2592'] = { m = 20, h = { [2520] = 20 } },
  ['gr:15502:of the Monkey'] = { m = 30, h = { [2525] = 30 } },
}
eq(L.mergeEntry(e14, r14, 1, 'PvP Horde', 2524), 1, 'merge ignora variantes y días viejos')
ok(e14.items['2592'] == nil and e14.items['gr:15502:of the Monkey'] == nil, 'merge no copia viejo ni variante')
eq(type(e14.items['2589']), 'string', 'merge guarda cadena compacta')

-- migrar: formato 1 -> 2, idempotente.
local jm = { version = 1, retentionDays = 14, entries = {
  [2525] = { day = 2525, items = {
    ['2589'] = { d = 2525, m = 10, hi = 12, lo = 9, av = 3 },
    ['2590'] = { d = 2524, m = 11, hi = 11, lo = 11 },
    ['2591'] = { d = 2510, m = 12, hi = 12, lo = 12 },
    ['g:1:30'] = { d = 2525, m = 13, hi = 13, lo = 13 },
  } } } }
eq(L.migrar(jm), 2, 'migrar quita copia vieja y variante')
eq(jm.formato, 2, 'migrar marca formato 2')
eq(L.decodeObs(jm.entries[2525].items['2589']).av, 3, 'migrar conserva y codifica')
ok(jm.entries[2525].items['2590'] ~= nil, 'migrar conserva observación de ayer')
eq(L.migrar(jm), 0, 'migrar idempotente')
eq(L.ensure(nil).formato, 2, 'diario nuevo nace en formato 2')

-- Detección de casa.
eq(L.npcIdDeGuid('Creature-0-4372-1-25-8661-0000123456'), 8661, 'npcIdDeGuid')
ok(L.npcIdDeGuid('Player-4372-0ABC') == nil and L.npcIdDeGuid(nil) == nil, 'npcIdDeGuid no criatura')
local c, m = L.casaDe(8661, nil, true); eq(c, 'Neutral', 'Beardo neutral'); eq(m, 'id+faccion', 'Beardo método doble')
c, m = L.casaDe(8673, 'Horde', true); eq(c, 'Horde', 'Thathung Horda')
c, m = L.casaDe(8719, 'Alliance', true); eq(c, 'Alliance', 'Fitch Alianza')
c, m = L.casaDe(8661, 'Horde', true); ok(c == nil, 'id y facción en conflicto: sin casa'); eq(m, 'conflicto', 'método conflicto')
c, m = L.casaDe(nil, nil, true); eq(c, 'Neutral', 'subastador desconocido sin facción -> neutral'); eq(m, 'faccion', 'método facción')
c, m = L.casaDe(99999, 'Alliance', true); eq(c, 'Alliance', 'desconocido con facción')
c, m = L.casaDe(nil, nil, false); ok(c == nil, 'sin NPC ni facción legible no adivina'); eq(m, 'sin-subastador', 'método sin subastador')
c, m = L.casaDe(9858, nil, false); eq(c, 'Neutral', 'facción secreta: vale el id'); eq(m, 'id', 'método id')
eq(L.nombreRuleset(true, false, false), 'PvP', 'ruleset PvP'); eq(L.nombreRuleset(true, true, false), 'RPPvP', 'ruleset RPPvP')
eq(L.nombreRuleset(false, false, true), 'HC', 'ruleset HC'); eq(L.nombreRuleset(false, false, false), 'PvE', 'ruleset PvE')
ok(L.claseSimple(7) and L.claseSimple(0), 'clase simple: bienes comerciables, consumibles')
ok(not L.claseSimple(2) and not L.claseSimple(4) and not L.claseSimple(17) and not L.claseSimple(nil), 'armas, armaduras, mascotas y desconocido fuera')

-- observarCasa: semántica diaria por casa.
local cs = L.ensureCasas(nil)
ok(L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', 4306, 100, 20, 10), 'observar primera vez')
ok(L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', '4306', 80, 35, 20), 'observar segunda vez')
ok(L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', '4306', 90, 10, 30), 'observar tercera vez')
local sN = cs.dias[2525]['PvP|Neutral']
local oN = L.decodeCasa(sN.items['4306'])
eq(oN.m, 90, 'casa m=último'); eq(oN.lo, 80, 'casa lo=min'); eq(oN.hi, 100, 'casa hi=max')
eq(oN.av, 35, 'casa av=max'); eq(oN.n, 3, 'casa n=veces'); eq(sN.at, 30, 'casa at'); eq(sN.fj, 'Horde', 'casa facción del personaje')
L.observarCasa(cs, 2525, 'PvP', 'Horde', 'Horde', '4306', 70, 50, 40)
eq(L.decodeCasa(cs.dias[2525]['PvP|Horde'].items['4306']).m, 70, 'facción y neutral separadas')
eq(L.decodeCasa(cs.dias[2525]['PvP|Neutral'].items['4306']).m, 90, 'neutral intacta tras facción')
ok(not L.observarCasa(cs, 2525, 'PvP', 'Goblin', 'Horde', '4306', 70, 1, 1), 'casa inválida rechazada')
ok(not L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', 'gr:1:x', 70, 1, 1), 'variante rechazada')
ok(not L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', '4306', 0, 1, 1), 'precio 0 rechazado')
ok(L.observarCasa(cs, 2525, 'PvP', 'Neutral', 'Horde', '4307', 55.9, nil, 1), 'cantidad ausente vale 0')
eq(L.decodeCasa(sN.items['4307']).m, 55, 'precio fraccionario se trunca')
ok(L.decodeCasa('1,2,1,0,1') == nil and L.decodeCasa('1,1,1,0,0') == nil, 'decodeCasa inválido')

local acc = {}
L.acumular(acc, 4306, 1000, 10); L.acumular(acc, 4306, 450, 5); L.acumular(acc, 4306, 0, 5); L.acumular(acc, 4306, 100, 0)
eq(acc[4306][1], 90, 'acumular mínimo unitario'); eq(acc[4306][2], 15, 'acumular unidades')

cs.dias[2500] = { ['PvP|Neutral'] = { grupo = 'PvP', casa = 'Neutral', items = { ['1'] = '1,1,1,1,1' } } }
eq(L.podarCasas(cs, 2525, 14), 1, 'podarCasas por retención'); ok(cs.dias[2500] == nil and cs.dias[2525] ~= nil, 'podarCasas conserva recientes')

-- Tope de tamaño: quita días viejos de ambos bloques, nunca el de hoy.
local jt = L.ensure(nil)
for d = 2520, 2525 do
  jt.entries[d] = { day = d, at = 1, realm = 'PvP Horde', items = {} }
  for k = 1, 10 do jt.entries[d].items[tostring(k)] = d .. ',1,1,1,1' end
end
jt.casas = L.ensureCasas(nil)
for d = 2519, 2525 do
  jt.casas.dias[d] = { ['PvP|Neutral'] = { grupo = 'PvP', casa = 'Neutral', items = {} } }
  for k = 1, 10 do jt.casas.dias[d]['PvP|Neutral'].items[tostring(k)] = '1,1,1,1,1' end
end
eq(L.contarObservaciones(jt), 130, 'contarObservaciones')
eq(L.podarPorTamano(jt, 2525, 60), 4, 'podarPorTamano quita los días más viejos')
ok(jt.casas.dias[2519] == nil and jt.entries[2520] == nil and jt.casas.dias[2520] == nil and jt.entries[2522] == nil, 'podarPorTamano quita de ambos bloques')
ok(jt.entries[2525] ~= nil and jt.casas.dias[2525] ~= nil, 'podarPorTamano conserva el día en curso')
eq(L.podarPorTamano(jt, 2525, 1), 2, 'podarPorTamano se detiene en el día en curso')
ok(jt.entries[2525] ~= nil, 'día en curso nunca se poda')

-- ===== Pegamento 1.4.0 con la casa de subastas simulada =====
local ev2, sc2 = {}, {}
_G.CreateFrame = function()
  local f = {}
  function f:RegisterEvent(e) ev2[e] = true end
  function f:SetScript(h, fn) sc2[h] = fn end
  return f
end
local SECRETO = {}
_G.issecretvalue = function(v) return v == SECRETO end
local npc = { existe = true, guid = 'Creature-0-1-1-1-8661-00001', faccion = nil }
_G.UnitExists = function(u) if u == 'npc' then return npc.existe end return true end
_G.UnitGUID = function(u) if u == 'npc' then return npc.guid end return nil end
_G.UnitFactionGroup = function(u) if u == 'player' then return 'Horde' end return npc.faccion end
_G.RegionalUniqueNamesEnabled = function() return true end
_G.Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
_G.C_GameRules = { IsGameRuleActive = function(r) return r == 1 end }
_G.C_Item = { GetItemInfoInstant = function(id)
  if id == 2589 or id == 4306 then return id, 'Tradeskill', 'Cloth', '', 1, 7, 5 end
  if id == 15502 then return id, 'Armor', 'Leather', 'INVTYPE_FEET', 1, 4, 2 end
  return nil
end }
local browse = {}
local replicaInfo = {}
_G.C_AuctionHouse = {
  GetBrowseResults = function() return browse end,
  HasFullBrowseResults = function() return true end,
  GetCommoditySearchResultInfo = function(id, i) if id == 2589 and i == 1 then return { unitPrice = 77 } end end,
  GetCommoditySearchResultsQuantity = function() return 400 end,
  GetNumItemSearchResults = function() return 2 end,
  GetItemSearchResultInfo = function(_, i) return ({ { buyoutAmount = 500, quantity = 1 }, { buyoutAmount = 900, quantity = 3 } })[i] end,
  GetItemSearchResultsQuantity = function() return 4 end,
  GetNumReplicateItems = function() return #replicaInfo end,
  GetReplicateItemInfo = function(i) local r = replicaInfo[i + 1]; return nil, nil, r[1], 1, true, 1, nil, 0, 0, r[2], 0, nil, nil, nil, nil, 0, r[3], true end,
}
nowValue = 1577836800 + 86400 * 2525 + 3600
_G.WoWForeverBridgeDB = nil
_G.AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, ['PvP Horde'] = { version = 2, ['2589'] = { m = 140, h = { [2525] = 140 } } } }
dofile('addon/WoWForeverBridge/Bridge.lua')
ok(ev2['AUCTION_HOUSE_SHOW'] and ev2['REPLICATE_ITEM_LIST_UPDATE'] and ev2['COMMODITY_SEARCH_RESULTS_UPDATED'], 'registra eventos de la casa')
sc2['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
local hoy = L.dayOf(nowValue)

-- Resultados antes de abrir la casa: no se anotan (casa desconocida).
browse = { { itemKey = { itemID = 4306, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 50, totalQuantity = 9 } }
sc2['OnEvent'](nil, 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
ok(WoWForeverBridgeDB.casas == nil or next(WoWForeverBridgeDB.casas.dias) == nil, 'sin casa abierta no anota')

-- Casa neutral (Beardo, sin facción).
sc2['OnEvent'](nil, 'AUCTION_HOUSE_SHOW')
eq(WoWForeverBridgeDB.casas.ultima.casa, 'Neutral', 'detecta casa neutral')
eq(WoWForeverBridgeDB.casas.ultima.grupo, 'PvP', 'grupo por reglas como Auctionator')
eq(WoWForeverBridgeDB.casas.ultima.npc, 8661, 'guarda el subastador como evidencia')
browse = {
  { itemKey = { itemID = 4306, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 50, totalQuantity = 9 },
  { itemKey = { itemID = 15502, itemLevel = 20, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 999, totalQuantity = 1 },
  { itemKey = { itemID = 2589, itemLevel = 0, itemSuffix = 7, battlePetSpeciesID = 0 }, minPrice = 5, totalQuantity = 1 },
}
sc2['OnEvent'](nil, 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
local slotN = WoWForeverBridgeDB.casas.dias[hoy]['PvP|Neutral']
eq(L.decodeCasa(slotN.items['4306']).m, 50, 'anota resultado de búsqueda en neutral')
ok(slotN.items['15502'] == nil, 'equipo no se anota'); ok(slotN.items['2589'] == nil, 'ítem con sufijo no se anota')
eq(slotN.fj, 'Horde', 'anota la facción del personaje')
sc2['OnEvent'](nil, 'AUCTION_HOUSE_BROWSE_RESULTS_ADDED', { { itemKey = { itemID = 4306, itemSuffix = 0 }, minPrice = 45, totalQuantity = 12 } })
eq(L.decodeCasa(slotN.items['4306']).lo, 45, 'resultados añadidos se anotan')
-- Una búsqueda resumida grande (p. ej. una categoría entera) no es un escaneo completo.
browse = {}
for i = 1, 600 do browse[i] = { itemKey = { itemID = 4306, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, minPrice = 45, totalQuantity = 1 } end
sc2['OnEvent'](nil, 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
eq(slotN.c, nil, 'búsqueda resumida de 600 resultados no marca la casa como escaneada entera')
sc2['OnEvent'](nil, 'COMMODITY_SEARCH_RESULTS_UPDATED', 2589)
local o2589 = L.decodeCasa(slotN.items['2589'])
eq(o2589.m, 77, 'búsqueda de mercancía: precio unitario'); eq(o2589.av, 400, 'búsqueda de mercancía: unidades')
sc2['OnEvent'](nil, 'ITEM_SEARCH_RESULTS_UPDATED', { itemID = 4306, itemSuffix = 0, battlePetSpeciesID = 0 })
eq(L.decodeCasa(slotN.items['4306']).m, 500, 'búsqueda de ítem: buyoutAmount ya es por unidad (no se divide)')
ok(L.decodeCasa(slotN.items['4306']).av >= 4, 'búsqueda de ítem: unidades (máximo del día)')

-- Escaneo completo en tandas.
replicaInfo = {}
for i = 1, 1200 do replicaInfo[i] = { 2, 2000 + i, 4306 } end
replicaInfo[1201] = { 1, 5000, 15502 }
sc2['OnEvent'](nil, 'REPLICATE_ITEM_LIST_UPDATE')
sc2['OnUpdate'](nil, 0.01); sc2['OnUpdate'](nil, 0.01)
local antes = L.decodeCasa(slotN.items['4306']).n
sc2['OnUpdate'](nil, 0.01)
local despues = L.decodeCasa(slotN.items['4306'])
eq(despues.n, antes + 1, 'escaneo completo anota al terminar las tandas')
eq(despues.m, 1000, 'escaneo completo: mínimo unitario'); eq(despues.av, 2400, 'escaneo completo: unidades')
eq(slotN.c, 1, 'escaneo completo marca el día')

-- Cerrar y abrir la casa de la Horda.
sc2['OnEvent'](nil, 'AUCTION_HOUSE_CLOSED')
npc.guid = 'Creature-0-1-1-1-8673-00002'; npc.faccion = 'Horde'
sc2['OnEvent'](nil, 'AUCTION_HOUSE_SHOW')
eq(WoWForeverBridgeDB.casas.ultima.casa, 'Horde', 'detecta casa de la Horda')
sc2['OnEvent'](nil, 'COMMODITY_SEARCH_RESULTS_UPDATED', 2589)
eq(L.decodeCasa(WoWForeverBridgeDB.casas.dias[hoy]['PvP|Horde'].items['2589']).m, 77, 'anota en la casa de la Horda')
eq(L.decodeCasa(slotN.items['2589']).n, 1, 'la neutral no recibe lo de la Horda')
sc2['OnEvent'](nil, 'AUCTION_HOUSE_CLOSED')

-- Facción secreta: se usa el id; NPC ausente: no se adivina.
npc.guid = 'Creature-0-1-1-1-9857-00003'; npc.faccion = SECRETO
sc2['OnEvent'](nil, 'AUCTION_HOUSE_SHOW')
eq(WoWForeverBridgeDB.casas.ultima.casa, 'Neutral', 'facción secreta: casa por id'); eq(WoWForeverBridgeDB.casas.ultima.metodo, 'id', 'método id')
sc2['OnEvent'](nil, 'AUCTION_HOUSE_CLOSED')
npc.existe = false
sc2['OnEvent'](nil, 'AUCTION_HOUSE_SHOW')
ok(WoWForeverBridgeDB.casas.ultima.casa == nil, 'sin subastador no se adivina')
sc2['OnEvent'](nil, 'COMMODITY_SEARCH_RESULTS_UPDATED', 2589)
eq(L.decodeCasa(WoWForeverBridgeDB.casas.dias[hoy]['PvP|Horde'].items['2589']).n, 1, 'casa sin identificar no anota')
sc2['OnEvent'](nil, 'AUCTION_HOUSE_CLOSED')

-- API rota: no revienta.
_G.C_AuctionHouse.GetBrowseResults = function() error('boom') end
npc.existe = true; npc.guid = 'Creature-0-1-1-1-8661-00001'; npc.faccion = nil
sc2['OnEvent'](nil, 'AUCTION_HOUSE_SHOW')
sc2['OnEvent'](nil, 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED')
ok(true, 'API de la casa rota no revienta')
SlashCmdList['WOWFOREVERBRIDGE']('casa')
ok(chatLog[#chatLog] ~= nil, '/wfb casa responde')
sc2['OnEvent'](nil, 'PLAYER_LOGOUT')
ok(WoWForeverBridgeDB.formato == 2, 'logout deja formato 2')

-- Migración al iniciar sesión con un diario viejo.
_G.WoWForeverBridgeDB = { version = 1, retentionDays = 14, entries = {
  [hoy] = { day = hoy, at = 1, realm = 'PvP Horde', items = {
    ['2589'] = { d = 2525, m = 10, hi = 10, lo = 10 },
    ['gr:15502:of the Monkey'] = { d = 2525, m = 10, hi = 10, lo = 10 },
  } } } }
sc2['OnEvent'](nil, 'PLAYER_ENTERING_WORLD')
eq(WoWForeverBridgeDB.formato, 2, 'login migra diario viejo')
ok(WoWForeverBridgeDB.entries[hoy].items['gr:15502:of the Monkey'] == nil, 'login migra quitando variantes')
eq(type(WoWForeverBridgeDB.entries[hoy].items['2589']), 'string', 'login migra a cadena')
_G.issecretvalue = nil

print(string.format('test_bridge.lua: %d checks, %d fallos', checks, failures))
os.exit(failures == 0 and 0 or 1)
