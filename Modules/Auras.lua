--===========================================================================
-- EzWoW - Spell Control
-- Modules/Auras.lua : what is known about a unit
--   * one gate for "aura data is secret now" (combat, some instances)
--   * buffs and debuffs read by index only while readable; unknown stays
--     unknown (never "missing"): the board then shows the game's own aura
--     display (aura containers, UI/MicroBoard.lua)
--   * a blessing counts as ours only when the player cast it
--   * range of the spell a click casts; secret answers go straight to the
--     display (SetAlphaFromBoolean)
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall, select = type, pairs, ipairs, tostring, tonumber, pcall, select
local Kit = ns.Kit

local Auras = {}
ns.Auras = Auras

-----------------------------------------------------------------------------
-- Restriction gate (a "yes" is kept for the rest of the frame)
-----------------------------------------------------------------------------
local restrictedAt
function Auras.Restricted()
    local now = ns.Now()
    if restrictedAt == now then return true end
    local secrets = _G.C_Secrets
    local fn = type(secrets) == "table" and secrets.ShouldAurasBeSecret
    local restricted
    if type(fn) == "function" then
        local ok, r = pcall(fn)
        if not ok or Kit.IsSecret(r) then
            restricted = true
        else
            restricted = r and true or false
        end
    else
        restricted = Kit.InCombat()
    end
    if restricted then restrictedAt = now end
    return restricted
end

function Auras.ForgetRestriction()
    restrictedAt = nil
end

-- an index read that the client says is secret is never made
local function indexSecret(unit, i, filter)
    local secrets = _G.C_Secrets
    local fn = type(secrets) == "table" and secrets.ShouldUnitAuraIndexBeSecret
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, unit, i, filter)
    if not ok or Kit.IsSecret(r) then return true end
    return r and true or false
end

local function auraByIndex(unit, i, filter)
    local fn = ns.Api("C_UnitAuras", "GetAuraDataByIndex")
    if not fn then return nil end
    local ok, aura = pcall(fn, unit, i, filter)
    if not ok or aura == nil or Kit.IsSecret(aura) or type(aura) ~= "table" then return nil end
    return aura
end

-----------------------------------------------------------------------------
-- Unit facts
-----------------------------------------------------------------------------
local function bool(fn, ...) return Kit.Bool(ns.Ask(fn, ...)) end

-- display name "Name Surname" (the second value of UnitName is the surname,
-- unless it is our own realm)
function Auras.DisplayName(unit)
    local ok, name, second = pcall(UnitName, unit)
    if not ok then return nil end
    name, second = Kit.Str(name), Kit.Str(second)
    if not name or name == "" then return nil end
    if second and second ~= "" then
        local realm = Kit.Str(ns.Ask(GetRealmName))
        local normalized = Kit.Str(ns.Ask(GetNormalizedRealmName))
        if second ~= realm and second ~= normalized then name = name .. " " .. second end
    end
    return name
end

-- true for a player, or for a unit a player controls (pets and other summons)
function Auras.IsPlayerOrSummon(unit)
    if bool(UnitIsPlayer, unit) then return true end
    return bool(UnitPlayerControlled, unit) == true
end

-- summons are always "connected"
function Auras.UnitConnected(unit)
    if bool(UnitIsPlayer, unit) == false then return true end
    local c = bool(UnitIsConnected, unit)
    if c == nil then return true end
    return c
end

-- the friendly target outside the group that the target cell is for: the
-- same rule the game's driver shows the cell by ([@target,help,noparty,noraid]),
-- so a shown target cell always has a target to draw
function Auras.TargetEligible()
    if bool(UnitExists, "target") ~= true then return false end
    if bool(UnitCanAttack, "player", "target") then return false end
    if bool(UnitIsFriend, "player", "target") == false then return false end
    if bool(UnitInParty, "target") or bool(UnitInRaid, "target") then return false end
    return true
end

