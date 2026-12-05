--===========================================================================
-- EzWoW - Spell Control
-- Modules/SpellBook.lua : what the player can cast
--   * rows of Data/Spells.lua the client does not have are dropped
--   * ranks: the highest known rank decides; every lower rank counts as
--     learned (rank 1 can vanish from the spellbook once rank 2 is learned)
--   * pet spells only while the pet is out and alive
--   * cast text "Name(rank text)" once the client has the rank text loaded
--   * a rank refused with "target too low" is remembered per spell and level
--   * reagents, and the Forever talent that waives vendor reagents
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall, select = type, pairs, ipairs, tostring, tonumber, pcall, select
local Kit = ns.Kit

local Book = {}
ns.Book = Book

Book.model = { gen = 0, buffs = {}, buffByKey = {}, dispels = {}, dispelTypes = {}, sig = "" }

-----------------------------------------------------------------------------
-- Spell names and rank texts (asked once, loaded on demand)
-----------------------------------------------------------------------------
local infoCache = {}     -- id -> { name, sub, icon }; sub "" = no rank text, nil = not known yet
local asked = {}         -- id -> time of the last load request
local waitingLoad = false
local LOAD_OWNER = {}

local function readName(id)
    local name = ns.Ask(ns.Api("C_Spell", "GetSpellName"), id)
    if type(name) ~= "string" or name == "" then
        local fn = ns.Api("C_Spell", "GetSpellInfo")
        if fn then
            local ok, t = pcall(fn, id)
            if ok and type(t) == "table" and not Kit.IsSecret(t) then name = ns.Plain(t.name) end
        end
    end
    if type(name) ~= "string" or name == "" then
        name = ns.Ask(_G.GetSpellInfo, id)
    end
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

local function readSub(id)
    local sub = ns.Ask(ns.Api("C_Spell", "GetSpellSubtext", "GetSpellSubtext"), id)
    if type(sub) == "string" then return sub end
    return nil
end

local function readIcon(id)
    local icon = ns.Ask(ns.Api("C_Spell", "GetSpellTexture", "GetSpellTexture"), id)
    if icon then return icon end
    return nil
end

local function requestLoad(id)
    local fn = ns.Api("C_Spell", "RequestLoadSpellData")
    if not fn then return end
    local t = ns.Now()
    if asked[id] and t - asked[id] < 5 then return end
    asked[id] = t
    pcall(fn, id)
    if not waitingLoad then
        waitingLoad = true
        Kit.On(LOAD_OWNER, "SPELL_DATA_LOAD_RESULT", function(_, _, spellID)
            spellID = Kit.Num(spellID)
            if spellID and infoCache[spellID] then infoCache[spellID].stale = true end
            -- names came in: the model is read again on the next frame (a rank text that came late lets
            -- low members get a lower rank: planned again)
            Kit.Defer("EzWoW-SpellControl.bookRebuild", function()
                if Book.Rebuild() and ns.Engine and ns.Engine.ModelChanged then ns.Engine.ModelChanged() end
            end)
        end)
    end
end

-- name, rank text ("" = none, nil = not loaded yet), icon
function Book.Info(id)
    if type(id) ~= "number" then return nil end
    local c = infoCache[id]
    if c and not c.stale and c.name and c.sub ~= nil then return c.name, c.sub, c.icon end
    c = c or {}
    local fresh = c.stale
    c.stale = nil
    -- (a stale entry is read again: the client may answer with other texts now)
    if fresh or not c.name then c.name = readName(id) or c.name end
    if fresh or c.sub == nil then c.sub = readSub(id) or (not fresh and c.sub or nil) end
    if fresh or not c.icon then c.icon = readIcon(id) or c.icon end
    infoCache[id] = c
    if not c.name or c.sub == nil then requestLoad(id) end
    return c.name, c.sub, c.icon
end

function Book.ForgetInfo()
    for _, c in pairs(infoCache) do c.stale = true end
end

