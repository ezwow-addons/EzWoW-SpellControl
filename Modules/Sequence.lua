--===========================================================================
-- EzWoW - Spell Control
-- Modules/Sequence.lua : several missing buffs on one left click
-- Out of combat every new scan moves a buff cell's left click on to the next
-- missing buff. In combat the click cannot change, so while two or more buffs
-- are missing the left click is a /castsequence of the same order: the game
-- moves it on only after a successful cast. The board shows the step the
-- game is at (asked from the game, else followed from the casts).
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall = type, pairs, ipairs, tostring, tonumber, pcall
local Kit = ns.Kit

local Sequence = {}
ns.Sequence = Sequence

local MAX_TEXT = 255
-- The game keeps a sequence's place per sequence text, so every built one
-- gets its own tag in the reset part: letters only and no "t", so the tag
-- never reads as seconds or as "target", "combat", "shift", "ctrl" or "alt".
local TAG_LETTERS = "abcdefghijklmnopqrsuvwxyz"
local tagSerial = 0
local stepCache = {}      -- step text -> spell ID the game takes it for (false: unusable)
local CLICK_WINDOW = 0.5  -- seconds from a click to the cast it sends
local CAST_MAX = 10       -- seconds a cell's own cast may stay unanswered
local clickCell, clickTime

function Sequence.NextTag()
    tagSerial = tagSerial + 1
    local n, tag, base = tagSerial, "", #TAG_LETTERS
    repeat
        local digit = n % base
        tag = TAG_LETTERS:sub(digit + 1, digit + 1) .. tag
        n = math.floor(n / base)
    until n == 0
    return tag
end

-- learned spells changed: a name without a rank may mean another rank now
function Sequence.ClearSpellCache()
    for k in pairs(stepCache) do stepCache[k] = nil end
end

local function readID(fn, id)
    local v = ns.Ask(fn, id)
    return type(v) == "number" and v or nil
end

-- the game's test for "this cast is the step's spell"
function Sequence.CastMatchesStep(stepID, castID)
    if not stepID or not castID then return false end
    if stepID == castID then return true end
    local book = _G.C_SpellBook
    if type(book) ~= "table" then return false end
    return stepID == readID(book.FindSpellOverrideByID, castID) or stepID == readID(book.FindBaseSpellByID, castID)
end

-- spell ID the game keeps for one step text (it looks the lower-cased text
-- up again); nil when it would take it for an item or finds no spell
local function stepSpellID(text)
    local cached = stepCache[text]
    if cached ~= nil then return cached or nil end
    local lower = string.lower(text)
    local found = false
    local getItem = ns.Api("C_Item", "GetItemInfo")
    local isItem = false
    if getItem then
        local ok, name = pcall(getItem, lower)
        isItem = ok and (Kit.IsSecret(name) or name ~= nil)
    end
    if not isItem then
        local id = ns.Ask(ns.Api("C_Spell", "GetSpellIDForSpellIdentifier"), lower)
        if type(id) == "number" then found = id end
    end
    stepCache[text] = found
    return found or nil
end

-- step text the game will match after the cast, and the ID it waits for
local function stepFor(choice)
    local rank = choice and choice.rank
    local want = rank and rank.id
    if not want then return nil end
    for _, text in ipairs({ choice.castText or false, rank.castText or false }) do
        -- "," splits the steps; ";" "[" "]" belong to the macro options
        if type(text) == "string" and text ~= "" and not text:find("[,;%[%]\r\n]") then
            local id = stepSpellID(text)
            if id and Sequence.CastMatchesStep(id, want) then return text, id end
        end
    end
    return nil
end

function Sequence.Drop(cell)
    cell.seq = nil
end

