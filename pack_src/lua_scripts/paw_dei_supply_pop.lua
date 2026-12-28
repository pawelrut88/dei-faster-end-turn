-- @@@@@@PAW_dei_supply_pop v0.1: faster end turn for Divide et Impera's supply system, same results.
--
-- Loaded from the last line of lua_scripts/supply_system_script_header.lua (DeI's header, otherwise unchanged).
-- DeI's SupplyCharGarbageCollector calls RemoveBundle(cqi, list) for every army in every supply pass: one engine call
-- for each of 32-71 supply bundles, of which an army holds one or two. Removing a bundle a force doesn't have does
-- nothing. This module keeps DeI's functions (and those of submods that replace DeI's supply files) as they are and
-- only skips such removal calls when the bundle is KNOWN to be absent:
--   * known absent = our own pass already removed it from this general's force, and no Lua code has applied it to
--     that general since (every apply_effect_bundle_to_characters_force call from any script is seen, by wrapping the
--     game interface's method);
--   * the first time a general is seen after a load, DeI's full sweep runs (bundles from before the load are unknown);
--   * a force can change general (death, replacement, merge) and Rome II gives no force id, so: when a general who
--     holds one of these bundles no longer commands a force in his faction, every "known absent" mark of that faction
--     is dropped (full sweeps again); a holder whose faction is unknown drops all marks; any use of the force-cqi
--     methods (apply/remove_effect_bundle_to/from_force) with one of these bundles switches skipping off for the
--     session.
-- Only calls made inside DeI's garbage collector are skipped; every other removal is a real engine call.
-- v0.3d (2026-12-26): a removal call is NOT a no-op when the force lacks the bundle (the "does nothing" above is wrong).
-- Rome II's MILITARY_FORCE::remove_effect_bundle (FUN_10859600) always rebuilds the force's effect list, its scoped
-- effects and the faction's economics (FUN_107c63b0 = refresh_consistent_economics_data), whether or not the bundle
-- was there (Attila checks first; Rome II doesn't). Skipping every call for a force dropped that refresh and changed a
-- treasury on a late-campaign test save (+67). The refreshes clear
-- and rebuild from the current state, so back-to-back calls with no state change between give the same result as one:
-- v0.3d makes the FIRST removal of every swept list a real call and skips only the rest (same for region sweeps).
-- Proven identical to DeI in game as a test prototype (2026-11-12). Source: https://github.com/pawelrut88/dei-faster-end-turn
-- PAW_DEI_SUPPLY_POP.status and .stats() report what happened.

local P = PAW_DEI_SUPPLY_POP
if P then return P end
P = {version = "0.3f", active = false, status = "loaded, waiting for the campaign"}
-- v0.3e (2026-12-27): the engine's own setting fast_campaign_target (ms of AI work per drawn frame during AI turns,
-- default 30; engine FUN_106c4990 / FUN_106c9870) is set to 200 through the game's Lua global CliExecute, which runs
-- a user.script.txt command. Tested in game (2026-12-27): end turns 5-6% shorter, state
-- identical to the default every turn. It overrides a fast_campaign_target line in the player's user.script.txt.
P.fast_campaign_target = 200
P.fct_status = "not set yet"
-- v0.3b: the leader-bundle skip is OFF (in game 2026-12-25 it changed Egypt's total_food in Imperator Augustus for
-- two turns, repeatable; cause not known). Kept in the code, switched by this flag, for a later test only.
P.leader_skip = false   -- must stay false: a skipped leader removal would drop the engine refresh (see v0.3d above)
PAW_DEI_SUPPLY_POP = P

-- v0.3: two more removal skips, same rule (skip only a removal of a bundle KNOWN to be absent from that force):
--  * public order: DeI's FactionLeaderStart (PublicOrder.lua, a local handler on CharacterTurnStart and
--    CharacterTurnEnd) removes "your_faction_leader" from every army twice a turn; only the faction leader's force
--    ever gets it (applied with duration 2). Known absent = a real removal (or no apply) seen this session since the
--    last apply to that general. The first removal per general after a load is always real.
--  * population: after every load DeI's ApplyRegionBundle runs RemoveRegionBundle(cqi) for each garrison: one
--    removal per region_economic_effect_bundle entry. A garrison is "complete" once DeI's full sweep ran for it in a
--    session with this module; from then on every apply/remove of those bundles is seen, so only the bundles really
--    on it are removed. The complete garrisons and their bundles are written into the save (named value
--    "paw_dsp_regb"), so the next load can skip too. A save made without this module has no record: full sweeps.
--  * any use of the force-cqi methods with one of these bundles switches all skipping off for the session.
local LEADER = "your_faction_leader"
local ldPresent, ldKnown = {}, {}       -- cqi -> true
local regPresent, regComplete = {}, {}  -- cqi -> {bundle = true}; cqi -> true
local REG, REG_list = {}, nil           -- set of region_economic_effect_bundle entries (rebuilt if the list changes)
local SAVE_KEY = "paw_dsp_regb"
local loaded_record = 0
-- v0.3c: the supply record is saved too (named value "paw_dsp_supb"), so the first end turn after a load needs no
-- full sweeps for generals already swept before the save. Same marks as in a session: known absent per general
-- (clean), applied (present), and the factions they belong to. Bundles are written as a bitmask over the sorted list
-- of tracked bundles; a record whose bundle list differs (another DeI version or supply submod) is ignored.
local SUP_KEY = "paw_dsp_supb"
local present, holderFac = {}, {}     -- cqi -> {bundle = true} applied and not removed since; cqi -> faction or nil
local clean, cleanFac = {}, {}        -- cqi -> {bundle = true} known absent; cqi -> faction
local SUPREC = {raw = nil, loaded = 0, saved = 0, ignored = nil}

