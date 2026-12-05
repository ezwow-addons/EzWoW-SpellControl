--===========================================================================
-- EzWoW - Spell Control
-- Modules/Cells.lua : the secure part of the board
--   * party / raid cells under the game's secure group headers (one header
--     per raid group, the first also shows the party), the target cell
--     watched by the game: every member and the target get a cell, also when
--     they come in combat
--   * a pet (summon) is a small box under its owner's cell: each member cell
--     has one, whose unit a secure snippet sets from the owner's unit (also
--     in combat); the game shows it while the pet is there (unit watch).
--     Rows get the room for it while someone in the group can have a pet
--   * every secure frame is made at login (also after a /reload in combat)
--   * a click is always a macro built from parts kept on the cell and the
--     cell's unit: "/cast [@unit,help,nodead] Spell(Rank)". When the header
--     gives the cell another unit in combat, a secure snippet builds the text
--     for the new unit, so a click never brings up the targeting cursor
--   * what each click casts is decided out of combat (Kit.AfterCombat) and
--     kept as cell.bound; the board shows cell.bound, so the picture always
--     says what a click casts, in combat too
--   * Ctrl + wheel turns the left-click buff only while the mouse is on a
--     cell (a binding made by a secure snippet on enter, removed on leave);
--     the board never takes the mouse wheel otherwise
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall, next = type, pairs, ipairs, tostring, tonumber, pcall, next
local Kit = ns.Kit

local Cells = {}
ns.Cells = Cells

Cells.sections = {}
Cells.list = {}          -- every cell, both sections
Cells.gen = 0            -- wanted binding generation
Cells.built = false

local SECTION_NAMES = {
    buff = { prefix = "EzWoWSpellControlCell", role = "BUFF" },
    cleanse = { prefix = "EzWoWCleanseSlotCell", role = "CLEANSE" },
}
Cells.SECTION_NAMES = SECTION_NAMES
local GROUPS = 8
local PRECREATE = 5      -- buttons made at login per header (a group or the party is at most 5)

-----------------------------------------------------------------------------
-- Secure snippets (restricted code; plain Lua 5.1)
-----------------------------------------------------------------------------
-- builds the four click macros from the parts kept on the cell and its unit
-- (runs when the header changes the unit, and on "ezsc-rebuild")
Cells.ATTR_SNIPPET = [[
if name ~= "unit" and name ~= "ezsc-rebuild" then return end
if name == "unit" then
    local pet = self:GetFrameRef("ezpet")
    if pet then
        local p = nil
        if value == "player" then
            p = "pet"
        elseif type(value) == "string" then
            local n = value:match("^party(%d)$")
            if n then
                p = "partypet" .. n
            else
                n = value:match("^raid(%d+)$")
                if n then p = "raidpet" .. n end
            end
        end
        pet:SetAttribute("unit", p)
    end
end
local u = self:GetAttribute("unit")
if name == "unit" then u = value end
if not u then return end
for i = 1, 4 do
    local body = self:GetAttribute("ezsc-body" .. i)
    if body then
        local text = (self:GetAttribute("ezsc-pre" .. i) or "") .. (self:GetAttribute("ezsc-cmd" .. i) or "/cast")
            .. " [@" .. u .. (self:GetAttribute("ezsc-cond" .. i) or "") .. "]"
        if self:GetAttribute("ezsc-harm" .. i) then
            text = text .. "[@" .. u .. ",harm,nodead]"
        end
        local key = "macrotext" .. (2 - (i % 2))
        if i > 2 then key = "ctrl-" .. key end
        self:SetAttribute(key, text .. body)
    end
end
]]

