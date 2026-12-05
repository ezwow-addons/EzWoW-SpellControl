--===========================================================================
-- EzWoW - Spell Control
-- Modules/Planner.lua : which buff each click should cast (out of combat)
--   * candidates per unit (paladin: one blessing per target, chosen by class,
--     never one another paladin already placed)
--   * left/right click slots (Auto or a chosen buff), Ctrl + wheel picks
--   * the left-click order (several missing buffs, one per successful cast)
--   * group buffs: per buff, when enough people on the board miss it
-- In combat nothing here changes what a click casts (Modules/Cells.lua keeps
-- the last applied choices); the board only shows new unit facts.
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local Kit = ns.Kit
local Book = ns.Book

local Planner = {}
ns.Planner = Planner

Planner.states = {}      -- unit token -> state (facts + plan)
Planner.groupOn = {}     -- group buff key -> true
Planner.groupSig = ""
Planner.wheelPick = {}   -- unit token -> { key, wasActive, guid }

local GROUP_BUFF_MIN_MISSING = 3

function Planner.State(unit)
    local s = Planner.states[unit]
    if not s then
        s = { unit = unit, present = {}, expiring = {}, minLeft = {}, debuffs = {} }
        Planner.states[unit] = s
    end
    return s
end

-----------------------------------------------------------------------------
-- Slots: "AUTO", "NONE" (right click only) or a buff key, per class and
-- account-wide. A key this character has not learned reads as Auto and is
-- kept (alts and respecs never wipe it).
-----------------------------------------------------------------------------
function Planner.SlotKey(slot)
    local db = ns.DB()
    local t = db and ((slot == 2) and db.selectedBuffSlot2ByClass or db.selectedBuffSlot1ByClass)
    local key = type(t) == "table" and t[ns.PlayerClass() or ""] or nil
    if type(key) ~= "string" or key == "AUTO" then return "AUTO" end
    if key == "NONE" then return (slot == 2) and "NONE" or "AUTO" end
    return Book.Buff(key) and key or "AUTO"
end

function Planner.SlotDef(slot)
    local learned = Book.LearnedBuffs()
    if slot == 1 then
        local key = Planner.SlotKey(1)
        if key ~= "AUTO" then return Book.Buff(key) end
        for _, d in ipairs(learned) do if d.defaultSlot == 1 then return d end end
        return learned[1]
    end
    local key = Planner.SlotKey(2)
    if key == "NONE" then return nil end
    if key ~= "AUTO" then return Book.Buff(key) end
    local one = Planner.SlotDef(1)
    for _, d in ipairs(learned) do
        if d.defaultSlot == 2 and d ~= one then return d end
    end
    for _, d in ipairs(learned) do
        if d ~= one then return d end
    end
    return nil
end

