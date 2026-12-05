--===========================================================================
-- EzWoW - Spell Control
-- Modules/Engine.lua : events, start-up, what is read when
--   * unit events only for the units on the board, marked and read once per
--     frame; no full rescans on a timer (a light 0.5 s pass refreshes range,
--     death and connection of the shown cells)
--   * at combat start the clicks are set one last time, then kept until the
--     end of combat (Modules/Cells.lua); the picture keeps following
--   * "target is too low level" after a click lowers that rank's limit
--   * the debuff sound out of combat; optionally the game's own aura sound
--     in combat
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall, select, next = type, pairs, ipairs, tostring, tonumber, pcall, select, next
local Kit = ns.Kit

local Engine = {}
ns.Engine = Engine

local frame = CreateFrame("Frame")
Engine.frame = frame
-- (the kit takes up to 40 units per owner: the raid and its pets have owners of their own)
local UNIT_OWNER, RAID_OWNER, RAIDPET_OWNER = {}, {}, {}
local CAST_OWNER = {}
Engine.watched = {}
Engine.dirty = {}
Engine.started = false

-----------------------------------------------------------------------------
-- Units on the board: the player's own units, and the raid's
-----------------------------------------------------------------------------
function Engine.BoardUnits()
    local own, raid, raidPets = { "player", "pet", "target" }, {}, {}
    for i = 1, 4 do own[#own + 1] = "partypet" .. i end
    if Kit.Bool(ns.Ask(IsInRaid)) then
        for i = 1, 40 do
            raid[#raid + 1] = "raid" .. i
            raidPets[#raidPets + 1] = "raidpet" .. i
        end
    else
        for i = 1, 4 do own[#own + 1] = "party" .. i end
    end
    return own, raid, raidPets
end

local function onUnitEvent(_, event, unit)
    unit = Kit.Str(unit)
    if not unit then return end
    if event == "UNIT_IN_RANGE_UPDATE" then
        Engine.ForUnitCells(unit, function(cell) ns.Board.RefreshRange(cell) end)
        return
    end
    -- (while auras can't be read the game's own displays follow them)
    if event == "UNIT_AURA" and ns.Auras.Restricted() then return end
    Engine.Mark(unit)
end

local UNIT_EVENTS = { "UNIT_AURA", "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_CONNECTION", "UNIT_FLAGS",
                      "UNIT_IN_RANGE_UPDATE", "UNIT_PHASE" }

function Engine.UpdateWatched()
    local own, raid, raidPets = Engine.BoardUnits()
    Engine.watched = {}
    for _, u in ipairs(own) do Engine.watched[u] = true end
    for _, u in ipairs(raid) do Engine.watched[u] = true end
    for _, u in ipairs(raidPets) do Engine.watched[u] = true end
    for _, event in ipairs(UNIT_EVENTS) do
        Kit.OnUnit(UNIT_OWNER, event, own, onUnitEvent)
        if raid[1] then
            Kit.OnUnit(RAID_OWNER, event, raid, onUnitEvent)
            Kit.OnUnit(RAIDPET_OWNER, event, raidPets, onUnitEvent)
        else
            Kit.Off(RAID_OWNER, event)
            Kit.Off(RAIDPET_OWNER, event)
        end
    end
end

-- unit -> its cells (made again once per frame at most)
local cellMap, cellMapAt
function Engine.CellsOf(unit)
    local now = ns.Now()
    if not cellMap or cellMapAt ~= now then
        cellMap, cellMapAt = {}, now
        for _, cell in ipairs(ns.Cells.list) do
            local u = ns.Cells.Unit(cell)
            if u then
                local list = cellMap[u]
                if not list then
                    list = {}
                    cellMap[u] = list
                end
                list[#list + 1] = cell
            end
        end
    end
    return cellMap[unit]
end

function Engine.ForgetCells()
    cellMap = nil
end

function Engine.ForUnitCells(unit, fn)
    for _, cell in ipairs(Engine.CellsOf(unit) or {}) do fn(cell) end
end

-----------------------------------------------------------------------------
-- Reading a unit: facts, buffs and debuffs (when readable), its plan
-----------------------------------------------------------------------------
local function planSig(plan)
    local parts = {}
    local function add(c) parts[#parts + 1] = c and tostring(c.castText) or "-" end
    add(plan.slot1); add(plan.slot2)
    for _, c in ipairs(plan.order or {}) do add(c) end
    parts[#parts + 1] = "|"
    for _, c in ipairs(plan.choices or {}) do add(c) end
    return table.concat(parts, ",")
end

-- true when what the unit's clicks should cast changed
function Engine.Rescan(unit, redraw)
    if not unit then return false end
    local state = ns.Planner.State(unit)
    ns.Auras.ReadUnit(unit, state)
    if unit == "target" then state.eligible = ns.Auras.TargetEligible() end
    if state.exists then
        local learned = ns.Book.LearnedBuffs()
        ns.Auras.ReadBuffs(unit, learned, state)
        local hadDebuff = state.topDebuff ~= nil and state.debuffInRange ~= false
        if ns.Auras.ReadDebuffs(unit, ns.Book.model.dispelTypes or {}, state) then
            local d = state.topDebuff
            if d then
                local raw, secret = ns.Auras.Range(d.cure and d.cure.id, unit)
                state.debuffInRange = (not secret) and raw or nil
                Engine.LearnSoundDebuff(d)
            end
            if d and state.debuffInRange ~= false and not hadDebuff then Engine.DebuffAlert() end
        end
        local slot = ns.Planner.SlotDef(1)
        local r = slot and slot.highestSingle
        local raw, secret = ns.Auras.Range(r and r.id, unit)
        state.buffInRange = (not secret) and raw or nil
    else
        state.topDebuff, state.abolishing = nil, nil
    end
    local plan = ns.Planner.Plan(unit, state)
    local sig = state.exists and planSig(plan) or "-"
    local changed = sig ~= state.planSig
    state.planSig = sig
    if redraw then
        Engine.ForUnitCells(unit, function(cell)
            ns.Board.RefreshCell(cell)
            ns.Board.RefreshTooltip(cell)
        end)
    end
    return changed
end

function Engine.Replan(unit)
    local state = ns.Planner.states[unit]
    if state then
        ns.Planner.Plan(unit, state)
        state.planSig = state.exists and planSig(state.plan) or "-"
    end
end

function Engine.Mark(unit)
    if not Engine.watched[unit] then return end
    Engine.dirty[unit] = true
    Kit.Defer("EzWoW-SpellControl.flush", Engine.Flush)
end

function Engine.MarkAll()
    for unit in pairs(Engine.watched) do Engine.dirty[unit] = true end
    Kit.Defer("EzWoW-SpellControl.flush", Engine.Flush)
end

local function boardUnitsNow()
    local list = {}
    for unit in pairs(Engine.watched) do
        local s = ns.Planner.states[unit]
        if s and s.exists then list[#list + 1] = unit end
    end
    return list
end

-- the marked units, once per frame
function Engine.Flush()
    if not Engine.started then return end
    local changed, all = {}, false
    local units = {}
    for unit in pairs(Engine.dirty) do units[#units + 1] = unit end
    Engine.dirty = {}
    for _, unit in ipairs(units) do
        if Engine.Rescan(unit, true) then changed[unit] = true end
    end
    -- group buffs: decided from these reads; a change is planned again for everyone
    if not Kit.InCombat() and ns.Planner.UpdateGroupBuffs(boardUnitsNow()) then
        for unit in pairs(Engine.watched) do
            local s = ns.Planner.states[unit]
            if s and s.exists then
                Engine.Replan(unit)
                Engine.ForUnitCells(unit, ns.Board.RefreshCell)
            end
        end
        all = true
    end
    -- (in combat the clicks stay as they are; combat end applies them anyway)
    if not Kit.InCombat() then
        if all then
            ns.Cells.Dirty()
        elseif next(changed) then
            ns.Cells.Dirty(changed)
        end
    end
    ns.Board.UpdateLabels()
end

function Engine.RescanAll()
    for unit in pairs(Engine.watched) do Engine.Rescan(unit, false) end
    if not Kit.InCombat() and ns.Planner.UpdateGroupBuffs(boardUnitsNow()) then
        for unit in pairs(Engine.watched) do Engine.Replan(unit) end
    end
end

-----------------------------------------------------------------------------
-- Debuff sound: out of combat from what we read; in combat (optional) the
-- game plays it for debuffs seen before, on the party (Enum.UnitAuraSoundTrigger)
-----------------------------------------------------------------------------
local lastAlert = 0
function Engine.DebuffAlert()
    if ns.Setting("soundAlert") == false or Kit.InCombat() then return end
    local now = ns.Now()
    if now - lastAlert < 3 then return end
    lastAlert = now
    local function play()
        local kit = _G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING or 8959
        if type(PlaySound) == "function" then pcall(PlaySound, kit, "Master") end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, play) else play() end
end

local SOUND_IDS_MAX, SOUND_HANDLES_MAX = 300, 1500
function Engine.LearnSoundDebuff(d)
    local id = d and d.spellId
    local db = ns.DB()
    if not (id and db) then return end
    db.soundDebuffs = type(db.soundDebuffs) == "table" and db.soundDebuffs or {}
    local list = db.soundDebuffs
    if list[id] then return end
    local n = 0
    for _ in pairs(list) do n = n + 1 end
    if n >= SOUND_IDS_MAX then return end
    list[id] = d.dispelType
    Engine.soundsDirty = true
end

Engine.soundHandles = {}
function Engine.UpdateAuraSounds()
    local ua = _G.C_UnitAuras
    local add = type(ua) == "table" and ua.AddAuraSound
    local remove = type(ua) == "table" and ua.RemoveAuraSound
    local trigger = Enum and Enum.UnitAuraSoundTrigger and Enum.UnitAuraSoundTrigger.Added
    local want = ns.Setting("combatSoundAlert") == true and ns.Setting("soundAlert") ~= false
    if Engine.auraSoundBroken or not (add and remove and trigger) then return end
    if Kit.InCombat() or ns.Auras.Restricted() then return end
    local db = ns.DB() or {}
    local types = ns.Book.model.dispelTypes or {}
    local units = { "player", "party1", "party2", "party3", "party4" }
    local keep = {}
    local count = 0
    if want then
        for id, dtype in pairs(type(db.soundDebuffs) == "table" and db.soundDebuffs or {}) do
            if types[dtype] then
                for _, u in ipairs(units) do
                    count = count + 1
                    if count > SOUND_HANDLES_MAX then break end
                    local key = u .. ":" .. tostring(id)
                    keep[key] = true
                    if not Engine.soundHandles[key] then
                        local ok, handle = pcall(add, trigger, {
                            unitToken = u, spellID = id, soundKitID = (_G.SOUNDKIT and _G.SOUNDKIT.RAID_WARNING) or 8959,
                            outputChannel = "Master", throttleSeconds = 3,
                        })
                        if not ok then
                            Engine.auraSoundBroken = true
                            return
                        end
                        Engine.soundHandles[key] = handle or true
                    end
                end
            end
        end
    end
    -- (new ones first, then the ones no longer wanted)
    for key, handle in pairs(Engine.soundHandles) do
        if not keep[key] then
            if handle ~= true then pcall(remove, handle) end
            Engine.soundHandles[key] = nil
        end
    end
    Engine.soundsDirty = false
end

-----------------------------------------------------------------------------
-- Events
-----------------------------------------------------------------------------
local function rosterChanged()
    Engine.ForgetCells()
    Engine.UpdateWatched()
    for unit, s in pairs(ns.Planner.states) do
        if not Engine.watched[unit] then s.exists = false end
    end
    Engine.MarkAll()
    -- the headers may have given cells other members (a raid member moved to another group): every cell's
    -- clicks are written again; headers and layout wait for the end of combat themselves (a pet class or a
    -- raid that came in combat)
    ns.Cells.Dirty()
    ns.Cells.ConfigureHeaders()
    ns.Board.Layout()
end

-- the spells known (or their names and ranks) changed
function Engine.ModelChanged()
    ns.Sequence.ClearSpellCache()
    Engine.MarkAll()
    ns.Cells.Dirty()
    ns.Board.Layout()
    Engine.soundsDirty = true
end

function Engine.SpellsChanged()
    ns.Book.ForgetInfo()
    local changed = ns.Book.Rebuild()
    if changed then Engine.ModelChanged() end
    if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
end

function ns:OnSpellModelChanged()
    -- (Book.Rebuild calls this; the work above runs from the event)
end

local handlers = {}

handlers.ADDON_LOADED = function(name)
    if name == ADDON_NAME then ns:InitializeDatabase() end
end

handlers.PLAYER_LOGIN = function()
    Engine.Start()
end

handlers.PLAYER_ENTERING_WORLD = function()
    if not Engine.started then return end
    ns.Auras.ForgetRestriction()
    rosterChanged()
end

handlers.GROUP_ROSTER_UPDATE = function()
    Kit.Defer("EzWoW-SpellControl.roster", rosterChanged)
end

handlers.UNIT_PET = function(unit)
    unit = Kit.Str(unit)
    if unit == "player" then
        -- (a pet's dispel comes and goes with the pet)
        Kit.Defer("EzWoW-SpellControl.spells", Engine.SpellsChanged)
    end
    Kit.Defer("EzWoW-SpellControl.roster", rosterChanged)
end

handlers.PLAYER_TARGET_CHANGED = function()
    if ns.Sequence.Reset(true) then Engine.Mark("target") end
    Engine.Mark("target")
end

local function spellsEvent()
    Kit.Defer("EzWoW-SpellControl.spells", Engine.SpellsChanged)
end
handlers.SPELLS_CHANGED = spellsEvent
handlers.LEARNED_SPELL_IN_TAB = spellsEvent
handlers.LEARNED_SPELL_IN_SKILL_LINE = spellsEvent
handlers.TRAIT_CONFIG_UPDATED = spellsEvent
handlers.PLAYER_LEVEL_UP = function(level)
    if ns.TrainerSpells then ns.TrainerSpells.levelOverride = Kit.Num(level) end
    spellsEvent()
end

-- combat starts: lockdown is not on yet, so the clicks are set one last time
handlers.PLAYER_REGEN_DISABLED = function()
    -- (a faded-out board comes back now: its cells can't be shown in combat)
    ns.Board.BeforeCombat()
    ns.Sequence.RestartIdle()
    if not Kit.InCombat() then
        -- the last reads first, so the clicks kept for the fight are up to date
        Engine.Flush()
        Kit.CancelAfterCombat("EzWoW-SpellControl.apply")
        ns.Cells.ApplyAll()
    end
    ns.Auras.ForgetRestriction()
    Engine.MarkAll()
end

handlers.PLAYER_REGEN_ENABLED = function()
    ns.Board.Wake()
    ns.Sequence.Reset(false)
    ns.Auras.ForgetRestriction()
    Engine.MarkAll()
    ns.Cells.Dirty()
    ns.Board.Layout()
    if Engine.soundsDirty then Kit.Defer("EzWoW-SpellControl.sounds", Engine.UpdateAuraSounds) end
end

handlers.PLAYER_DEAD = function()
    ns.Sequence.Reset(false)
    Engine.MarkAll()
end

handlers.SPELL_UPDATE_COOLDOWN = function()
    Kit.Defer("EzWoW-SpellControl.cooldowns", function() ns.Board.refreshAllCellCooldowns(true) end)
end

handlers.BAG_UPDATE_DELAYED = function()
    Kit.Defer("EzWoW-SpellControl.bags", function()
        ns.Board.UpdateLabels()
        if not Kit.InCombat() and ns.Planner.UpdateGroupBuffs(boardUnitsNow()) then
            for unit in pairs(Engine.watched) do Engine.Replan(unit) end
            ns.Cells.Dirty()
        end
    end)
end

handlers.UPDATE_BINDINGS = function()
    ns.Cells.Dirty()
end

local function restrictionEdge()
    ns.Auras.ForgetRestriction()
    Engine.MarkAll()
end
handlers.ADDON_RESTRICTION_STATE_CHANGED = restrictionEdge
handlers.ENCOUNTER_START = restrictionEdge
handlers.ENCOUNTER_END = restrictionEdge

-- "Target is too low level", and the errors of a buff a pet can't take
-- (compared with the game's own texts)
local TARGET_ERRORS = { "SPELL_FAILED_BAD_TARGETS", "SPELL_FAILED_TARGET_NOT_PLAYER",
                        "SPELL_FAILED_TARGET_IS_PLAYER_CONTROLLED", "SPELL_FAILED_BAD_IMPLICIT_TARGETS" }
handlers.UI_ERROR_MESSAGE = function(_, message)
    if Kit.IsSecret(message) or type(message) ~= "string" then return end
    local low = _G.SPELL_FAILED_LOWLEVEL
    if type(low) == "string" and message == low then
        ns.Cells.OnLowLevelError()
        return
    end
    for _, key in ipairs(TARGET_ERRORS) do
        local text = _G[key]
        if type(text) == "string" and message == text then
            ns.Cells.OnTargetError()
            return
        end
    end
end

local function castEvent(_, event, unit, a, b, c)
    unit = Kit.Str(unit)
    if event == "UNIT_SPELLCAST_SENT" then
        if unit == "player" then ns.Sequence.OnSent(Kit.Str(b), Kit.Num(c)) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if ns.Sequence.OnSucceeded(Kit.Num(b), Kit.Str(a)) then
            Kit.Defer("EzWoW-SpellControl.seqRedraw", function()
                for _, cell in ipairs(ns.Cells.list) do
                    if cell.ezRedraw then
                        cell.ezRedraw = nil
                        ns.Board.RefreshCell(cell)
                        ns.Board.RefreshTooltip(cell)
                    end
                end
            end)
        end
    else
        ns.Sequence.OnEnded(Kit.Str(a), Kit.Num(b))
    end
end

for event, fn in pairs(handlers) do
    Kit.On(frame, event, function(_, _, ...) fn(...) end)
end

-----------------------------------------------------------------------------
-- Start (PLAYER_LOGIN: secure frames are made here, also in combat)
-----------------------------------------------------------------------------
local ticker

local function slowPass()
    local board = ns.Board.frame
    if not (Engine.started and board and board:IsVisible()) then return end
    local read = {}
    for _, cell in ipairs(ns.Cells.list) do
        if cell:IsVisible() then
            local unit = ns.Cells.Unit(cell)
            local state = unit and ns.Planner.states[unit]
            if state then
                local changed = read[unit]
                if changed == nil then
                    local dead, connected, eligible = state.dead, state.connected, state.eligible
                    ns.Auras.ReadUnit(unit, state)
                    if unit == "target" then state.eligible = ns.Auras.TargetEligible() end
                    changed = dead ~= state.dead or connected ~= state.connected or eligible ~= state.eligible
                    read[unit] = changed
                    if changed then Engine.Mark(unit) end
                end
                if not changed then ns.Board.RefreshRange(cell) end
            end
        end
    end
end

function Engine.Start()
    if Engine.started then return end
    ns:InitializeDatabase()
    ns.loginWindow = true
    local ok, err = pcall(function()
        ns.Book.Rebuild()
        Engine.UpdateWatched()
        Engine.started = true
        Engine.RescanAll()
        ns.Board.Build()
        ns.Cells.ApplyAll()
    end)
    ns.loginWindow = false
    if not ok then
        local h = geterrorhandler and geterrorhandler()
        if h then pcall(h, err) end
    end
    Engine.started = true
    for _, event in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED",
                             "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }) do
        Kit.OnUnit(CAST_OWNER, event, { "player", "pet" }, castEvent)
    end
    if C_Timer and C_Timer.NewTicker and not ticker then
        ticker = C_Timer.NewTicker(0.5, slowPass)
    end
    if ns.InitUI then ns:InitUI() end
    Kit.Dev.Register("EzWoW-SpellControl", {
        api = 1,
        BoardCells = function() return ns.Board.DevRows() end,
        Windows = function()
            return { "EzWoWSpellControlBoard", "EzWoWSpellControlSettings", "EzWoWSpellControlSpellsByLevel",
                     "EzWoWSpellControlDonate", "EzWoWSpellControlSpellbookPanel" }
        end,
        Slash = function() return { "EZWOWSPELLCONTROL", "EZWOWTALENTBUILD" } end,
        Model = function()
            local m = ns.Book.model
            local buffs = {}
            for _, d in ipairs(m.buffs) do
                buffs[#buffs + 1] = { key = d.key, learned = d.isLearned, top = d.highestSingle and d.highestSingle.id,
                    group = d.highestGroup and d.highestGroup.id }
            end
            return { class = m.class, level = m.level, buffs = buffs,
                dispel1 = m.primary and m.primary.key, dispel2 = m.secondary and m.secondary.key,
                reagentEconomy = ns.Book.reagentEconomy, groupBuffs = ns.Planner.groupSig, gen = ns.Cells.gen }
        end,
    })
    Kit.Defer("EzWoW-SpellControl.sounds", Engine.UpdateAuraSounds)
end

-- (a load after login: started from here)
if Kit.Bool(ns.Ask(IsLoggedIn)) then
    Kit.Defer("EzWoW-SpellControl.start", Engine.Start)
end