local function install()
  if P.active then return true end
  local ES = package.loaded["lua_scripts.EpisodicScripting"]
  local gi = ES and ES.game_interface
  local sup = package.loaded["lua_scripts.supply_system"]
  local smt = type(sup) == "table" and getmetatable(sup)
  local G = smt and type(smt.__index) == "table" and smt.__index
  if not (gi and sup and G) then
    P.status = "not active: DeI supply not found (gi/sup/G " .. tostring(gi ~= nil) .. "/" .. tostring(sup ~= nil) ..
      "/" .. tostring(G ~= nil) .. ")"
    return false
  end

  -- where the interface's methods live (plain getmetatable may lack __index in game)
  local M = "apply_effect_bundle_to_characters_force"
  local idx
  local function has(t) return type(t) == "table" and type(rawget(t, M)) == "function" end
  local gmt = getmetatable(gi)
  local dmt = debug.getmetatable(gi)
  for _, c in ipairs({type(gmt) == "table" and rawget(gmt, "__index") or false, gmt or false,
      type(dmt) == "table" and rawget(dmt, "__index") or false, dmt or false, gi}) do
    if not idx and has(c) then idx = c end
  end
  if not idx then P.status = "not active: interface methods not found"; return false end

  -- the bundles DeI's garbage collector removes
  local LISTS, TRACK = {}, {}
  for _, name in ipairs({"supply_bundle_list", "civ_effect_bundle_list", "bar_effect_bundle_list",
      "nom_effect_bundle_list"}) do
    local l = rawget(G, name)
    if type(l) == "table" then
      LISTS[l] = name
      for _, b in ipairs(l) do TRACK[b] = true end
    end
  end

  local pop = package.loaded["lua_scripts.population"]
  local function reg_list()
    local l = (pop and rawget(pop, "region_economic_effect_bundle")) or rawget(G, "region_economic_effect_bundle")
    if type(l) == "table" and l ~= REG_list then
      REG_list = l; REG = {}
      for _, b in ipairs(l) do REG[b] = true end
    end
    return REG_list
  end
  reg_list()

  local o_start = rawget(sup, "SupplySystemStart")
  local o_sel = rawget(sup, "SupplyOnCharSelected")
  local o_gc = rawget(G, "SupplyCharGarbageCollector")
  local o_rb = rawget(G, "RemoveBundle")
  if not (o_start and o_gc and o_rb and next(LISTS)) then
    P.status = "not active: DeI supply functions missing (start/gc/rb/lists " .. tostring(o_start ~= nil) ..
      tostring(o_gc ~= nil) .. tostring(o_rb ~= nil) .. tostring(next(LISTS) ~= nil) .. ")"
    return false
  end

  -- supply record codec (v0.3c)
  do
    local order = {}
    for b in pairs(TRACK) do order[#order + 1] = b end
    table.sort(order)
    local acc = 0
    for _, b in ipairs(order) do
      for i = 1, #b do acc = (acc * 31 + b:byte(i)) % 65521 end
    end
    local sig = #order .. "-" .. acc
    local HEX = "0123456789abcdef"
    local HEXV = {}   -- digit -> value (no string.find with plain=true: it crashes the game)
    for i = 1, 16 do HEXV[HEX:sub(i, i)] = i - 1 end
    local function enc(set)
      local t = {}
      for i = 1, #order, 4 do
        local v = 0
        for j = 0, 3 do
          local b = order[i + j]
          if b and set[b] then v = v + 2 ^ j end
        end
        t[#t + 1] = HEX:sub(v + 1, v + 1)
      end
      return table.concat(t)
    end
    local function dec(h)
      local set = {}
      for n = 1, #h do
        local v = HEXV[h:sub(n, n)] or 0
        for j = 0, 3 do
          local b = order[(n - 1) * 4 + j + 1]
          if v % 2 == 1 and b then set[b] = true end
          v = math.floor(v / 2)
        end
      end
      return set
    end
    function SUPREC.encode()
      local parts = {"s1", sig}
      local keys = {}
      for k in pairs(clean) do keys[k] = true end
      for k, p in pairs(present) do if next(p) ~= nil then keys[k] = true end end
      local n = 0
      for k in pairs(keys) do
        local c, p = clean[k], present[k]
        parts[#parts + 1] = table.concat({k, cleanFac[k] or "~", holderFac[k] or "~", c and enc(c) or "-",
          p and enc(p) or "-"}, ",")
        n = n + 1
      end
      SUPREC.saved = n
      return table.concat(parts, ";")
    end
    function SUPREC.decode(s)
      local head, rsig = s:match("^(s1);([^;]+)")
      if not head then SUPREC.ignored = "format"; return end
      if rsig ~= sig then SUPREC.ignored = "bundle list " .. rsig .. " ~= " .. sig; return end
      for part in string.gmatch(s, "([^;]+)") do
        local k, cf, hf, ch, ph = part:match("^(%d+),([^,]+),([^,]+),([^,]+),([^,]+)$")
        if k then
          if ch ~= "-" then clean[k] = dec(ch); if cf ~= "~" then cleanFac[k] = cf end end
          if ph ~= "-" then present[k] = dec(ph) end
          if hf ~= "~" then holderFac[k] = hf end
          SUPREC.loaded = SUPREC.loaded + 1
        end
      end
    end
    if SUPREC.raw then local r = SUPREC.raw; SUPREC.raw = nil; SUPREC.decode(r) end
  end

  local pass, cur = nil, nil            -- current supply pass {faction, snaps}; current GC call {cqi, faction, char}
  local S = {skipped = 0, real = 0, full = 0, inval_faction = 0, inval_all = 0, unsafe = false, applies = 0,
    ld_skipped = 0, ld_real = 0, reg_skipped = 0, reg_real = 0, reg_full = 0, reg_loaded = loaded_record}
  P.S = S

  local o_apply = idx.apply_effect_bundle_to_characters_force
  local o_remove = idx.remove_effect_bundle_from_characters_force
  local o_apply_f = rawget(idx, "apply_effect_bundle_to_force")
  local o_remove_f = rawget(idx, "remove_effect_bundle_from_force")

  -- v0.3f: the API hears about an apply AFTER the engine call returned, so its listeners see the new state.
  local function applied(b, cqi, ...)
    local h = P.on_apply; if h then h(b, cqi) end   -- API (paw_dei_api.lua): army supply state
    return ...
  end
  idx.apply_effect_bundle_to_characters_force = function(self, b, cqi, ...)
    if b == LEADER then
      local k = tostring(cqi); ldPresent[k] = true; ldKnown[k] = true
    elseif REG[b] then
      local k = tostring(cqi); local p = regPresent[k]; if not p then p = {}; regPresent[k] = p end; p[b] = true
    end
    if TRACK[b] then
      local k = tostring(cqi)
      local c = clean[k]; if c then c[b] = nil end
      local p = present[k]; if not p then p = {}; present[k] = p end
      p[b] = true
      holderFac[k] = (cur and cur.cqi == k and cur.faction) or (pass and pass.faction) or nil
      S.applies = S.applies + 1
    end
    return applied(b, cqi, o_apply(self, b, cqi, ...))
  end
  idx.remove_effect_bundle_from_characters_force = function(self, b, cqi, ...)
    local h = P.on_remove; if h then h(b, cqi) end
    if b == LEADER then
      local k = tostring(cqi)
      if P.leader_skip and ldKnown[k] and not ldPresent[k] and not S.unsafe then S.ld_skipped = S.ld_skipped + 1; return end
      ldPresent[k] = nil; ldKnown[k] = true; S.ld_real = S.ld_real + 1
    elseif REG[b] then
      local p = regPresent[tostring(cqi)]; if p then p[b] = nil end
    end
    if TRACK[b] then
      local p = present[tostring(cqi)]; if p then p[b] = nil end
    end
    return o_remove(self, b, cqi, ...)
  end
  if o_apply_f then
    idx.apply_effect_bundle_to_force = function(self, b, ...)
      if TRACK[b] or b == LEADER or REG[b] then S.unsafe = true end
      return o_apply_f(self, b, ...)
    end
  end
  if o_remove_f then
    idx.remove_effect_bundle_from_force = function(self, b, ...)
      if TRACK[b] or b == LEADER or REG[b] then S.unsafe = true end
      return o_remove_f(self, b, ...)
    end
  end

  local function drop_faction(fname)
    for k, f in pairs(cleanFac) do if f == fname then clean[k] = nil; cleanFac[k] = nil end end
    S.inval_faction = S.inval_faction + 1
  end
  local function drop_all()
    clean, cleanFac = {}, {}
    S.inval_all = S.inval_all + 1
  end

  -- once per pass and faction: which generals command its forces now; holders that don't -> drop marks
  local function check_faction(char, fname)
    if not pass then return false end
    pass.snaps = pass.snaps or {}
    if pass.snaps[fname] then return true end
    local snap = {}
    local ml = char:faction():military_force_list()
    for i = 0, ml:num_items() - 1 do
      local force = ml:item_at(i)
      if force:has_general() then snap[tostring(force:general_character():cqi())] = true end
    end
    pass.snaps[fname] = snap
    local untagged, lost = {}, {}
    for k, p in pairs(present) do
      if next(p) ~= nil then
        local hf = holderFac[k]
        if hf == nil then
          if snap[k] then holderFac[k] = fname else untagged[#untagged + 1] = k end
        elseif hf == fname and not snap[k] then
          lost[#lost + 1] = k
        end
      end
    end
    if #lost > 0 then
      drop_faction(fname)
      for k in pairs(snap) do clean[k] = nil; cleanFac[k] = nil end
      for _, k in ipairs(lost) do present[k] = nil; holderFac[k] = nil end
    end
    if #untagged > 0 then
      drop_all()
      for _, k in ipairs(untagged) do present[k] = nil; holderFac[k] = nil end
    end
    return true
  end

  -- v0.3f: the context (pass, cur) is put back also when DeI's function raises an error; the error is raised again
  -- unchanged (same message). Before, an error left a stale context behind.
  local function finish(restore, ok, ...)
    restore()
    if not ok then error((...), 0) end
    return ...
  end
  local function pass_wrap(orig, faction_of)
    return function(context, ...)
      local prev = pass
      local ok, fname = pcall(faction_of, context)
      pass = {faction = ok and fname or nil}
      return finish(function() pass = prev end, pcall(orig, context, ...))
    end
  end

  sup.SupplySystemStart = pass_wrap(o_start, function(c) return c:faction():name() end)
  if o_sel then sup.SupplyOnCharSelected = pass_wrap(o_sel, function(c) return c:character():faction():name() end) end

  G.SupplyCharGarbageCollector = function(char, ...)
    local prev = cur
    local ok, k, fname = pcall(function() return tostring(char:cqi()), char:faction():name() end)
    cur = ok and {cqi = k, faction = fname, char = char} or nil
    return finish(function() cur = prev end, pcall(o_gc, char, ...))
  end

  G.RemoveBundle = function(cqi, list, ...)
    local k = tostring(cqi)
    if cur and cur.cqi == k and LISTS[list] and not S.unsafe and check_faction(cur.char, cur.faction) then
      local c = clean[k]
      if not c then c = {}; clean[k] = c; S.full = S.full + 1 end
      cleanFac[k] = cur.faction
      local p = present[k]
      for i, b in ipairs(list) do
        if i > 1 and c[b] and not (p and p[b]) then   -- v0.3d: i == 1 is always a real call (engine refresh)
          S.skipped = S.skipped + 1
        else
          gi:remove_effect_bundle_from_characters_force(b, cqi)
          c[b] = true
          S.real = S.real + 1
        end
      end
      return
    end
    return o_rb(cqi, list, ...)
  end

  local o_rrb = pop and rawget(pop, "RemoveRegionBundle")
  if o_rrb then
    pop.RemoveRegionBundle = function(cqi, ...)
      local list = reg_list()
      local k = tostring(cqi)
      if regComplete[k] and list and not S.unsafe then
        local p = regPresent[k]
        for i, b in ipairs(list) do
          if i == 1 or (p and p[b]) then   -- v0.3d: the first removal is always a real call (engine refresh)
            gi:remove_effect_bundle_from_characters_force(b, cqi); S.reg_real = S.reg_real + 1
          else
            S.reg_skipped = S.reg_skipped + 1
          end
        end
        return
      end
      local function done(...)
        regComplete[k] = true
        S.reg_full = S.reg_full + 1
        return ...
      end
      return done(o_rrb(cqi, ...))
    end
  end
  P.S = S

  local nl, nt = 0, 0
  for _ in pairs(LISTS) do nl = nl + 1 end
  for _ in pairs(TRACK) do nt = nt + 1 end
  P.active = true
  P.status = "active: " .. nl .. " lists, " .. nt .. " bundles tracked; selection wrapped " .. tostring(o_sel ~= nil) ..
    "; region bundles " .. tostring(o_rrb ~= nil and REG_list ~= nil) .. " (record from save: " .. loaded_record .. ")" ..
    "; supply record from save: " .. SUPREC.loaded .. (SUPREC.ignored and (" ignored: " .. SUPREC.ignored) or "")
  return true
end

function P.stats()
  local S = P.S
  if not S then return P.status .. " | fast_campaign_target " .. P.fct_status end
  return string.format("v%s fast_campaign_target %s | %s | skipped %d real %d full_sweeps %d inval_faction %d inval_all %d applies %d unsafe %s" ..
    " | leader skipped %d real %d | region skipped %d real %d full %d",
    P.version, P.fct_status, P.status, S.skipped, S.real, S.full, S.inval_faction, S.inval_all, S.applies, tostring(S.unsafe),
    S.ld_skipped, S.ld_real, S.reg_skipped, S.reg_real, S.reg_full)
end
P.install = install

-- Install once the campaign exists and before any supply pass (DeI's supply passes start at FactionTurnStart/End).
-- WorldCreated first; UICreated and the first tick as fallbacks in case the game interface isn't ready yet.
local ok_es, ES = pcall(require, "lua_scripts.EpisodicScripting")
local scripting = ok_es and ES or nil
if scripting and scripting.AddEventCallBack then
  local function try()
    if P.fct_status == "not set yet" then
      local cli = rawget(_G, "CliExecute")
      if type(cli) == "function" then
        local ok, e = pcall(cli, "fast_campaign_target " .. P.fast_campaign_target)
        P.fct_status = ok and ("set to " .. P.fast_campaign_target) or ("error: " .. tostring(e))
      else
        P.fct_status = "CliExecute missing"
      end
    end
    if not P.active then pcall(install) end
    local D = rawget(_G, "PAW_DEI")
    if D and not D.active and D.install then pcall(D.install) end
  end
  scripting.AddEventCallBack("WorldCreated", try)
  scripting.AddEventCallBack("UICreated", try)
  scripting.AddEventCallBack("FirstTickAfterWorldCreated", try)
  -- the region bundle record (v0.3): "v1;" then "cqi=b1|b2;" per complete garrison; nothing usable when unsafe
  scripting.AddEventCallBack("SavingGame", function(context)
    local ok, e = pcall(function()
      local gi = ES.game_interface
      local S = P.S
      local parts = {"v1"}
      if S and not S.unsafe then
        for k in pairs(regComplete) do
          local bs = {}
          local p = regPresent[k]
          if p then for b in pairs(p) do bs[#bs + 1] = b end end
          parts[#parts + 1] = k .. "=" .. table.concat(bs, "|")
        end
      else
        parts[#parts + 1] = "unsafe"
      end
      gi:save_named_value(SAVE_KEY, table.concat(parts, ";"), context)
      local srec = (S and not S.unsafe and SUPREC.encode) and SUPREC.encode() or "unsafe"
      gi:save_named_value(SUP_KEY, srec, context)
      P.sup_saved = SUPREC.saved; P.sup_saved_len = #srec
    end)
    if not ok then P.save_error = tostring(e) end
  end)
  scripting.AddEventCallBack("LoadingGame", function(context)
    local ok, e = pcall(function()
      local ss = ES.game_interface:load_named_value(SUP_KEY, "", context)
      if type(ss) == "string" and ss:sub(1, 2) == "s1" then
        if SUPREC.decode then SUPREC.decode(ss) else SUPREC.raw = ss end
      end
      local s = ES.game_interface:load_named_value(SAVE_KEY, "", context)
      if type(s) ~= "string" or s:sub(1, 2) ~= "v1" then return end
      for part in string.gmatch(s, "([^;]+)") do
        local k, bl = part:match("^(%d+)=(.*)$")
        if k then
          regComplete[k] = true
          local p = {}
          for b in string.gmatch(bl, "([^|]+)") do p[b] = true end
          regPresent[k] = p
          loaded_record = loaded_record + 1
        end
      end
    end)
    if not ok then P.load_error = tostring(e) end
  end)
else
  P.status = "not active: EpisodicScripting not found"
end
-- the API for submods (lua_scripts/paw_dei_api.lua); it installs from the same events, after this module
package.loaded["lua_scripts.paw_dei_supply_pop"] = P
pcall(require, "lua_scripts.paw_dei_api")
return P