-- settings window: Auto -> learned buffs (-> None for the right click) -> ...
function Planner.CycleSlot(slot)
    local db = ns.DB()
    if not db then return end
    local keys = { "AUTO" }
    for _, d in ipairs(Book.LearnedBuffs()) do keys[#keys + 1] = d.key end
    if slot == 2 then keys[#keys + 1] = "NONE" end
    local cur = Planner.SlotKey(slot)
    local nextKey = keys[1]
    for i, k in ipairs(keys) do
        if k == cur then nextKey = keys[(i % #keys) + 1] break end
    end
    local field = (slot == 2) and "selectedBuffSlot2ByClass" or "selectedBuffSlot1ByClass"
    db[field] = type(db[field]) == "table" and db[field] or {}
    db[field][ns.PlayerClass() or "?"] = nextKey
end

-----------------------------------------------------------------------------
-- Candidates
-----------------------------------------------------------------------------
-- true when a buff the game refused for a pet (see Cells.OnTargetError)
function Planner.NotForPets(def)
    local db = ns.DB()
    local t = db and db.notForPets
    return type(t) == "table" and def and t[def.key] == true or false
end

local function allowed(def, state)
    if def.isSelfOnly and not state.isSelf then return false end
    if state.isPlayer == false then
        -- a pet or another summon: mana buffs only with mana (its class says little),
        -- never a buff the game refused for a pet
        if Planner.NotForPets(def) then return false end
        if def.manaUsersOnly then
            local pt = state.powerType
            if pt ~= nil then return pt == 0 end
            if ns.NON_MANA_CLASSES[state.classFile or ""] then return false end
        end
        return true
    end
    if def.manaUsersOnly and not state.isSelf and ns.NON_MANA_CLASSES[state.classFile or ""] then return false end
    return true
end

-- the paladin's blessing for this target: ours if one is on, else the first
-- of the class order that no other paladin placed
local function paladinMain(state)
    local might, wisdom, kings = Book.Buff("BLESS_MIGHT"), Book.Buff("BLESS_WISDOM"), Book.Buff("BLESS_KINGS")
    local order = {}
    local function add(d)
        if d and d.isMainBlessing and allowed(d, state) then
            for _, x in ipairs(order) do if x == d then return end end
            order[#order + 1] = d
        end
    end
    local manual = Planner.SlotKey(1)
    if manual ~= "AUTO" then add(Book.Buff(manual)) end
    if ns.PHYSICAL_CLASSES[state.classFile or ""] then
        add(might); add(kings); add(wisdom)
    else
        add(wisdom); add(kings); add(might)
    end
    if #order == 0 then return nil end
    if state.mineMain then
        local mine = Book.Buff(state.mineMain)
        if mine then return mine end
    end
    local other = state.otherMain
    for _, d in ipairs(order) do
        if not (other and other[d.key]) then return d end
    end
    -- every blessing is held by another paladin: nothing for us to cast
    return order[1], true
end

function Planner.Candidates(state)
    local out = {}
    state.mainCovered = nil
    local learned = Book.LearnedBuffs()
    if ns.PlayerClass() == "PALADIN" then
        local main, covered = paladinMain(state)
        local seen = {}
        if main then
            out[#out + 1] = main
            seen[main] = true
            state.mainCovered = covered or nil
        end
        local fury = Book.Buff("RIGHTEOUS_FURY")
        if fury and state.isSelf then
            out[#out + 1] = fury
            seen[fury] = true
        end
        for _, d in ipairs(learned) do
            if not seen[d] and allowed(d, state) then
                out[#out + 1] = d
                seen[d] = true
            end
        end
        return out
    end
    for _, d in ipairs(learned) do
        if allowed(d, state) then out[#out + 1] = d end
    end
    return out
end

-----------------------------------------------------------------------------
-- Group buffs
-----------------------------------------------------------------------------
-- the player, a party member or a raid member (not a pet, not the target)
function Planner.IsPersonUnit(unit)
    if unit == "player" then return true end
    return type(unit) == "string" and (unit:match("^party%d$") or unit:match("^raid%d+$")) and true or false
end

local function groupKey(def, classFile)
    if def.isMainBlessing then return tostring(classFile or "?") .. ":" .. def.key end
    return def.key
end

function Planner.GroupOnFor(unit, def, classFile)
    if not (def and Planner.IsPersonUnit(unit)) then return false end
    return Planner.groupOn[groupKey(def, classFile)] and true or false
end

-- { [key] = true } from the states of the given units
function Planner.ComputeGroupBuffs(units)
    local on = {}
    if ns.Setting("groupBuffAuto") == false or not Kit.Bool(ns.Ask(IsInGroup)) then return on end
    local stats, seen = {}, {}
    for _, unit in ipairs(units) do
        local st = Planner.states[unit]
        -- (in a raid "player" and the player's raid unit are the same person: counted once)
        local who = st and (st.guid or unit)
        if Planner.IsPersonUnit(unit) and st and st.exists and st.connected and not st.dead and not seen[who] then
            seen[who] = true
            local blessingSeen = false
            for _, choice in ipairs(st.plan and st.plan.choices or {}) do
                local def = choice.def
                -- (only a person's first blessing counts)
                local counts = def and def.highestGroup and not (def.isMainBlessing and blessingSeen)
                if def and def.isMainBlessing then blessingSeen = true end
                if counts then
                    local key = groupKey(def, st.classFile)
                    local row = stats[key] or { people = 0, missing = 0, def = def }
                    stats[key] = row
                    row.people = row.people + 1
                    if choice.isMissing and st.buffInRange ~= false then row.missing = row.missing + 1 end
                end
            end
        end
    end
    for key, row in pairs(stats) do
        local reagent = Book.GroupReagent(row.def.highestGroup.id)
        local waived = reagent and Book.ReagentWaived(reagent)
        local haveReagent = true
        if reagent and not waived then
            local _, count = Book.ReagentInfo(reagent)
            haveReagent = (tonumber(count) or 0) >= 1
        end
        -- a blessing lasts an hour on Forever either way: the Greater one is
        -- worth its reagent for two or more of a class
        local needPeople = 2
        if row.def.isMainBlessing and waived then needPeople = 1 end
        if haveReagent and row.people >= needPeople and row.missing >= 1
            and row.missing >= math.min(GROUP_BUFF_MIN_MISSING, row.people) then
            on[key] = true
        end
    end
    return on
end

-- true when the decision changed
function Planner.UpdateGroupBuffs(units)
    local on = Planner.ComputeGroupBuffs(units)
    local keys = {}
    for key in pairs(on) do keys[#keys + 1] = key end
    table.sort(keys)
    local sig = table.concat(keys, ",")
    if sig == Planner.groupSig then return false end
    Planner.groupOn, Planner.groupSig = on, sig
    return true
end

-----------------------------------------------------------------------------
-- The plan of one unit (state holds facts from Modules/Auras.lua)
-----------------------------------------------------------------------------
local function addStep(order, choice)
    if not (choice and choice.def and choice.castText) then return end
    for _, c in ipairs(order) do
        if c.def == choice.def then return end
    end
    order[#order + 1] = choice
end

local function select(unit, state, def, levelForRank)
    return Book.SelectRank(def, levelForRank, Planner.GroupOnFor(unit, def, state.classFile), state.isSelf)
end

function Planner.Plan(unit, state)
    local plan = { choices = {}, missing = {}, tooLow = {}, order = {} }
    state.plan = plan
    if not state.exists then return plan end
    local smart = ns.Setting("smartBuff") ~= false
    local trackSecond = ns.Setting("trackSecondBuff") ~= false
    -- the rank follows the unit's level; a target cell without a friendly
    -- target (or an unknown level) takes the highest rank
    local levelForRank = state.level
    if unit == "target" and not state.eligible then levelForRank = nil end

    local mainSeen = false
    for i, def in ipairs(Planner.Candidates(state)) do
        local choice, why, minRank = select(unit, state, def, levelForRank)
        if choice then
            local present = state.present[def.key]
            if present == true and state.expiring[def.key] then present = false end
            if def.isMainBlessing and state.mainCovered then present = true end
            choice.present = present
            choice.isMissing = (present == false)
            plan.choices[#plan.choices + 1] = choice
            local second = false
            if def.isMainBlessing then
                second = mainSeen
                mainSeen = true
            end
            if not def.isOptionalBuff and not second and (i == 1 or trackSecond) and choice.isMissing then
                plan.missing[#plan.missing + 1] = choice
            end
        elseif why == "TOO_LOW" and minRank then
            plan.tooLow[#plan.tooLow + 1] = { def = def, minRank = minRank, targetLevel = state.level }
        end
    end

    local key1, key2 = Planner.SlotKey(1), Planner.SlotKey(2)
    local autoPick = smart and key1 == "AUTO"
    local c1, c1Missing, c2, c2Follows
    if autoPick then
        if plan.missing[1] then
            plan.slot1 = plan.missing[1]
            plan.primaryMissing = plan.slot1
            if key2 == "NONE" then
                plan.slot2 = nil
            elseif key2 ~= "AUTO" then
                local d2 = Book.Buff(key2)
                plan.slot2 = d2 and allowed(d2, state) and select(unit, state, d2, levelForRank) or nil
            elseif plan.missing[2] then
                plan.slot2 = plan.missing[2]
            else
                for _, c in ipairs(plan.choices) do
                    if c.def ~= plan.slot1.def then plan.slot2 = c break end
                end
            end
        else
            plan.slot1 = plan.choices[1]
            if key2 ~= "NONE" then plan.slot2 = plan.choices[2] end
        end
    else
        local d1 = Planner.SlotDef(1)
        if d1 and allowed(d1, state) then
            c1 = select(unit, state, d1, levelForRank)
            if c1 then
                c1.present = state.present[d1.key]
                c1Missing = c1.present == false or (c1.present and state.expiring[d1.key]) or false
                c1.isMissing = c1Missing
                plan.slot1 = c1
                if c1Missing then plan.primaryMissing = c1 end
            end
        end
        local d2 = Planner.SlotDef(2)
        if d2 and allowed(d2, state) then
            c2 = select(unit, state, d2, levelForRank)
            if c2 then
                c2.present = state.present[d2.key]
                local missing2 = trackSecond and (c2.present == false or (c2.present and state.expiring[d2.key]) or false)
                c2.isMissing = missing2
                plan.slot2 = c2
                c2Follows = smart and missing2
                if missing2 and not plan.primaryMissing then
                    plan.primaryMissing = c2
                    if smart then
                        plan.slot2, plan.slot1 = plan.slot1, c2
                    end
                end
            end
        end
    end

    -- a buff picked with Ctrl + wheel (out of combat) leads until it landed
    local pick = Planner.wheelPick[unit]
    if pick and pick.guid and state.guid and pick.guid ~= state.guid then
        Planner.wheelPick[unit], pick = nil, nil
    end
    local picked
    if pick then
        for _, c in ipairs(plan.choices) do
            if c.def.key == pick.key then picked = c break end
        end
        if not picked or (pick.wasActive == false and picked.present == true and plan.missing[1]) then
            Planner.wheelPick[unit], picked = nil, nil
        end
    end
    if picked then
        plan.slot1 = picked
        plan.wheelChoice = picked
        if picked.isMissing then plan.primaryMissing = picked end
        plan.slot2 = nil
        for _, c in ipairs(plan.missing) do
            if c.def ~= picked.def then plan.slot2 = c break end
        end
        if not plan.slot2 then
            for _, c in ipairs(plan.choices) do
                if c.def ~= picked.def then plan.slot2 = c break end
            end
        end
        addStep(plan.order, picked)
        if pick.wasActive == false and not (picked.present == true) then
            for _, c in ipairs(plan.missing) do
                if c.def ~= picked.def then addStep(plan.order, c) end
            end
        end
    elseif autoPick then
        for _, c in ipairs(plan.missing) do addStep(plan.order, c) end
    else
        if c1 and c1Missing then addStep(plan.order, c1) end
        if c2 and c2Follows then addStep(plan.order, c2) end
    end
    return plan
end

-- the Ctrl + wheel choices of a unit's buff cell (cast texts in choice order)
function Planner.WheelChoices(plan)
    local out = {}
    for _, c in ipairs(plan and plan.choices or {}) do
        if c.castText then out[#out + 1] = c end
    end
    return out
end

-- out of combat: Ctrl + wheel turned the left click to choice i of the cell
function Planner.NoteWheelPick(unit, choice, state)
    if not (unit and choice and choice.def) then return end
    Planner.wheelPick[unit] = { key = choice.def.key, wasActive = choice.present == true, guid = state and state.guid }
end

-- the reagent of the left-click buff's group form (header warning)
function Planner.SlotGroupReagent()
    if ns.Setting("groupBuffAuto") == false or not Kit.Bool(ns.Ask(IsInGroup)) then return nil end
    local d = Planner.SlotDef(1)
    return d and Book.NeededReagent(d.highestGroup) or nil
end