-- Ctrl + wheel on a buff cell: the next / previous learned buff on the left click
Cells.WHEEL_SNIPPET = [[
if button ~= "EzWheelUp" and button ~= "EzWheelDown" then return end
local n = tonumber(self:GetAttribute("ezw-n")) or 0
if n < 2 then return false end
local i = tonumber(self:GetAttribute("ezw-i")) or 1
if button == "EzWheelDown" then
    i = (i % n) + 1
else
    i = ((i - 2) % n) + 1
end
local cast = self:GetAttribute("ezw-" .. i)
if not cast then return false end
self:SetAttribute("ezw-i", i)
self:SetAttribute("ezsc-pre1", nil)
self:SetAttribute("ezsc-cmd1", "/cast")
self:SetAttribute("ezsc-cond1", self:GetAttribute("ezsc-wcond"))
self:SetAttribute("ezsc-harm1", nil)
self:SetAttribute("ezsc-body1", " " .. cast)
self:SetAttribute("ezsc-pre3", nil)
self:SetAttribute("ezsc-cmd3", "/cast")
self:SetAttribute("ezsc-cond3", self:GetAttribute("ezsc-wcond"))
self:SetAttribute("ezsc-harm3", nil)
self:SetAttribute("ezsc-body3", " " .. cast)
self:SetAttribute("ezsc-rebuild", (tonumber(self:GetAttribute("ezsc-rebuild")) or 0) + 1)
self:CallMethod("EzwWheelPick", i)
return false
]]

Cells.ENTER_SNIPPET = [[
if self:GetAttribute("ezsc-wheel") then
    local name = self:GetName()
    if name then
        self:SetBindingClick(true, "CTRL-MOUSEWHEELUP", name, "EzWheelUp")
        self:SetBindingClick(true, "CTRL-MOUSEWHEELDOWN", name, "EzWheelDown")
    end
end
]]

Cells.LEAVE_SNIPPET = [[
self:ClearBindings()
]]

-- size of header buttons made later (in combat): the header's numbers
Cells.INIT_SNIPPET = [[
local header = self:GetParent()
self:SetWidth(header:GetAttribute("ezsc-w") or 30)
self:SetHeight(header:GetAttribute("ezsc-h") or 34)
]]

-- the pet unit of an owner's unit, the same way the snippet does
function Cells.PetUnitOf(unit)
    if unit == "player" then return "pet" end
    if type(unit) ~= "string" then return nil end
    local n = unit:match("^party(%d)$")
    if n then return "partypet" .. n end
    n = unit:match("^raid(%d+)$")
    if n then return "raidpet" .. n end
    return nil
end

function Cells.IsPetUnit(unit)
    return type(unit) == "string" and (unit == "pet" or unit:find("^partypet%d") ~= nil or unit:find("^raidpet%d") ~= nil)
end

-- side of a pet's box (the cell size given)
function Cells.PetSize(size)
    return math.max(12, math.floor((size or 30) * 0.55 + 0.5))
end

-- the macro text the snippet builds, built the same way in Lua (out of combat)
function Cells.MacroText(parts, unit)
    if not (parts and parts.body and unit) then return nil end
    local text = (parts.pre or "") .. (parts.cmd or "/cast") .. " [@" .. unit .. (parts.cond or "") .. "]"
    if parts.harm then text = text .. "[@" .. unit .. ",harm,nodead]" end
    return text .. parts.body
end

-----------------------------------------------------------------------------
-- Cells
-----------------------------------------------------------------------------
function Cells.EachBuffCell()
    local list, i = Cells.list, 0
    return function()
        while true do
            i = i + 1
            local c = list[i]
            if not c then return nil end
            if c.ezRole == "BUFF" then return c end
        end
    end
end

-- the unit a cell stands for now (the header may change it in combat)
function Cells.Unit(cell)
    if not cell then return nil end
    local ok, u = pcall(cell.GetAttribute, cell, "unit")
    u = ok and Kit.Str(u) or nil
    if u == "" then return nil end
    return u
end

local function wrap(cell, script, body)
    if type(SecureHandlerWrapScript) ~= "function" or not Cells.handler then return false end
    return (pcall(SecureHandlerWrapScript, cell, script, Cells.handler, body))
end