-- fills state with plain facts; secret answers keep the last known value
function Auras.ReadUnit(unit, state)
    state.unit = unit
    local exists = bool(UnitExists, unit)
    if exists == nil then exists = state.exists or false end
    state.exists = exists
    if not exists then
        state.name, state.guid = nil, nil
        return state
    end
    local guid = Kit.Str(ns.Ask(UnitGUID, unit))
    if guid then
        if state.guid and state.guid ~= guid then state.changed = true end
        state.guid = guid
    end
    state.name = Auras.DisplayName(unit) or state.name or unit
    local level = Kit.Num(ns.Ask(UnitLevel, unit))
    if level then state.level = level end
    local ok, classLocale, classFile = pcall(UnitClass, unit)
    if ok then
        state.classLocale = Kit.Str(classLocale) or state.classLocale
        state.classFile = Kit.Str(classFile) or state.classFile
    end
    state.isPlayer = bool(UnitIsPlayer, unit) == true
    -- (a pet's power: mana or not; its class says little)
    state.powerType = (not state.isPlayer) and Kit.Num(ns.Ask(UnitPowerType, unit)) or nil
    state.isSelf = (unit == "player") or bool(UnitIsUnit, unit, "player") == true
    state.connected = Auras.UnitConnected(unit)
    local dead = bool(UnitIsDeadOrGhost, unit)
    if dead ~= nil then state.dead = dead end
    -- a mind-controlled member: friendly buffs and cures don't reach it
    state.charmed = (not state.isSelf) and bool(UnitCanAttack, "player", unit) == true or false
    return state
end

-----------------------------------------------------------------------------
-- Buffs: out.present[key] = true / false (nil = unknown), out.expiring[key],
-- out.minLeft[key] (seconds). Main blessings count only when ours.
-----------------------------------------------------------------------------
local scratch = {}   -- spellId -> { mine, expires } reused

local function wipeTable(t) for k in pairs(t) do t[k] = nil end return t end

-- true when the buff list was read
function Auras.ReadBuffs(unit, defs, out)
    out.present = wipeTable(out.present or {})
    out.expiring = wipeTable(out.expiring or {})
    out.minLeft = wipeTable(out.minLeft or {})
    out.mineMain = nil
    out.otherMain = wipeTable(out.otherMain or {})
    if Auras.Restricted() then return false end
    local seen = wipeTable(scratch)
    local complete = true
    for i = 1, 40 do
        if indexSecret(unit, i, "HELPFUL") then complete = false break end
        local aura = auraByIndex(unit, i, "HELPFUL")
        if not aura then break end
        local id = Kit.Num(aura.spellId)
        if not id then complete = false break end
        local src = aura.sourceUnit
        local mine = false
        if not Kit.IsSecret(src) and type(src) == "string" then
            mine = (src == "player") or (src == "pet")
        end
        local expires = Kit.Num(aura.expirationTime)
        local prev = seen[id]
        if not prev then
            seen[id] = { mine = mine, expires = expires }
        else
            prev.mine = prev.mine or mine
            -- a copy that runs longer (or never ends) wins
            if not expires or expires == 0 or (prev.expires and expires > prev.expires) then prev.expires = expires end
        end
    end
    if not complete then return false end
    local now = ns.Now()
    local minutes = tonumber(ns.Setting("expiringMinutes")) or 0
    for _, def in ipairs(defs) do
        local found, mine, best = false, false, nil
        for id in pairs(def.ids) do
            local s = seen[id]
            if s then
                found = true
                mine = mine or s.mine
                local left = (s.expires and s.expires > 0) and (s.expires - now) or math.huge
                if not best or left > best then best = left end
            end
        end
        if def.isMainBlessing then
            -- only our own blessing makes it present; another paladin's never hides ours
            out.present[def.key] = found and mine
            out.otherMain[def.key] = found and not mine
            if found and mine then out.mineMain = def.key end
        else
            out.present[def.key] = found
        end
        if found and best then
            out.minLeft[def.key] = best
            if minutes > 0 and best ~= math.huge then
                local limit = minutes * 60
                if def.duration then limit = math.min(limit, def.duration * 0.3) end
                out.expiring[def.key] = best < limit
            end
        end
    end
    return true
end

-----------------------------------------------------------------------------
-- Debuffs the player can cure (out of combat): a list in type order, the
-- top one, and the Abolish state. A secret type is never guessed: that
-- debuff is left to the game's own display.
-----------------------------------------------------------------------------
function Auras.ReadDebuffs(unit, types, out)
    out.debuffs = wipeTable(out.debuffs or {})
    out.topDebuff, out.abolishing, out.cureSpell = nil, nil, nil
    if Auras.Restricted() then return false end
    local helpful
    for i = 1, 40 do
        if indexSecret(unit, i, "HARMFUL") then return false end
        local aura = auraByIndex(unit, i, "HARMFUL")
        if not aura then break end
        local dtype = Kit.Str(aura.dispelName)
        local entry = dtype and types[dtype]
        if entry then
            local n = #out.debuffs + 1
            out.debuffs[n] = {
                name = Kit.Str(aura.name) or "?", icon = ns.Plain(aura.icon), count = Kit.Num(aura.applications) or 0,
                dispelType = dtype, spellId = Kit.Num(aura.spellId), cure = entry,
            }
        end
    end
    table.sort(out.debuffs, function(a, b)
        local oa = ns.DEBUFF_TYPES[a.dispelType] and ns.DEBUFF_TYPES[a.dispelType].order or 9
        local ob = ns.DEBUFF_TYPES[b.dispelType] and ns.DEBUFF_TYPES[b.dispelType].order or 9
        return oa < ob
    end)
    for _, d in ipairs(out.debuffs) do
        local cure = d.cure
        local abolishing = false
        if cure.abolishAuraID then
            helpful = helpful or {}
            if helpful[cure.abolishAuraID] == nil then
                local found = false
                for i = 1, 40 do
                    local aura = auraByIndex(unit, i, "HELPFUL")
                    if not aura then break end
                    if Kit.Num(aura.spellId) == cure.abolishAuraID then found = true break end
                end
                helpful[cure.abolishAuraID] = found
            end
            abolishing = helpful[cure.abolishAuraID]
        end
        if abolishing then
            out.abolishing = out.abolishing or d
        elseif not out.topDebuff then
            out.topDebuff = d
            out.cureSpell = cure
        end
    end
    return true
end

-----------------------------------------------------------------------------
-- Range of a spell on a unit: back the raw answer (may be secret) and
-- whether it is secret. Unknown counts as in range.
-----------------------------------------------------------------------------
function Auras.Range(spellID, unit)
    if spellID then
        local fn = ns.Api("C_Spell", "IsSpellInRange")
        if fn then
            local ok, r = pcall(fn, spellID, unit)
            if ok then
                if Kit.IsSecret(r) then return r, true end
                if r ~= nil then return r and true or false, false end
            end
        end
    end
    if unit == "player" or unit == "pet" then return true, false end
    local ok, inRange, checked = pcall(UnitInRange or function() return nil end, unit)
    if ok then
        if Kit.IsSecret(inRange) then return inRange, true end
        if Kit.Bool(checked) == true and inRange ~= nil then return inRange and true or false, false end
    end
    local visible = ns.Ask(UnitIsVisible, unit)
    if visible == nil then return true, false end
    return visible and true or false, false
end