-- false only when the client says the spell does not exist (a removed spell)
function Book.Exists(id)
    local fn = ns.Api("C_Spell", "DoesSpellExist")
    if not fn then return true end
    local ok, r = pcall(fn, id)
    if not ok then return true end
    r = Kit.Bool(r)
    return r ~= false
end

local function bankOf(pet)
    local banks = Enum and Enum.SpellBookSpellBank
    if pet then return banks and banks.Pet or 1 end
    return banks and banks.Player or 0
end

-- a pet spell counts only while the pet is out and alive (a stale pet book
-- answers yes after a pet change)
function Book.PetAlive()
    if Kit.Bool(ns.Ask(UnitExists, "pet")) ~= true then return false end
    return Kit.Bool(ns.Ask(UnitIsDeadOrGhost, "pet")) ~= true
end

function Book.Known(id, pet)
    if type(id) ~= "number" then return false end
    if pet then
        if not Book.PetAlive() then return false end
        local bank = bankOf(true)
        if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellKnown"), id, bank)) then return true end
        if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellInSpellBook"), id, bank, true)) then return true end
        if Kit.Bool(ns.Ask(_G.IsSpellKnown, id, true)) then return true end
        return false
    end
    if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellKnown"), id)) then return true end
    if Kit.Bool(ns.Ask(_G.IsSpellKnown, id)) then return true end
    if Kit.Bool(ns.Ask(_G.IsPlayerSpell, id)) then return true end
    if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellInSpellBook"), id, bankOf(false), true)) then return true end
    return false
end

-----------------------------------------------------------------------------
-- Rank floors: "target is too low level" for a rank on a target of level L
-- means that rank needs L + 1. Kept per client build.
-----------------------------------------------------------------------------
local function buildKey()
    local ok, _, build = pcall(GetBuildInfo)
    return ok and ns.Plain(build) and tostring(build) or "?"
end

local function floors()
    local db = ns.DB()
    if not db then return nil end
    local key = buildKey()
    if type(db.rankFloor) ~= "table" or db.rankFloor.build ~= key then
        db.rankFloor = { build = key }
    end
    return db.rankFloor
end

function Book.Floor(id)
    local f = floors()
    return f and tonumber(f[id]) or nil
end

-- true when the floor went up
function Book.NoteLowLevel(id, targetLevel)
    targetLevel = Kit.Num(targetLevel)
    if type(id) ~= "number" or not targetLevel or targetLevel < 1 or targetLevel > 200 then return false end
    local f = floors()
    if not f then return false end
    local want = math.floor(targetLevel) + 1
    if (tonumber(f[id]) or 0) >= want then return false end
    f[id] = want
    return true
end

-----------------------------------------------------------------------------
-- The model: learned buffs and dispels of the player's class
-----------------------------------------------------------------------------
local function playerLevel()
    local level = Kit.Num(ns.Ask(UnitLevel, "player")) or 1
    local over = ns.TrainerSpells and tonumber(ns.TrainerSpells.levelOverride)
    if over and over > level then level = over end
    if level < 1 then level = 1 end
    return level
end
Book.PlayerLevel = playerLevel

local function learnedRanks(rows, pet, level)
    local out = {}
    if type(rows) ~= "table" then return out end
    local exist, top = {}, 0
    for i, row in ipairs(rows) do
        if Book.Exists(row.id) then
            exist[i] = true
            if Book.Known(row.id, pet) then top = i end
        end
    end
    for i = 1, top do
        local row = rows[i]
        if exist[i] and level >= (row.learnedLvl or 1) then
            local name, sub, icon = Book.Info(row.id)
            local castText
            if name and sub ~= nil then
                castText = (sub ~= "") and (name .. "(" .. sub .. ")") or name
            end
            out[#out + 1] = {
                id = row.id, rank = row.rank, learnedLvl = row.learnedLvl or 1,
                minTargetLvl = row.minTargetLvl or 1, name = name, sub = sub, icon = icon,
                castText = castText,
            }
        end
    end
    return out
