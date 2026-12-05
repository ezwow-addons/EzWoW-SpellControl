--===========================================================================
-- EzWoW - Spell Control
-- Modules/SpellUprank.lua : a newly learned rank replaces the lower ranks of
-- the same spell on the action bars (out of combat, with an empty cursor)
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tonumber, pcall, next = type, pairs, ipairs, tonumber, pcall, next
local Kit = ns.Kit

local Uprank = {}
ns.ActionBarRankUpdater = Uprank

local ACTION_SLOT_COUNT = 180   -- every bar page, stance and bonus bars too
local queued = {}               -- learned in combat or while the cursor was busy
local OWNER = {}

function Uprank.isEnabled()
    return ns.Setting("spellUprank") ~= false
end

function Uprank.spellName(spellID)
    local name = ns.Ask(ns.Api("C_Spell", "GetSpellName"), spellID)
    if type(name) == "string" then return name end
    return ns.Ask(_G.GetSpellInfo, spellID)
end

-- "Rank 3" / "3 레벨" / "Rang 3" ... -> 3; nil for spells without ranks
function Uprank.rankNumber(spellID)
    local sub = ns.Ask(ns.Api("C_Spell", "GetSpellSubtext", "GetSpellSubtext"), spellID)
    return type(sub) == "string" and tonumber(sub:match("(%d+)")) or nil
end

function Uprank.isKnown(spellID)
    if Kit.Bool(ns.Ask(_G.IsPlayerSpell, spellID)) then return true end
    if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellKnown"), spellID)) then return true end
    return Kit.Bool(ns.Ask(_G.IsSpellKnown, spellID)) == true
end

-- every action slot, and the gamepad interface's own action slots
function Uprank.slots()
    local list = {}
    for slot = 1, ACTION_SLOT_COUNT do list[#list + 1] = slot end
    local pad = _G.C_GamepadUI
    if type(pad) == "table" and type(pad.GetFirstGamepadActionStorageSlotIndex) == "function" then
        local first = Kit.Num(ns.Ask(pad.GetFirstGamepadActionStorageSlotIndex))
        local valid = pad.IsValidGamepadActionStorageSlotIndex
        if first and first > ACTION_SLOT_COUNT then
            for slot = first, first + 119 do
                if type(valid) == "function" and Kit.Bool(ns.Ask(valid, slot)) == false then break end
                list[#list + 1] = slot
            end
        end
    end
    return list
end

-- slots holding the same spell at a lower rank than newID
function Uprank.findLowerRankSlots(newID)
    local name = Uprank.spellName(newID)
    local newRank = Uprank.rankNumber(newID)
    if not name or not newRank then return {} end
    local found = {}
    for _, slot in ipairs(Uprank.slots()) do
        local ok, kind, id = pcall(GetActionInfo, slot)
        kind, id = ok and Kit.Str(kind) or nil, ok and Kit.Num(id) or nil
        if kind == "spell" and id and id ~= newID and Uprank.spellName(id) == name then
            local oldRank = Uprank.rankNumber(id)
            if oldRank and oldRank < newRank then found[#found + 1] = slot end
        end
    end
    return found, name, newRank
end

function Uprank.canEditBars()
    if Kit.InCombat() then return false end
    local ok, kind = pcall(GetCursorInfo)
    return not (ok and kind)
end

function Uprank.applySpell(newID)
    if not Uprank.isKnown(newID) then return end
    local found, name, newRank = Uprank.findLowerRankSlots(newID)
    if #found == 0 then return end
    local pickup = ns.Api("C_Spell", "PickupSpell", "PickupSpell")
    for _, slot in ipairs(found) do
        pcall(pickup, newID)
        pcall(PlaceAction, slot)
        pcall(ClearCursor)   -- PlaceAction leaves the replaced rank on the cursor
    end
    ns.Print(string.format(ns:L("MSG_UPRANK"), name, #found, newRank))
end

function Uprank.flushQueue()
    if not Uprank.isEnabled() then
        queued = {}
        return
    end
    if not Uprank.canEditBars() then return end
    local pending = queued
    queued = {}
    for spellID in pairs(pending) do Kit.SafeCall(Uprank.applySpell, spellID) end
end

function Uprank.onSpellLearned(spellID)
    spellID = Kit.Num(spellID)
    if not Uprank.isEnabled() or not spellID then return end
    queued[spellID] = true
    -- (the spellbook entry comes a moment after the learn event)
    if C_Timer and C_Timer.After then C_Timer.After(0.5, Uprank.flushQueue) else Uprank.flushQueue() end
end

for _, event in ipairs({ "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE" }) do
    Kit.On(OWNER, event, function(_, _, spellID) Uprank.onSpellLearned(spellID) end)
end
for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "CURSOR_CHANGED" }) do
    Kit.On(OWNER, event, function()
        if next(queued) then Uprank.flushQueue() end
    end)
end