-- Builds (or keeps) the sequence of a buff cell's left click for `order`.
-- Back: the macro body (" reset=... A, B") and the steps, or nil (plain
-- spell). The same input keeps the running sequence and its place.
function Sequence.Prepare(cell, unit, name, order, isTarget)
    if not (unit and type(order) == "table" and order[1] and order[2]) then
        Sequence.Drop(cell)
        return nil
    end
    local reset = isTarget and "combat/target" or "combat"
    local parts = { unit, tostring(name), reset }
    for _, c in ipairs(order) do
        parts[#parts + 1] = tostring(c.castText) .. "#" .. tostring(c.rank and c.rank.id)
    end
    local input = table.concat(parts, "\031")
    local seq = cell.seq
    if seq and seq.input == input then
        for i, step in ipairs(seq.steps) do step.choice = order[i] or step.choice end
        return seq.body, seq
    end
    Sequence.Drop(cell)
    local steps, texts = {}, {}
    for _, c in ipairs(order) do
        local text, id = stepFor(c)
        if not text then break end   -- the steps after it could never be reached
        steps[#steps + 1] = { choice = c, text = text, spellID = id }
        texts[#texts + 1] = text
    end
    if #steps < 2 then return nil end
    local tag = Sequence.NextTag()
    local key
    repeat
        key = "reset=" .. reset .. "/" .. tag .. " " .. table.concat(texts, ", ")
        -- the whole macro with the longest unit token must fit
        if #("/castsequence [@raidpet40,help,nodead] " .. key) <= MAX_TEXT then break end
        steps[#steps] = nil
        texts[#texts] = nil
    until #steps < 2
    if #steps < 2 then return nil end
    -- the game keeps the place under the text its option parser hands on;
    -- any other text would not read as these steps
    local parse = _G.SecureCmdOptionParse
    if type(parse) == "function" then
        local ok, parsed = pcall(parse, "[@player] " .. key)
        if ok and not Kit.IsSecret(parsed) and type(parsed) == "string" and parsed ~= key then
            return nil
        end
    end
    seq = { input = input, key = key, body = " " .. key, steps = steps, ran = false, step = 1, isTarget = isTarget }
    cell.seq = seq
    return seq.body, seq
end

-- the step the next left click casts
function Sequence.StepIndex(cell)
    local seq = cell and cell.seq
    if not seq then return nil end
    local index = 1
    if seq.ran then
        index = seq.step or 1
        local ask = _G.QueryCastSequence
        if type(ask) == "function" then
            local v = ns.Ask(ask, seq.key)
            if type(v) == "number" then index = v end
        end
    end
    if index < 1 or index > #seq.steps then index = 1 end
    return index
end

function Sequence.CurrentChoice(cell)
    local i = Sequence.StepIndex(cell)
    local step = i and cell.seq.steps[i]
    return step and step.choice or nil
end

-- the buffs the following left clicks cast (tooltip), or nil
function Sequence.NextText(cell)
    local i = Sequence.StepIndex(cell)
    if not i then return nil end
    local names = {}
    local steps = cell.seq.steps
    for later = i + 1, #steps do
        local c = steps[later].choice
        names[#names + 1] = (c and (c.display or c.castText)) or steps[later].text
    end
    if #names == 0 then return nil end
    return table.concat(names, ", ")
end

-- PreClick: the cell whose left click runs its sequence (nil otherwise)
function Sequence.NoteClick(cell)
    clickCell, clickTime = cell, ns.Now()
    if cell and cell.seq then cell.seq.ran = true end
end

local function isClickedStep(cell, spellID)
    if not (cell and spellID and cell.seq) then return false end
    local i = Sequence.StepIndex(cell)
    local step = i and cell.seq.steps[i]
    return step ~= nil and Sequence.CastMatchesStep(step.spellID, spellID)
end

-- the player's cast was sent: the clicked cell's own when it is its step
function Sequence.OnSent(castGUID, spellID)
    local cell = clickCell
    clickCell = nil
    if not castGUID or ns.Now() - (clickTime or 0) > CLICK_WINDOW then return end
    if isClickedStep(cell, spellID) then
        cell.seq.ownCast, cell.seq.ownCastAt = castGUID, ns.Now()
    end
end

-- failed or interrupted: no longer on its way
function Sequence.OnEnded(castGUID, spellID)
    if isClickedStep(clickCell, spellID) then clickCell = nil end
    if not castGUID then return end
    for cell in ns.Cells.EachBuffCell() do
        if cell.seq and cell.seq.ownCast == castGUID then cell.seq.ownCast = nil end
    end
end

-- A cast went through: the game moves every running sequence whose current
-- step is that spell, whatever the target. Out of combat a sequence moved on
-- by a cast not its own starts again (new tag); in combat the cell shows
-- what the game will cast. Back: true when a cell should be redrawn.
function Sequence.OnSucceeded(castID, castGUID)
    local canRestart = not Kit.InCombat()
    local any = false
    for cell in ns.Cells.EachBuffCell() do
        local seq = cell.seq
        if seq then
            local own = castGUID ~= nil and seq.ownCast == castGUID
            if own then seq.ownCast = nil end
            if seq.ran then
                any = true
                cell.ezRedraw = true
                local i = seq.step or 1
                local step = seq.steps[i]
                if castID and step and Sequence.CastMatchesStep(step.spellID, castID) then
                    if canRestart and not own then
                        Sequence.Drop(cell)
                        ns.Cells.Dirty()
                    elseif i >= #seq.steps then
                        seq.step, seq.ran = 1, false   -- last step done: back to the start
                    else
                        seq.step = i + 1
                    end
                end
            end
        end
    end
    return any
end

-- combat starts (attributes can still be set): a sequence at its first step
-- with no own cast on the way gets a new tag, so the same spell cast
-- elsewhere in combat cannot move it on
function Sequence.RestartIdle()
    if Kit.InCombat() then return end
    local now = ns.Now()
    for cell in ns.Cells.EachBuffCell() do
        local seq = cell.seq
        if seq and seq.ran and Sequence.StepIndex(cell) == 1 then
            local onItsWay = seq.ownCast and (now - (seq.ownCastAt or 0)) < CAST_MAX
            if not onItsWay then Sequence.Drop(cell) end
        end
    end
end

-- the game restarts its sequences at combat end and death, the target
-- cell's one on a new target. Back: true when a running one was restarted.
function Sequence.Reset(targetOnly)
    local any = false
    for cell in ns.Cells.EachBuffCell() do
        local seq = cell.seq
        if seq and (not targetOnly or seq.isTarget) then
            if seq.ran then
                any = true
                cell.ezRedraw = true
            end
            seq.ran, seq.step = false, 1
        end
    end
    return any
end