end
Book.LearnedRanks = learnedRanks

local function allIDs(def, ids)
    for _, list in ipairs({ def.ranks or {}, def.groupRanks or {} }) do
        for _, row in ipairs(list) do ids[row.id] = true end
    end
    for _, id in ipairs(def.alsoSatisfiedBy or {}) do ids[id] = true end
    return ids
end

-- true when the learned set changed
function Book.Rebuild()
    local model = Book.model
    local class = ns.PlayerClass()
    local level = playerLevel()
    local buffs, byKey, dispels, types = {}, {}, {}, {}
    local primary, secondary
    local sigParts = { tostring(class), tostring(level) }

    for _, def in ipairs((ns.CLASS_DISPELS or {})[class] or {}) do
        local ranks = learnedRanks(def.ranks, def.isPetSpell, level)
        local top = ranks[#ranks]
        if top and top.name then
            local adds = false
            for t, cure in pairs(def.cures) do
                if cure and not types[t] then adds = true end
            end
            if adds and not secondary then
                local entry = {
                    key = def.key, cures = def.cures, abolishAuraID = def.abolishAuraID,
                    isPetSpell = def.isPetSpell, harmToo = def.harmToo, id = top.id, name = top.name,
                    icon = top.icon, ranks = ranks,
                }
                if not primary then
                    entry.buttonSlot = 1
                    primary = entry
                else
                    entry.buttonSlot = 2
                    secondary = entry
                end
                dispels[#dispels + 1] = entry
                for t, cure in pairs(def.cures) do
                    if cure and not types[t] then types[t] = entry end
                end
                sigParts[#sigParts + 1] = "D" .. entry.key .. "=" .. tostring(top.id)
            end
        end
    end

    for _, def in ipairs((ns.CLASS_BUFFS or {})[class] or {}) do
        local exists = false
        for _, row in ipairs(def.ranks or {}) do
            if Book.Exists(row.id) then exists = true break end
        end
        if exists then
            local single = learnedRanks(def.ranks, false, level)
            local group = learnedRanks(def.groupRanks, false, level)
            local firstName, _, firstIcon = Book.Info(def.ranks[1].id)
            local top = single[#single]
            local d = {
                key = def.key, data = def, defaultSlot = def.defaultSlot or 1,
                isSelfOnly = def.isSelfOnly, manaUsersOnly = def.manaUsersOnly,
                isOptionalBuff = def.isOptionalBuff, isMainBlessing = def.isMainBlessing,
                duration = def.duration,
                displayName = (top and top.name) or firstName or def.key,
                icon = (top and top.icon) or firstIcon or 134400,
                learnedRanks = single, learnedGroupRanks = group,
                highestSingle = top, highestGroup = group[#group],
                isLearned = #single > 0,
                ids = allIDs(def, {}),
            }
            buffs[#buffs + 1] = d
            byKey[d.key] = d
            local parts = {}
            for _, r in ipairs(single) do parts[#parts + 1] = tostring(r.castText or r.id) end
            for _, r in ipairs(group) do parts[#parts + 1] = "g" .. tostring(r.castText or r.id) end
            sigParts[#sigParts + 1] = d.key .. "=" .. table.concat(parts, ",")
        end
    end

    Book.reagentEconomy = Book.ReadReagentEconomy()
    sigParts[#sigParts + 1] = Book.reagentEconomy and "RE" or "-"
    local sig = table.concat(sigParts, ";")
    model.buffs, model.buffByKey, model.dispels, model.dispelTypes = buffs, byKey, dispels, types
    model.primary, model.secondary, model.class, model.level = primary, secondary, class, level
    local changed = sig ~= model.sig
    model.sig = sig
    if changed then model.gen = model.gen + 1 end
    if changed and ns.OnSpellModelChanged then ns:OnSpellModelChanged() end
    return changed
end

function Book.Buff(key)
    local d = key and Book.model.buffByKey[key]
    if d and d.isLearned then return d end
    return nil
end

function Book.LearnedBuffs()
    local out = {}
    for _, d in ipairs(Book.model.buffs) do
        if d.isLearned then out[#out + 1] = d end
    end
    return out
end

-----------------------------------------------------------------------------
-- Rank for a target. isSelf: the cell is the player (self casts take the
-- plain name = the highest rank). level nil: unknown (also the highest).
-- Back: choice, or nil and why ("NOT_LEARNED", "SELF_ONLY", "TOO_LOW", lowest rank)
-----------------------------------------------------------------------------
function Book.SelectRank(def, level, useGroup, isSelf)
    if not (def and def.isLearned) then return nil, "NOT_LEARNED" end
    if def.isSelfOnly and not isSelf then return nil, "SELF_ONLY" end
    local group = useGroup and def.learnedGroupRanks and #def.learnedGroupRanks > 0
    local ranks = group and def.learnedGroupRanks or def.learnedRanks
    if not ranks or #ranks == 0 then return nil, "NOT_LEARNED" end
    local maxRank = ranks[#ranks]
    local downrank = ns.Setting("autoDownrank") ~= false
    level = Kit.Num(level)
    if isSelf or def.isSelfOnly or not downrank or not level or level <= 0 then
        if not maxRank.name then return nil, "NOT_LEARNED" end
        return {
            def = def, rank = maxRank, castText = maxRank.name, display = maxRank.castText or maxRank.name,
            isGroup = group and true or false, isDownranked = false,
        }
    end
    for i = #ranks, 1, -1 do
        local r = ranks[i]
        local text = r.castText or ((i == #ranks) and r.name or nil)
        local floor = Book.Floor(r.id)
        if text and level >= (r.minTargetLvl or 1) and (not floor or level >= floor) then
            return {
                def = def, rank = r, castText = text, display = r.castText or r.name or text,
                isGroup = group and true or false, isDownranked = i < #ranks, targetLevel = level,
            }
        end
    end
    if group then return Book.SelectRank(def, level, false, isSelf) end
    return nil, "TOO_LOW", ranks[1]
end

-----------------------------------------------------------------------------
-- Reagents
-----------------------------------------------------------------------------
function Book.ReadReagentEconomy()
    local id = ns.REAGENT_ECONOMY_SPELL
    if not id then return false end
    if Kit.Bool(ns.Ask(_G.IsPlayerSpell, id)) then return true end
    if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellKnown"), id)) then return true end
    return false
end

function Book.GroupReagent(spellID)
    return spellID and ns.GROUP_REAGENTS and ns.GROUP_REAGENTS[spellID] or nil
end

-- true when the Forever talent waives this reagent
function Book.ReagentWaived(itemID)
    return itemID ~= nil and Book.reagentEconomy == true and ns.VENDOR_REAGENTS and ns.VENDOR_REAGENTS[itemID] == true
end

local lastCount = {}
-- name (or "item:N" while loading), count, icon
function Book.ReagentInfo(itemID)
    if not itemID then return nil, 0, nil end
    local count = Kit.Num(ns.Ask(ns.Api("C_Item", "GetItemCount", "GetItemCount"), itemID))
    if count then lastCount[itemID] = count else count = lastCount[itemID] or 0 end
    local info, state = Kit.Items.Get(itemID)
    if state == "loading" then
        -- the name comes later: the section titles are written again then
        Kit.Items.OnReady(itemID, Book, function() if ns.Board and ns.Board.UpdateLabels then ns.Board.UpdateLabels() end end)
    end
    local name = info and info.name
    local icon = info and info.icon
    return name or ("item:" .. tostring(itemID)), count, icon
end

-- the reagent a group rank needs now (nil: none, or waived)
function Book.NeededReagent(rank)
    local item = rank and Book.GroupReagent(rank.id)
    if not item or Book.ReagentWaived(item) then return nil end
    return item
end
