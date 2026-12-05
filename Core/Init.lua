--===========================================================================
-- EzWoW - Spell Control
-- Core/Init.lua : saved settings, numbered migrations, small shared helpers
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, select, pcall, tostring = type, pairs, ipairs, select, pcall, tostring

local Kit = ns.Kit or _G.EzWoWKit
ns.Kit = Kit

ns.CHAT_PREFIX = "|cff5CE0B8EzWoW - Spell Control:|r "
ns.SMALL_CELL_SIZE = 24
ns.REAGENT_LOW_STOCK = 5

ns.DEFAULTS = {
    lang = "Auto",
    showBoard = true,
    lockBoard = false,
    showSolo = true,
    showTarget = true,
    keepTargetCell = true,
    showPets = true,
    soundAlert = true,
    combatSoundAlert = false,
    stopcastDispel = true,
    smartBuff = true,
    trackSecondBuff = true,
    autoDownrank = true,
    spellUprank = true,
    levelUpSpellNotice = true,
    spellbookDock = true,
    spellbookDockCollapsed = false,
    groupBuffAuto = true,
    expiringMinutes = 3,
    growUp = false,
    fade = false,
    collapsedGroups = { buff = false, cleanse = false },
    cellSize = 30,
    raidCellSize = 24,
    columns = 5,
    opacity = 1.0,
    selectedBuffSlot1ByClass = {},
    selectedBuffSlot2ByClass = {},
}

-----------------------------------------------------------------------------
-- Helpers (secret values are never compared or joined; see Libs/EzWoWKit)
-----------------------------------------------------------------------------
-- a plain value or nil (secret, inaccessible)
function ns.Plain(v)
    if v == nil or Kit.IsSecret(v) then return nil end
    return v
end

-- first result of a game call, nil on an error or a secret answer
function ns.Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    return ns.Plain(v)
end

-- C_Space.Name, else the old global
function ns.Api(space, name, legacy)
    local t = _G[space]
    local f = type(t) == "table" and t[name] or nil
    if type(f) ~= "function" and legacy then f = _G[legacy] end
    if type(f) == "function" then return f end
    return nil
end

-- protected changes are allowed now: out of combat, or inside the login
-- event (the game allows secure setup there also after a /reload in combat)
function ns.Protectable()
    return ns.loginWindow == true or not Kit.InCombat()
end

function ns.Now()
    local t = ns.Ask(GetTime)
    return type(t) == "number" and t or 0
end

-- chat line (only on a user action, never right after login)
function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and type(msg) == "string" then
        DEFAULT_CHAT_FRAME:AddMessage(ns.CHAT_PREFIX .. msg)
    end
end

function ns.DB()
    local db = _G.EzWoW_SpellControlDB
    if type(db) ~= "table" then return nil end
    return db
end

function ns.Setting(key)
    local db = ns.DB()
    local v = db and db[key]
    if v == nil then v = ns.DEFAULTS[key] end
    return v
end

-- party and raid keep their own cell size
function ns:GetCellSize()
    local db = ns.DB()
    if not db then return 30 end
    if ns.Ask(IsInRaid) then return db.raidCellSize or 24 end
    return db.cellSize or 30
end

-- the player's class token
function ns.PlayerClass()
    local ok, _, token = pcall(UnitClass, "player")
    token = ok and ns.Plain(token) or nil
    if type(token) == "string" then ns.playerClass = token end
    return ns.playerClass
end

-----------------------------------------------------------------------------
-- Saved settings: missing defaults are filled in, then numbered steps run
-- once each (Kit.Migrate marks a step only when it worked).
-----------------------------------------------------------------------------
ns.MIGRATIONS = {
    -- 1: party cells 44 -> 36 (the old default only; a size the player picked stays)
    [1] = function(db)
        if not db.cellSizeMigrated36 then
            db.cellSizeMigrated36 = true
            if db.cellSize == 44 then
                db.cellSize = 36
                db.manualWidth, db.manualHeight = nil, nil
            end
        end
    end,
    -- 2: party cells 36 -> 30, raid cells 24 (the old default only)
    [2] = function(db)
        if not db.cellSizeMigrated30 then
            db.cellSizeMigrated30 = true
            if db.cellSize == 36 then
                db.cellSize = 30
                db.manualWidth, db.manualHeight = nil, nil
            end
        end
    end,
    -- 3: settings of removed features go (crowd-control section 11-27, the
    --    "prefer group buffs" switch 11-23, the never-used "unified" look)
    [3] = function(db)
        db.showCC = nil
        if type(db.collapsedGroups) == "table" then db.collapsedGroups.cc = nil end
        db.preferGroupBuff = nil
        db.unified = nil
    end,
    -- 4: the saved section order keeps only the two sections
    [4] = function(db)
        local order, seen = {}, {}
        if type(db.sectionOrder) == "table" then
            for _, key in ipairs(db.sectionOrder) do
                if (key == "buff" or key == "cleanse") and not seen[key] then
                    order[#order + 1] = key
                    seen[key] = true
                end
            end
        end
        for _, key in ipairs({ "buff", "cleanse" }) do
            if not seen[key] then order[#order + 1] = key end
        end
        db.sectionOrder = order
    end,
    -- 5: slot choices saved with removed spells read as Auto (the keys of
    --    spells that still exist stay, also for classes this character is not)
    [5] = function(db)
        local gone = { BLESS_SANCTUARY = true, EARTH_SHIELD = true, COMMANDING_SHOUT = true }
        for _, field in ipairs({ "selectedBuffSlot1ByClass", "selectedBuffSlot2ByClass" }) do
            local t = db[field]
            if type(t) == "table" then
                for class, key in pairs(t) do
                    if gone[key] then t[class] = "AUTO" end
                end
            end
        end
    end,
}

local function copyDefault(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = x end
    return t
end

function ns:InitializeDatabase()
    local db = _G.EzWoW_SpellControlDB
    if type(db) ~= "table" then
        db = {}
        _G.EzWoW_SpellControlDB = db
    end
    for key, value in pairs(ns.DEFAULTS) do
        if db[key] == nil then db[key] = copyDefault(value) end
    end
    if type(db.collapsedGroups) ~= "table" then db.collapsedGroups = {} end
    if db.collapsedGroups.buff == nil then db.collapsedGroups.buff = false end
    if db.collapsedGroups.cleanse == nil then db.collapsedGroups.cleanse = false end
    for _, field in ipairs({ "selectedBuffSlot1ByClass", "selectedBuffSlot2ByClass" }) do
        if type(db[field]) ~= "table" then db[field] = {} end
    end
    Kit.Migrate(db, ns.MIGRATIONS, "kitSteps")
    return db
end