-- one cell (a header button or a target cell): look, scripts, secure snippets.
-- Done once per cell, out of combat or at login.
function Cells.Setup(cell, section)
    if cell.ezSetup then return end
    cell.ezSetup = true
    cell.ezSection = section.key
    cell.ezRole = section.role
    cell.sectionRole = section.role     -- (read by the developer check's old reader)
    cell._attrs = {}
    Cells.list[#Cells.list + 1] = cell
    pcall(cell.RegisterForClicks, cell, "AnyUp")
    if ns.Board and ns.Board.DecorateCell then ns.Board.DecorateCell(cell) end
    cell:SetScript("PreClick", function(self, button) Cells.OnPreClick(self, button) end)
    cell:SetScript("PostClick", function(self, button) Cells.OnPostClick(self, button) end)
    cell:SetScript("OnEnter", function(self) if ns.Board then ns.Board.CellEnter(self) end end)
    cell:SetScript("OnLeave", function(self) if ns.Board then ns.Board.CellLeave(self) end end)
    cell.EzwWheelPick = function(self, index) Cells.OnWheelPick(self, index) end
    -- (a member cell: its pet's box first, so the snippet finds it)
    if not (cell.ezTarget or cell.ezPet) then Cells.MakePet(cell, section) end
    wrap(cell, "OnAttributeChanged", Cells.ATTR_SNIPPET)
    wrap(cell, "OnEnter", Cells.ENTER_SNIPPET)
    wrap(cell, "OnLeave", Cells.LEAVE_SNIPPET)
    wrap(cell, "OnHide", Cells.LEAVE_SNIPPET)
    if section.role == "BUFF" then wrap(cell, "OnClick", Cells.WHEEL_SNIPPET) end
    pcall(cell.SetAttribute, cell, "alt-type1", "target")
    cell._attrs["alt-type1"] = "target"
    if cell.ezPetCell then
        pcall(cell.ezPetCell.SetAttribute, cell.ezPetCell, "unit", Cells.PetUnitOf(Cells.Unit(cell)))
    end
end

-- the small box of a member cell's pet (out of combat or at login): a secure
-- unit button inside the owner, hidden until the layout gives it room
function Cells.MakePet(owner, section)
    if owner.ezPetCell then return owner.ezPetCell end
    local name = owner:GetName()
    local ok, pet = pcall(CreateFrame, "Button", name and (name .. "Pet") or nil, owner, "SecureUnitButtonTemplate")
    if not ok or not pet then return nil end
    pet.ezPet, pet.ezOwner = true, owner
    owner.ezPetCell = pet
    pcall(pet.Hide, pet)
    local setRef = _G.SecureHandlerSetFrameRef
    if type(setRef) == "function" then
        pcall(setRef, owner, "ezpet", pet)
    elseif type(GetFrameHandle) == "function" then
        local okH, handle = pcall(GetFrameHandle, pet)
        if okH and handle then pcall(owner.SetAttribute, owner, "frameref-ezpet", handle) end
    end
    -- (out of combat the box also follows from here, in case the snippet could not)
    owner:HookScript("OnAttributeChanged", function(_, name, value)
        if name ~= "unit" or not ns.Protectable() then return end
        local want = Cells.PetUnitOf(Kit.Str(value))
        if Cells.Unit(pet) ~= want then pcall(pet.SetAttribute, pet, "unit", want) end
    end)
    Cells.Setup(pet, section)
    return pet
end

-- room under the rows for pets: the setting is on and someone in the group
-- has a pet or a class that has one (decided out of combat)
local PET_CLASSES = { HUNTER = true, WARLOCK = true }
function Cells.PetRoom()
    local db = ns.DB() or {}
    if db.showPets == false then return false end
    local raid = Kit.Bool(ns.Ask(IsInRaid)) == true
    local owners, pets = { "player" }, { "pet" }
    for i = 1, raid and 40 or 4 do
        owners[#owners + 1] = (raid and "raid" or "party") .. i
        pets[#pets + 1] = (raid and "raidpet" or "partypet") .. i
    end
    for _, u in ipairs(pets) do
        if Kit.Bool(ns.Ask(UnitExists, u)) == true then return true end
    end
    for _, u in ipairs(owners) do
        local ok, _, token = pcall(UnitClass, u)
        token = ok and Kit.Str(token) or nil
        if token and PET_CLASSES[token] then return true end
    end
    return false
end

-- header buttons not set up yet (made by the header after login)
function Cells.AdoptChildren(section)
    local any = false
    for _, h in ipairs(section.headers) do
        local i = 1
        while true do
            local ok, child = pcall(h.GetAttribute, h, "child" .. i)
            if not ok or type(child) ~= "table" then break end
            if not child.ezSetup then
                if not ns.Protectable() then
                    -- (a button the header made in combat: set up when combat ends;
                    -- a whole group's buttons are made at login, so this is rare)
                    Kit.AfterCombat("EzWoW-SpellControl.adopt", function()
                        for _, s in pairs(Cells.sections) do Cells.AdoptChildren(s) end
                        Cells.Dirty()
                    end)
                else
                    Cells.Setup(child, section)
                    any = true
                end
            end
            i = i + 1
        end
    end
    return any
end

local function headerAttrs(h, attrs)
    for k, v in pairs(attrs) do pcall(h.SetAttribute, h, k, v) end
end

-- builds both sections' secure frames under the board (login, any combat state)
function Cells.Build(board)
    if Cells.built then return end
    Cells.built = true
    local okH, handler = pcall(CreateFrame, "Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    Cells.handler = okH and handler or nil
    for _, key in ipairs({ "buff", "cleanse" }) do
        local names = SECTION_NAMES[key]
        local section = { key = key, role = names.role, headers = {} }
        Cells.sections[key] = section
        for g = 1, GROUPS do
            local ok, h = pcall(CreateFrame, "Frame", names.prefix .. "G" .. g, board, "SecureGroupHeaderTemplate")
            if ok and h then
                h.ezSection, h.ezGroup = key, g
                headerAttrs(h, {
                    template = "SecureUnitButtonTemplate", templateType = "Button",
                    point = "LEFT", xOffset = 4, yOffset = 0, columnAnchorPoint = "TOP", columnSpacing = 0,
                    unitsPerColumn = 5, maxColumns = 5, sortMethod = "INDEX", minWidth = 0.1, minHeight = 0.1,
                    initialConfigFunction = Cells.INIT_SNIPPET,
                    showRaid = true, showParty = g == 1, showPlayer = true,
                    showSolo = g == 1, groupFilter = tostring(g),
                })
                -- buttons for a whole group now (secure frames can't be set up in combat)
                pcall(h.SetAttribute, h, "startingIndex", -(PRECREATE - 1))
                pcall(h.Show, h)
                pcall(h.SetAttribute, h, "startingIndex", 1)
                section.headers[#section.headers + 1] = h
            end
        end
        local ok, target = pcall(CreateFrame, "Button", names.prefix .. "Target", board, "SecureUnitButtonTemplate")
        if ok and target then
            pcall(target.SetAttribute, target, "unit", "target")
            target.ezTarget = true
            section.target = target
        end
        Cells.AdoptChildren(section)
        if section.target then Cells.Setup(section.target, section) end
    end
    Cells.ConfigureHeaders()
end

-- header settings (out of combat): columns, sizes, solo, raid groups, target cell
function Cells.ConfigureHeaders()
    if not Cells.built then return end
    if not ns.Protectable() then
        Kit.AfterCombat("EzWoW-SpellControl.headers", Cells.ConfigureHeaders)
        return
    end
    local db = ns.DB() or {}
    local size = ns:GetCellSize()
    local cols = math.max(1, math.min(10, tonumber(db.columns) or 5))
    if tonumber(db.manualWidth) then
        cols = math.max(1, math.min(10, math.floor((db.manualWidth - 16) / (size + 4))))
    end
    local groups = type(db.raidGroups) == "table" and db.raidGroups or {}
    -- a member row: the picture, then the pets' boxes (when there is room), then the gap
    local room = Cells.PetRoom()
    local petSize = Cells.PetSize(size)
    local extra = room and (petSize + 2) or 0
    Cells.petRoom = room
    local sizeSig = size .. ":" .. cols .. ":" .. #Cells.list .. ":" .. extra
    local resize = Cells.sizeSig ~= sizeSig
    Cells.sizeSig = sizeSig
    for _, section in pairs(Cells.sections) do
        for _, h in ipairs(section.headers) do
            local g = h.ezGroup
            local attrs = {
                unitsPerColumn = cols, maxColumns = math.ceil(5 / cols) + 1,
                ["ezsc-w"] = size, ["ezsc-h"] = size + 4 + extra,
                showSolo = (g == 1) and db.showSolo ~= false,
                groupFilter = (groups[g] == false) and "0" or tostring(g),
            }
            for k, v in pairs(attrs) do
                if h["ezA_" .. k] ~= v then
                    h["ezA_" .. k] = v
                    pcall(h.SetAttribute, h, k, v)
                end
            end
        end
        if resize then
            for _, cell in ipairs(Cells.list) do
                if cell.ezSection == section.key then
                    if cell.ezPet then
                        pcall(cell.SetSize, cell, petSize, petSize)
                        pcall(cell.SetHitRectInsets, cell, 0, 0, 0, 0)
                        pcall(cell.ClearAllPoints, cell)
                        pcall(cell.SetPoint, cell, "TOP", cell.ezOwner, "TOP", 0, -(size + 2))
                    else
                        local h = cell.ezTarget and (size + 4) or (size + 4 + extra)
                        pcall(cell.SetSize, cell, size, h)
                        -- only the picture takes clicks: below it are the pet's box and the gap to the next row
                        pcall(cell.SetHitRectInsets, cell, 0, 0, 0, h - size)
                    end
                    if cell.face and not cell.ezPet then cell.face:SetHeight(size) end
                end
            end
            -- (a header lays its buttons out again when one of its attributes changes)
            for _, h in ipairs(section.headers) do
                h.ezLayoutStamp = (h.ezLayoutStamp or 0) + 1
                pcall(h.SetAttribute, h, "ezsc-layout", h.ezLayoutStamp)
            end
        end
    end
    -- the pets' boxes: shown by the game while the pet is there, only with room for them
    for _, cell in ipairs(Cells.list) do
        if cell.ezPet and cell.ezWatched ~= room then
            cell.ezWatched = room
            if room and type(RegisterUnitWatch) == "function" then
                pcall(RegisterUnitWatch, cell)
            else
                if type(UnregisterUnitWatch) == "function" then pcall(UnregisterUnitWatch, cell) end
                pcall(cell.Hide, cell)
            end
        end
    end
end

-- The target cell: shown by the game while a friendly target outside the
-- group is there (a state driver: also in combat, also for a target picked in
-- combat); hidden while the section is folded, the board faded out or the
-- cell turned off. "Keep" (keepTargetCell) keeps its row on the board; else
-- it hangs under the board when it shows.
Cells.TARGET_DRIVER = "[@target,help,noparty,noraid] show; hide"

function Cells.TargetMode()
    local db = ns.DB() or {}
    if db.showTarget == false then return "off" end
    if db.keepTargetCell == false then return "loose" end
    return "keep"
end

-- out of combat (layout)
function Cells.ConfigureTarget(section, hidden)
    local t = section.target
    if not t then return end
    local want = Cells.TargetMode() ~= "off" and not hidden
    if t.ezDriver == want then return end
    t.ezDriver = want
    if want then
        if type(RegisterAttributeDriver) == "function" then
            pcall(RegisterAttributeDriver, t, "state-visibility", Cells.TARGET_DRIVER)
        end
    else
        if type(UnregisterAttributeDriver) == "function" then pcall(UnregisterAttributeDriver, t, "state-visibility") end
        pcall(t.Hide, t)
    end
end

-----------------------------------------------------------------------------
-- What a cell's clicks cast (decided out of combat)
-----------------------------------------------------------------------------
local HELP = ",help,nodead"

local function spellParts(choice)
    if not (choice and choice.castText) then return nil end
    return { cmd = "/cast", cond = HELP, body = " " .. choice.castText }
end

-- choices for a cell with no unit yet: the slot buffs at their highest rank
local function unitless(slot)
    local def = ns.Planner.SlotDef(slot)
    if not def then return nil end
    return (ns.Book.SelectRank(def, nil, false, false))
end

function Cells.Binding(cell, unit)
    local b = { role = cell.ezRole, unit = unit, gen = Cells.gen, parts = {} }
    local state = unit and ns.Planner.states[unit]
    local plan = state and state.exists and state.plan or nil
    -- the target cell without a friendly target: the slot buffs (never a rank for an enemy)
    if cell.ezTarget and state and not state.eligible then plan = nil end
    local left, right
    if plan then
        left, right = plan.slot1, plan.slot2
    else
        left, right = unitless(1), unitless(2)
    end
    if cell.ezRole == "CLEANSE" then
        local model = ns.Book.model
        local pre = (ns.Setting("stopcastDispel") ~= false) and "/stopcasting\n" or ""
        for i, d in ipairs({ model.primary or false, model.secondary or false }) do
            if d and d.name then
                b.parts[i] = {
                    -- (no /stopcasting for a pet's spell: it would stop the player's cast for nothing)
                    pre = d.isPetSpell and "" or pre, cmd = "/cast", cond = HELP,
                    harm = d.harmToo and true or nil, body = " " .. d.name,
                }
                b["dispel" .. i] = d
            end
        end
        b.parts[3], b.parts[4] = spellParts(left), spellParts(right)
        b.left, b.right = left, right
        return b
    end
    b.left, b.right = left, right
    b.parts[1] = spellParts(left)
    b.parts[2] = spellParts(right)
    -- several missing buffs: the left click runs them one after another
    if plan and left and plan.order[1] and plan.order[2] and plan.order[1].def == left.def then
        local body, seq = ns.Sequence.Prepare(cell, unit, state.name, plan.order, cell.ezTarget)
        if body then
            b.parts[1] = { cmd = "/castsequence", cond = HELP, body = body }
            b.seq = seq
        end
    else
        ns.Sequence.Drop(cell)
    end
    b.parts[3] = b.parts[1]
    b.parts[4] = b.parts[2]
    -- Ctrl + wheel choices
    local wheel = plan and ns.Planner.WheelChoices(plan) or {}
    if #wheel >= 2 then
        b.wheel = wheel
        b.wheelIndex = 1
        for i, c in ipairs(wheel) do
            if left and c.def == left.def then b.wheelIndex = i break end
        end
    end
    return b
end

-- the player has their own Ctrl + wheel binding: never taken over
function Cells.WheelFree()
    local fn = _G.GetBindingAction
    if type(fn) ~= "function" then return true end
    for _, key in ipairs({ "CTRL-MOUSEWHEELUP", "CTRL-MOUSEWHEELDOWN" }) do
        local ok, action = pcall(fn, key, true)
        -- (our own binding of the cell under the mouse is not the player's)
        if ok and type(action) == "string" and action ~= "" and not action:find(":EzWheel", 1, true) then
            return false
        end
    end
    return true
end

local ALWAYS = { macrotext1 = true, macrotext2 = true, ["ctrl-macrotext1"] = true, ["ctrl-macrotext2"] = true }

-- out of combat only (callers go through Kit.AfterCombat)
function Cells.Apply(cell)
    if not ns.Protectable() then return false end
    local unit = Cells.Unit(cell)
    local b = Cells.Binding(cell, unit)
    local written = {}
    local function set(key, value)
        written[key] = true
        if not ALWAYS[key] and cell._attrs[key] == value then return end
        cell._attrs[key] = value
        pcall(cell.SetAttribute, cell, key, value)
    end
    set("alt-type1", "target")
    for i = 1, 4 do
        local p = b.parts[i]
        local suffix = tostring(i)
        if p then
            set("ezsc-pre" .. suffix, p.pre)
            set("ezsc-cmd" .. suffix, p.cmd)
            set("ezsc-cond" .. suffix, p.cond)
            set("ezsc-harm" .. suffix, p.harm)
            set("ezsc-body" .. suffix, p.body)
        end
    end
    set("type1", b.parts[1] and "macro" or (cell.ezRole == "BUFF" and "target" or nil))
    set("type2", b.parts[2] and "macro" or nil)
    set("ctrl-type1", b.parts[3] and "macro" or nil)
    set("ctrl-type2", b.parts[4] and "macro" or nil)
    if unit then
        set("macrotext1", Cells.MacroText(b.parts[1], unit))
        set("macrotext2", Cells.MacroText(b.parts[2], unit))
        set("ctrl-macrotext1", Cells.MacroText(b.parts[3], unit))
        set("ctrl-macrotext2", Cells.MacroText(b.parts[4], unit))
    end
    if b.wheel then
        set("ezw-n", #b.wheel)
        for i, c in ipairs(b.wheel) do set("ezw-" .. i, c.castText) end
        set("ezw-i", b.wheelIndex)
        set("ezsc-wcond", HELP)
        set("ezsc-wheel", Cells.WheelFree() and true or nil)
    else
        set("ezw-n", 0)
    end
    -- what this generation did not write goes (old choices, a shorter wheel list)
    for key in pairs(cell._attrs) do
        if not written[key] then
            cell._attrs[key] = nil
            pcall(cell.SetAttribute, cell, key, nil)
        end
    end
    cell.bound = b
    cell.wheelPick = nil
    cell.appliedGen = Cells.gen
    return true
end

Cells.pendingAll, Cells.pendingUnits = false, {}

-- every cell (login, combat start, combat end)
function Cells.ApplyAll()
    if not ns.Protectable() then
        Cells.pendingAll = true
        Kit.AfterCombat("EzWoW-SpellControl.apply", Cells.ApplyPending)
        return false
    end
    Cells.pendingAll, Cells.pendingUnits = false, {}
    for _, section in pairs(Cells.sections) do Cells.AdoptChildren(section) end
    for _, cell in ipairs(Cells.list) do Cells.Apply(cell) end
    if ns.Board and ns.Board.RefreshAll then ns.Board.RefreshAll() end
    return true
end

-- what was marked: every cell, or the cells of the marked units
function Cells.ApplyPending()
    if not ns.Protectable() then
        Kit.AfterCombat("EzWoW-SpellControl.apply", Cells.ApplyPending)
        return false
    end
    if Cells.pendingAll then return Cells.ApplyAll() end
    local units = Cells.pendingUnits
    Cells.pendingUnits = {}
    if next(units) == nil then return true end
    for _, cell in ipairs(Cells.list) do
        local u = Cells.Unit(cell)
        if u and units[u] then
            Cells.Apply(cell)
            if ns.Board then
                ns.Board.EnsureAuraDisplay(cell)
                ns.Board.RefreshCell(cell)
                ns.Board.RefreshTooltip(cell)
            end
        end
    end
    return true
end

-- something that changes the clicks changed (units: a set of unit tokens, nil
-- for every cell): applied on the next frame, or at the end of combat
function Cells.Dirty(units)
    Cells.gen = Cells.gen + 1
    if units then
        for u in pairs(units) do Cells.pendingUnits[u] = true end
    else
        Cells.pendingAll = true
    end
    Kit.Defer("EzWoW-SpellControl.dirty", function()
        Kit.AfterCombat("EzWoW-SpellControl.apply", Cells.ApplyPending)
    end)
end

-- true while the clicks of this cell wait for a change (in combat)
function Cells.Stale(cell)
    if Cells.pendingAll then return true end
    local u = Cells.Unit(cell)
    return u ~= nil and Cells.pendingUnits[u] == true
end

-----------------------------------------------------------------------------
-- What the left click casts now: a Ctrl + wheel pick, the sequence's step,
-- or the applied choice
-----------------------------------------------------------------------------
function Cells.LeftChoice(cell)
    local b = cell and cell.bound
    if not b then return nil end
    if cell.wheelPick and b.wheel and b.wheel[cell.wheelPick] then return b.wheel[cell.wheelPick] end
    if b.seq and cell.seq == b.seq then
        local step = ns.Sequence.CurrentChoice(cell)
        if step then return step end
    end
    return b.left
end

function Cells.RightChoice(cell)
    local b = cell and cell.bound
    return b and b.right or nil
end

-- the spell ID a click sends (for the cooldown and the "too low" note)
function Cells.ClickSpellID(cell, button)
    local b = cell and cell.bound
    if not b then return nil end
    local ctrl = Kit.Bool(ns.Ask(IsControlKeyDown))
    if b.role == "CLEANSE" then
        if ctrl then
            local c = (button == "RightButton") and b.right or b.left
            return c and c.rank and c.rank.id
        end
        local d = (button == "RightButton") and b.dispel2 or b.dispel1
        return d and d.id
    end
    local c = (button == "RightButton") and b.right or Cells.LeftChoice(cell)
    return c and c.rank and c.rank.id
end

-----------------------------------------------------------------------------
-- Clicks and the wheel
-----------------------------------------------------------------------------
Cells.lastClick = nil

function Cells.OnPreClick(cell, button)
    local alt = Kit.Bool(ns.Ask(IsAltKeyDown))
    local shift = Kit.Bool(ns.Ask(IsShiftKeyDown))
    local unit = Cells.Unit(cell)
    -- a left click without Alt / Shift runs the sequence (a wheel pick is a plain spell)
    local runsSeq = cell.ezRole == "BUFF" and button == "LeftButton" and not alt and not shift
        and not cell.wheelPick and cell.bound and cell.bound.seq and cell.seq == cell.bound.seq
    ns.Sequence.NoteClick(runsSeq and cell or nil)
    if alt or shift then
        Cells.lastClick = nil
        return
    end
    local state = unit and ns.Planner.states[unit]
    -- the buff this click casts (a pet may refuse it)
    local b, choice = cell.bound, nil
    if b and (b.role == "BUFF" or Kit.Bool(ns.Ask(IsControlKeyDown)) == true) then
        choice = (button == "RightButton") and b.right or Cells.LeftChoice(cell)
    end
    Cells.lastClick = {
        cell = cell, unit = unit, at = ns.Now(),
        spellID = Cells.ClickSpellID(cell, button),
        level = state and state.level or Kit.Num(ns.Ask(UnitLevel, unit or "none")),
        defKey = choice and choice.def and choice.def.key or nil,
        -- (only a pet's box teaches: the target cell shows NPCs and companions too)
        notPlayer = state and state.exists and state.isPlayer == false and Cells.IsPetUnit(unit) or false,
    }
end

function Cells.OnPostClick(cell)
    if ns.Board and ns.Board.AfterClick then ns.Board.AfterClick(cell) end
end

-- "target is too low level" right after a click: that rank needs a higher level
function Cells.OnLowLevelError()
    local c = Cells.lastClick
    Cells.lastClick = nil
    if not (c and c.spellID and c.level) or ns.Now() - c.at > 0.5 then return false end
    if not ns.Book.NoteLowLevel(c.spellID, c.level) then return false end
    if c.unit and ns.Engine and ns.Engine.Replan then ns.Engine.Replan(c.unit) end
    Cells.Dirty()
    return true
end

-- "invalid target" right after a buff click on a pet or another summon: that
-- buff is not offered to pets any more (kept in the settings)
function Cells.OnTargetError()
    local c = Cells.lastClick
    Cells.lastClick = nil
    if not (c and c.defKey and c.notPlayer) or ns.Now() - c.at > 0.5 then return false end
    local db = ns.DB()
    if not db then return false end
    if type(db.notForPets) ~= "table" then db.notForPets = {} end
    if db.notForPets[c.defKey] then return false end
    db.notForPets[c.defKey] = true
    for unit, s in pairs(ns.Planner.states) do
        if s.exists and s.isPlayer == false and ns.Engine and ns.Engine.Replan then ns.Engine.Replan(unit) end
    end
    Cells.Dirty()
    return true
end

function Cells.OnWheelPick(cell, index)
    index = tonumber(index)
    local b = cell.bound
    if not (b and b.wheel and index and b.wheel[index]) then return end
    cell.wheelPick = index
    -- (these attributes changed behind the cache: written again next time)
    for _, k in ipairs({ "ezw-i", "ezsc-pre1", "ezsc-cmd1", "ezsc-cond1", "ezsc-harm1", "ezsc-body1",
                         "ezsc-pre3", "ezsc-cmd3", "ezsc-cond3", "ezsc-harm3", "ezsc-body3", "ezsc-rebuild" }) do
        cell._attrs[k] = "\001stale"
    end
    if not Kit.InCombat() then
        local unit = Cells.Unit(cell)
        if unit then
            ns.Planner.NoteWheelPick(unit, b.wheel[index], ns.Planner.states[unit])
            if ns.Engine and ns.Engine.Replan then ns.Engine.Replan(unit) end
            Cells.Dirty({ [unit] = true })
        end
    end
    if ns.Board and ns.Board.RefreshCell then
        ns.Board.RefreshCell(cell)
        ns.Board.RefreshTooltip(cell)
    end
end
