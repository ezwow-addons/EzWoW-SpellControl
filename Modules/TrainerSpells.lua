--===========================================================================
-- EzWoW - Spell Control
-- Modules/TrainerSpells.lua : class trainer list, spells-by-level data,
--                             level-up notice, spell tooltip rank hints
--===========================================================================
local ADDON_NAME, ns = ...
-- every EzWoW line on the game's tooltips can be turned off at once (Game Menu >
-- Options > AddOns > EzWoW - Data Sharing; Libs/EzWoWShare TooltipLinesOn)
local function ezTipsOn()
    local share = _G.EzWoW_Share
    if type(share) ~= "table" or type(share.TooltipLinesOn) ~= "function" then return true end
    local ok, on = pcall(share.TooltipLinesOn)
    return not ok or on ~= false
end

-- The "EzWoW - ..." name line at the end of tooltip additions is drawn small.
-- Shared by the EzWoW addons: the first one loaded sets it up.
if not (_G.EzWoWTooltipTagSizer and (tonumber(_G.EzWoWTooltipTagSizer.version) or 0) >= 4) then
    local sizer = {}
    sizer.version = 4
    _G.EzWoWTooltipTagSizer = sizer
    local smallFont
    local original = setmetatable({}, { __mode = "k" })   -- font string -> its own font object
    local function tagFont()
        if not smallFont and CreateFont then
            smallFont = _G.EzWoWTooltipTagFont or CreateFont("EzWoWTooltipTagFont")
            smallFont:CopyFontObject(GameTooltipTextSmall or GameTooltipText)
            local path, _, flags = smallFont:GetFont()
            if path then smallFont:SetFont(path, 8, flags) end
        end
        return smallFont
    end
    local function isTag(text)
        if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return false end
        return text:find("^EzWoW %- ") ~= nil
    end
    -- the size goes on the line itself too: a size another addon put on the
    -- line (a font addon) would stay over the font object otherwise
    local function setSize(fs, font)
        if not (font and font.GetFont and fs.SetFont) then return end
        local path, size, flags = font:GetFont()
        if path and size then fs:SetFont(path, size, flags or "") end
    end
    local function fit(fs, tag)
        if not fs then return end
        if tag then
            if not original[fs] then original[fs] = fs:GetFontObject() or GameTooltipText end
            if tagFont() then
                fs:SetFontObject(smallFont)
                setSize(fs, smallFont)
            end
            fs:SetTextColor(0.5, 0.5, 0.5)
        elseif original[fs] then
            fs:SetFontObject(original[fs])
            setSize(fs, original[fs])
            original[fs] = nil
        end
    end
    function sizer.Refit(tip)
        local name = tip and tip.GetName and tip:GetName()
        if type(name) ~= "string" then return end
        local ok, count = pcall(tip.NumLines, tip)
        if not ok or type(count) ~= "number" or (issecretvalue and issecretvalue(count)) then return end
        for i = 1, count do
            local right = _G[name .. "TextRight" .. i]
            if right then fit(right, isTag(right:GetText())) end
            -- line 1 is the tooltip's title: a left "EzWoW - ..." there stays big
            local left = _G[name .. "TextLeft" .. i]
            if left then fit(left, i > 1 and isTag(left:GetText())) end
        end
    end
    local function restore(tip)
        local name = tip and tip.GetName and tip:GetName()
        if type(name) ~= "string" then return end
        local rightPrefix, leftPrefix = name .. "TextRight", name .. "TextLeft"
        for fs, font in pairs(original) do
            local fsName = fs.GetName and fs:GetName()
            if type(fsName) == "string" and (fsName:find(rightPrefix, 1, true) == 1 or fsName:find(leftPrefix, 1, true) == 1) then
                fs:SetFontObject(font)
                setSize(fs, font)
                original[fs] = nil
            end
        end
    end
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
        if tip then
            pcall(hooksecurefunc, tip, "Show", function(self) pcall(sizer.Refit, self) end)
            pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) pcall(restore, self) end)
        end
    end
end
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall
local Kit = ns.Kit

local TrainerSpells = ns.TrainerSpells or {}
ns.TrainerSpells = TrainerSpells

local function plain(val)
    if val == nil or Kit.IsSecret(val) then return nil end
    return val
end

local function rankNumber(rankText)
    if type(rankText) ~= "string" then return nil end
    return tonumber(rankText:match("(%d+)"))
end
TrainerSpells.RankNumber = rankNumber

-----------------------------------------------------------------------------
-- Trainer API (a C_Trainer namespace wins when the client has one)
-----------------------------------------------------------------------------
local function trainerFn(name)
    local t = _G.C_Trainer
    if type(t) == "table" and type(t[name]) == "function" then return t[name] end
    local fn = _G[name]
    if type(fn) == "function" then return fn end
    return nil
end

local function callTrainer(name, ...)
    local fn = trainerFn(name)
    if not fn then return false end
    return pcall(fn, ...)
end

-- service types; the client may hand one back where the rank text belongs
local SERVICE_TYPES = { available = true, unavailable = true, used = true, header = true }
TrainerSpells.SERVICE_TYPES = SERVICE_TYPES

local function readServiceInfo(index)
    local ok, a, b, c, d = callTrainer("GetTrainerServiceInfo", index)
    if not ok then return nil end
    local info
    if type(a) == "table" and not Kit.IsSecret(a) then
        info = {
            name = plain(a.name), rank = plain(a.rank or a.subText or a.nameSubtext),
            category = plain(a.category or a.serviceType or a.type),
            expanded = plain(a.isExpanded or a.expanded), spellID = plain(a.spellID),
        }
    else
        info = { name = plain(a), rank = plain(b), category = plain(c), expanded = plain(d) }
    end
    -- (name, type, expanded) instead of (name, rank, type, expanded)
    if type(info.rank) == "string" and SERVICE_TYPES[info.rank] and not SERVICE_TYPES[info.category] then
        info.expanded = info.category
        info.category = info.rank
        info.rank = nil
    end
    if type(info.rank) ~= "string" or info.rank == "" then info.rank = nil end
    return info
end

local function spellNameByID(spellID)
    local name = ns.Ask(ns.Api("C_Spell", "GetSpellName"), spellID)
    if type(name) == "string" then return name end
    return ns.Ask(_G.GetSpellInfo, spellID)
end

local function spellSubtextByID(spellID)
    local sub = ns.Ask(ns.Api("C_Spell", "GetSpellSubtext", "GetSpellSubtext"), spellID)
    if type(sub) == "string" then return sub end
    return nil
end

local function spellIDFromLink(link)
    link = plain(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("|Hspell:(%d+)") or link:match("^spell:(%d+)"))
end

-- the spell a service teaches; an ID is kept only when its name is the service's
local function resolveServiceSpellID(index, info)
    local candidates = {}
    if type(info.spellID) == "number" then candidates[#candidates + 1] = info.spellID end
    local okId, directID = callTrainer("GetTrainerServiceSpellID", index)
    if okId and type(plain(directID)) == "number" then candidates[#candidates + 1] = directID end
    local tipInfo = ns.Api("C_TooltipInfo", "GetTrainerService")
    if tipInfo then
        local okTip, data = pcall(tipInfo, index)
        if okTip and type(data) == "table" and not Kit.IsSecret(data) then
            local id = plain(data.id)
            if type(id) == "number" then candidates[#candidates + 1] = id end
        end
    end
    local okLink, link = callTrainer("GetTrainerServiceItemLink", index)
    if okLink then
        local id = spellIDFromLink(link)
        if id then candidates[#candidates + 1] = id end
    end
    for _, id in ipairs(candidates) do
        if id > 0 and spellNameByID(id) == info.name then return id end
    end
    return nil
end

-----------------------------------------------------------------------------
-- Saved data (account-wide, per class)
-----------------------------------------------------------------------------
function TrainerSpells.CharacterKey()
    local ok, name, realm = pcall(UnitName, "player")
    name = ok and plain(name) or "?"
    realm = ok and plain(realm) or nil
    if type(realm) ~= "string" or realm == "" then realm = plain(ns.Ask(GetRealmName)) or "" end
    return tostring(name) .. "-" .. tostring(realm)
end

function TrainerSpells.GetClassData(classToken)
    local db = ns.DB()
    if not db or type(db.trainerSpells) ~= "table" then return nil end
    local myClass = ns.PlayerClass()
    classToken = classToken or myClass
    local data = classToken and db.trainerSpells[classToken]
    if type(data) == "table" and type(data.spells) == "table" and #data.spells > 0 then
        -- a list a weapon master or riding trainer stored before that was
        -- checked (checked once, with this class's spellbook)
        if not data.classChecked and classToken == myClass then
            if not TrainerSpells.LooksLikeClassList(data.spells) then
                db.trainerSpells[classToken] = nil
                return nil
            end
            data.classChecked = true
        end
        TrainerSpells.CleanEntries(data)
        return data
    end
    return nil
end

-- Names and IDs of the spells in the class tabs of the spellbook: every tab
-- after the first ("General" holds racials, riding and professions).
local function classTabSpells()
    local ids, names = {}, {}
    local function add(name, spellID)
        name, spellID = plain(name), plain(spellID)
        if type(name) == "string" and name ~= "" then names[name] = true end
        if type(spellID) == "number" then ids[spellID] = true end
    end
    local book = _G.C_SpellBook
    if type(book) == "table" and type(book.GetNumSpellBookSkillLines) == "function"
        and type(book.GetSpellBookSkillLineInfo) == "function" and type(book.GetSpellBookItemInfo) == "function" then
        local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
        local okLines, numLines = pcall(book.GetNumSpellBookSkillLines)
        numLines = (okLines and tonumber(plain(numLines))) or 0
        for lineIndex = 2, numLines do
            local okLine, line = pcall(book.GetSpellBookSkillLineInfo, lineIndex)
            if okLine and type(line) == "table" and line.itemIndexOffset and line.numSpellBookItems then
                for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local okInfo, info = pcall(book.GetSpellBookItemInfo, slot, bank)
                    if okInfo and type(info) == "table" then add(info.name, info.spellID) end
                end
            end
        end
    end
    return ids, names
end

-- true for a class trainer's list: some entry is a spell of the class tabs.
-- With no spellbook to read, only a long list counts (a class trainer lists
-- every level; weapon masters and riding trainers a handful).
function TrainerSpells.LooksLikeClassList(list)
    if type(list) ~= "table" then return false end
    local ids, names = classTabSpells()
    if next(ids) == nil and next(names) == nil then return #list >= 15 end
    for _, entry in ipairs(list) do
        if type(entry) == "table" and ((entry.spellID and ids[entry.spellID]) or (entry.name and names[entry.name])) then
            return true
        end
    end
    return false
end

-- Lists saved before the service type was read right carry it as the rank
function TrainerSpells.CleanEntries(data)
    if data.cleaned then return end
    for _, entry in ipairs(data.spells) do
        if type(entry) == "table" and type(entry.rank) == "string" and SERVICE_TYPES[entry.rank] then
            if entry.rank == "used" then entry.used = true end
            entry.rank = nil
            if entry.spellID then
                local sub = spellSubtextByID(entry.spellID)
                if type(sub) == "string" and sub ~= "" then entry.rank = sub end
            end
        end
    end
    data.cleaned = true
end

-----------------------------------------------------------------------------
-- Trainer list: read as the trainer window shows it. Its filters and
-- headers are never changed by this addon: a partial view is added to the
-- saved list, a full view (every service type shown, nothing folded)
-- replaces it.
-----------------------------------------------------------------------------
local FILTER_TYPES = { "available", "unavailable", "used" }
local trainerOpen = false

function TrainerSpells.IsClassTrainer()
    local fn = trainerFn("IsTradeskillTrainer")
    if fn then
        local ok, isTrade = pcall(fn)
        isTrade = ok and plain(isTrade)
        if isTrade and isTrade ~= 0 then return false end
    end
    return true
end

local function fullView()
    for _, t in ipairs(FILTER_TYPES) do
        local ok, value = callTrainer("GetTrainerServiceTypeFilter", t)
        value = ok and plain(value) or nil
        if not value or value == 0 then return false end
    end
    return true
end

function TrainerSpells.CollectServices()
    local okNum, numServices = callTrainer("GetNumTrainerServices")
    numServices = (okNum and tonumber(plain(numServices))) or 0
    local list, seen, folded = {}, {}, false
    local currentLine
    for index = 1, numServices do
        local info = readServiceInfo(index)
        if info and type(info.name) == "string" and info.name ~= "" then
            if info.category == "header" then
                currentLine = info.name
                if not info.expanded or info.expanded == 0 then folded = true end
            else
                local spellID = resolveServiceSpellID(index, info)
                local rankText = info.rank
                if not rankText and spellID then
                    local sub = spellSubtextByID(spellID)
                    if type(sub) == "string" and sub ~= "" then rankText = sub end
                end
                local key = spellID and ("#" .. spellID) or (info.name .. "\001" .. (rankText or ""))
                if not seen[key] then
                    seen[key] = true
                    local entry = { name = info.name, rank = rankText, spellID = spellID }
                    local okLv, lv = callTrainer("GetTrainerServiceLevelReq", index)
                    lv = okLv and tonumber(plain(lv)) or nil
                    entry.level = (lv and lv > 0) and lv or 1
                    local okCost, cost = callTrainer("GetTrainerServiceCost", index)
                    entry.cost = okCost and tonumber(plain(cost)) or 0
                    local okIcon, icon = callTrainer("GetTrainerServiceIcon", index)
                    icon = okIcon and plain(icon) or nil
                    if type(icon) == "number" or type(icon) == "string" then entry.icon = icon end
                    local okLine, skillLine = callTrainer("GetTrainerServiceSkillLine", index)
                    skillLine = okLine and plain(skillLine) or nil
                    entry.skillLine = (type(skillLine) == "string" and skillLine ~= "") and skillLine or currentLine
                    if info.category == "used" then entry.used = true end
                    list[#list + 1] = entry
                end
            end
        end
    end
    return list, folded
end

local function entryKey(e)
    if e.spellID then return "#" .. e.spellID end
    return tostring(e.name) .. "\001" .. tostring(e.rank or "")
end

-- the saved list with the new entries in (or replaced by a full view)
function TrainerSpells.MergeList(old, list, replace)
    if replace or type(old) ~= "table" then return list end
    local out, index = {}, {}
    for _, e in ipairs(old) do
        -- (a spell the client no longer has goes: removed by a patch)
        if type(e) == "table" and not (e.spellID and not ns.Book.Exists(e.spellID)) then
            out[#out + 1] = e
            index[entryKey(e)] = #out
        end
    end
    for _, e in ipairs(list) do
        local at = index[entryKey(e)]
        if at then out[at] = e else out[#out + 1] = e end
    end
    return out
end

function TrainerSpells.ScanTrainer()
    if not trainerOpen or not TrainerSpells.IsClassTrainer() then return end
    if not trainerFn("GetNumTrainerServices") or not trainerFn("GetTrainerServiceInfo") then return end
    local db = ns.DB()
    if not db then return end
    local ok, list, folded = pcall(TrainerSpells.CollectServices)
    if not ok or type(list) ~= "table" or #list < 1 then return end
    -- Only a class trainer's list is kept: weapon masters and riding trainers
    -- list skills the player may have too (2026-11-18 they replaced a druid's
    -- whole list), and a pet trainer lists none of the spellbook's class tabs.
    if not TrainerSpells.LooksLikeClassList(list) then return end
    local class = ns.PlayerClass()
    if not class then return end
    db.trainerSpells = type(db.trainerSpells) == "table" and db.trainerSpells or {}
    local old = db.trainerSpells[class]
    local merged = TrainerSpells.MergeList(type(old) == "table" and old.spells or nil, list, fullView() and not folded)
    db.trainerSpells[class] = {
        scannedAt = time and time() or 0, scannedBy = TrainerSpells.CharacterKey(), spells = merged,
        classChecked = true, cleaned = true,
    }
    TrainerSpells.InvalidateKnown()
    if ns.RequestSpellsByLevelRefresh then ns:RequestSpellsByLevelRefresh() end
end

local function queueScan(delay)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or 0.2, function() Kit.SafeCall(TrainerSpells.ScanTrainer) end)
    else
        Kit.SafeCall(TrainerSpells.ScanTrainer)
    end
end

-----------------------------------------------------------------------------
-- Learned state. The name index of the spellbook is built in the background
-- (a few ms per frame) and the old one is used until the new one is done;
-- nothing is built inside a tooltip.
-----------------------------------------------------------------------------
local knownIndex
local JOB_KEY = "EzWoW-SpellControl.knownIndex"

local function addKnown(index, name, subName, spellID)
    name = plain(name)
    if type(name) ~= "string" or name == "" then return end
    local rec = index[name]
    if not rec then
        rec = { ranks = {}, maxRank = 0 }
        index[name] = rec
    end
    subName = plain(subName)
    if (type(subName) ~= "string" or subName == "") and spellID then subName = spellSubtextByID(spellID) end
    if type(subName) == "string" and subName ~= "" then
        rec.ranks[subName] = true
        local num = rankNumber(subName)
        if num and num > rec.maxRank then rec.maxRank = num end
    end
end

local function buildKnownIndex()
    local index = {}
    local book = _G.C_SpellBook
    if type(book) == "table" and type(book.GetNumSpellBookSkillLines) == "function"
        and type(book.GetSpellBookSkillLineInfo) == "function" and type(book.GetSpellBookItemInfo) == "function" then
        local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
        local itemTypes = Enum and Enum.SpellBookItemType
        local okLines, numLines = pcall(book.GetNumSpellBookSkillLines)
        numLines = (okLines and tonumber(plain(numLines))) or 0
        for lineIndex = 1, numLines do
            local okLine, line = pcall(book.GetSpellBookSkillLineInfo, lineIndex)
            if okLine and type(line) == "table" and line.itemIndexOffset and line.numSpellBookItems then
                for slot = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
                    local okInfo, info = pcall(book.GetSpellBookItemInfo, slot, bank)
                    if okInfo and type(info) == "table" then
                        local isFuture = itemTypes and itemTypes.FutureSpell and info.itemType == itemTypes.FutureSpell
                        local isFlyout = itemTypes and itemTypes.Flyout and info.itemType == itemTypes.Flyout
                        if not isFuture and not isFlyout then
                            local name, subName = plain(info.name), plain(info.subName)
                            if (not name or not subName) and type(book.GetSpellBookItemName) == "function" then
                                local okNm, n1, n2 = pcall(book.GetSpellBookItemName, slot, bank)
                                if okNm then
                                    name = name or plain(n1)
                                    subName = subName or plain(n2)
                                end
                            end
                            addKnown(index, name, subName, plain(info.spellID))
                        end
                    end
                    Kit.Pause()
                end
            end
        end
    end
    return index
end
TrainerSpells.BuildKnownIndex = buildKnownIndex

function TrainerSpells.InvalidateKnown()
    Kit.CancelJob(JOB_KEY)
    Kit.Job(JOB_KEY, function()
        local index = buildKnownIndex()
        knownIndex = index
        if ns.RequestSpellsByLevelRefresh then ns:RequestSpellsByLevelRefresh() end
    end, { budget = 3, combatBudget = 1 })
end

local function getKnownIndex()
    return knownIndex or {}
end

local function isSpellKnownByID(spellID)
    if type(spellID) ~= "number" then return false end
    if Kit.Bool(ns.Ask(ns.Api("C_SpellBook", "IsSpellKnown"), spellID)) then return true end
    if Kit.Bool(ns.Ask(_G.IsPlayerSpell, spellID)) then return true end
    return Kit.Bool(ns.Ask(_G.IsSpellKnown, spellID)) == true
end

function TrainerSpells.IsEntryLearned(entry, data)
    if type(entry) ~= "table" then return false end
    if entry.spellID then
        -- the exact rank is known: the name alone (a lower rank) must not count
        if isSpellKnownByID(entry.spellID) then return true end
        return (entry.used and data and data.scannedBy == TrainerSpells.CharacterKey()) and true or false
    end
    local rec = getKnownIndex()[entry.name]
    if rec then
        if not entry.rank or rec.ranks[entry.rank] then return true end
        local num = rankNumber(entry.rank)
        if not num then return true end
        -- the spellbook may list only the highest rank
        if rec.maxRank >= num then return true end
        if rec.maxRank == 0 and num <= 1 then return true end
    end
    if entry.used and data and data.scannedBy == TrainerSpells.CharacterKey() then return true end
    return false
end

-----------------------------------------------------------------------------
-- View model (window and spellbook panel)
-----------------------------------------------------------------------------
function TrainerSpells.GetPlayerLevel()
    local level = tonumber(plain(ns.Ask(UnitLevel, "player"))) or 1
    if TrainerSpells.levelOverride and TrainerSpells.levelOverride > level then level = TrainerSpells.levelOverride end
    return level
end

function TrainerSpells.GetMaxLevel()
    local maxLevel = tonumber(ns.Ask(_G.GetMaxLevelForPlayerExpansion))
    if not maxLevel then maxLevel = tonumber(ns.Ask(_G.GetMaxPlayerLevel)) end
    if not maxLevel or maxLevel < 1 then maxLevel = 60 end
    return maxLevel
end

-- learned spells come back from the trainer without a level
local function levelLearned(entry)
    local level = tonumber(entry.level) or 1
    if level > 1 or not entry.spellID then return level end
    local v = tonumber(ns.Ask(ns.Api("C_Spell", "GetSpellLevelLearned", "GetSpellLevelLearned"), entry.spellID))
    if v and v > 1 then return v end
    return level
end

local function sortRows(a, b)
    if a.level ~= b.level then return a.level < b.level end
    if a.name ~= b.name then return a.name < b.name end
    return (rankNumber(a.rank) or 0) < (rankNumber(b.rank) or 0)
end

function TrainerSpells.BuildView()
    local view = { rows = {}, availableCount = 0, availableCost = 0 }
    local data = TrainerSpells.GetClassData()
    view.playerLevel = TrainerSpells.GetPlayerLevel()
    view.maxLevel = math.max(TrainerSpells.GetMaxLevel(), view.playerLevel)
    if not data then return view end
    view.hasData = true
    view.scannedAt = data.scannedAt
    for _, entry in ipairs(data.spells) do
        if type(entry) == "table" and type(entry.name) == "string" then
            local level = levelLearned(entry)
            local learned = TrainerSpells.IsEntryLearned(entry, data)
            local availableNow = (not learned) and level <= view.playerLevel
            if level <= view.maxLevel then
                view.rows[#view.rows + 1] = {
                    name = entry.name, rank = entry.rank, level = level, cost = tonumber(entry.cost) or 0,
                    icon = entry.icon, spellID = entry.spellID, learned = learned, availableNow = availableNow,
                }
            end
            if availableNow then
                view.availableCount = view.availableCount + 1
                view.availableCost = view.availableCost + (tonumber(entry.cost) or 0)
            end
        end
    end
    table.sort(view.rows, sortRows)
    return view
end

function TrainerSpells.CountLearnable(atLevel)
    local data = TrainerSpells.GetClassData()
    if not data then return 0 end
    local count = 0
    for _, entry in ipairs(data.spells) do
        if type(entry) == "table" and (tonumber(entry.level) or 1) <= atLevel and not TrainerSpells.IsEntryLearned(entry, data) then
            count = count + 1
        end
    end
    return count
end

-----------------------------------------------------------------------------
-- Level-up notice (held until combat ends)
-----------------------------------------------------------------------------
local function announceLevelUp(newLevel)
    if ns.Setting("levelUpSpellNotice") == false then return end
    newLevel = tonumber(newLevel) or TrainerSpells.GetPlayerLevel()
    local count = TrainerSpells.CountLearnable(newLevel)
    if count > 0 then
        Kit.AfterCombat(nil, function() ns.Print(string.format(ns:L("SBL_LEVELUP_MSG"), count)) end)
    end
end

-----------------------------------------------------------------------------
-- Spell tooltip: the next unlearned rank / the level it can be learned at
-----------------------------------------------------------------------------
local TRACKED_TOOLTIPS = { "GameTooltip", "ItemRefTooltip", "EmbeddedItemTooltip" }

-- Post-calls also run for hidden scanning tooltips of other addons; only the
-- game's own tooltips or a tooltip that is really on screen are decorated.
local function isDecoratableTooltip(tip)
    if type(tip) ~= "table" then return false end
    if tip.IsForbidden and tip:IsForbidden() then return false end
    for _, globalName in ipairs(TRACKED_TOOLTIPS) do
        if _G[globalName] == tip then return true end
    end
    local frameName = tip.GetName and plain(tip:GetName())
    if type(frameName) == "string" and frameName:lower():find("scan", 1, true) then return false end
    if type(tip.IsVisible) ~= "function" or not tip:IsVisible() then return false end
    if type(tip.GetNumPoints) == "function" and tip:GetNumPoints() == 0 then return false end
    if type(tip.GetLeft) == "function" and not tip:GetLeft() then return false end
    return true
end

-- Attribution line under this addon's line: once per tooltip display.
-- TrainerSpells.holdTag: a window of this addon showing a spell adds lines
-- of its own after the spell's and puts the one tag under them (UI/SpellsByLevel.lua)
local taggedTooltips = setmetatable({}, { __mode = "k" })
local tagClearHooked = setmetatable({}, { __mode = "k" })
-- true / false: the tag line is on the tooltip or not; nil: the lines can't be read
local function hasTagLine(tip)
    local tipName = type(tip.GetName) == "function" and plain(tip:GetName())
    if type(tipName) ~= "string" or type(tip.NumLines) ~= "function" then return nil end
    local ok, count = pcall(tip.NumLines, tip)
    count = ok and plain(count)
    if type(count) ~= "number" then return nil end
    local title = ns:L("ADDON_TITLE")
    for lineIdx = count, 1, -1 do
        local right = _G[tipName .. "TextRight" .. lineIdx]
        if right and right:IsShown() and plain(right:GetText()) == title then return true end
    end
    return false
end
local function tagTooltip(tip)
    if TrainerSpells.holdTag then return end
    if type(tip.AddDoubleLine) ~= "function" then return end
    if not tagClearHooked[tip] and type(tip.HookScript) == "function" then
        tagClearHooked[tip] = true
        pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) taggedTooltips[self] = nil end)
    end
    -- The mark can outlive its line: the game redraws an action button tooltip without
    -- clearing it first, so the mark said "tagged" and the tag only came with the next
    -- redraw a frame later (the tooltip jumped wider). The line itself decides.
    if taggedTooltips[tip] and hasTagLine(tip) ~= false then return end
    taggedTooltips[tip] = true
    tip:AddDoubleLine(" ", ns:L("ADDON_TITLE"), 0, 0, 0, 0.5, 0.5, 0.5)
end
TrainerSpells.TagTooltip = tagTooltip

-- show: the game shows the tooltip itself after its post-calls; only the old
-- script hook needs a Show to resize
local function decorateSpellTooltip(tip, spellID, show)
    if not ezTipsOn() then return end
    spellID = plain(spellID)
    if type(spellID) ~= "number" or not isDecoratableTooltip(tip) then return end
    local data = TrainerSpells.GetClassData()
    if not data then return end
    local name = spellNameByID(spellID)
    if type(name) ~= "string" then return end
    local hoveredRank = rankNumber(spellSubtextByID(spellID))
    local sameName = {}
    for _, entry in ipairs(data.spells) do
        if type(entry) == "table" and entry.name == name then sameName[#sameName + 1] = entry end
    end
    if #sameName == 0 then return end
    local added = false
    if not isSpellKnownByID(spellID) then
        for _, entry in ipairs(sameName) do
            local matches = (entry.spellID == spellID) or (hoveredRank and rankNumber(entry.rank) == hoveredRank)
                or (not hoveredRank and not entry.rank)
            if matches then
                if not TrainerSpells.IsEntryLearned(entry, data) then
                    tip:AddLine(string.format(ns:L("SBL_TIP_LEARN_AT"), tonumber(entry.level) or 1), 0.361, 0.878, 0.722)
                    tagTooltip(tip)
                    added = true
                end
                if added and show and tip.Show then tip:Show() end
                return
            end
        end
    end
    -- the lowest rank above the hovered one this character has not learned
    local best
    for _, entry in ipairs(sameName) do
        local num = rankNumber(entry.rank)
        if num and (not hoveredRank or num > hoveredRank) and not TrainerSpells.IsEntryLearned(entry, data) then
            if not best or num < best.num then best = { num = num, level = tonumber(entry.level) or 1 } end
        end
    end
    if best then
        tip:AddLine(string.format(ns:L("SBL_TIP_NEXT"), best.num, best.level), 0.361, 0.878, 0.722)
        tagTooltip(tip)
        if show and tip.Show then tip:Show() end
    end
end
TrainerSpells.Decorate = decorateSpellTooltip

local tooltipHooked = false
local function hookSpellTooltips()
    if tooltipHooked then return end
    local tdp = _G.TooltipDataProcessor
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function"
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell then
        local ok = pcall(tdp.AddTooltipPostCall, Enum.TooltipDataType.Spell, function(tip, tipData)
            if type(tipData) ~= "table" or Kit.IsSecret(tipData) then return end
            pcall(decorateSpellTooltip, tip, tipData.id, false)
        end)
        tooltipHooked = ok
    end
    if not tooltipHooked and GameTooltip and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetSpell") then
        GameTooltip:HookScript("OnTooltipSetSpell", function(tip)
            if type(tip.GetSpell) ~= "function" then return end
            local okSpell, _, spellID = pcall(tip.GetSpell, tip)
            if okSpell then pcall(decorateSpellTooltip, tip, spellID, true) end
        end)
        tooltipHooked = true
    end
end

-----------------------------------------------------------------------------
-- Events
-----------------------------------------------------------------------------
local OWNER = {}
local function on(event, fn) Kit.On(OWNER, event, function(_, _, ...) fn(...) end) end

on("PLAYER_LOGIN", function()
    hookSpellTooltips()
    TrainerSpells.InvalidateKnown()
end)
on("TRAINER_SHOW", function()
    trainerOpen = true
    queueScan(0.1)
end)
on("TRAINER_UPDATE", function()
    if trainerOpen then queueScan(0.3) end
end)
on("TRAINER_CLOSED", function() trainerOpen = false end)
for _, event in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB" }) do
    on(event, function()
        Kit.Defer("EzWoW-SpellControl.known", TrainerSpells.InvalidateKnown)
    end)
end
on("PLAYER_LEVEL_UP", function(level)
    local newLevel = tonumber(plain(level))
    TrainerSpells.levelOverride = newLevel
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function() announceLevelUp(newLevel) end)
    else
        announceLevelUp(newLevel)
    end
    if ns.RequestSpellsByLevelRefresh then ns:RequestSpellsByLevelRefresh() end
end)

if Kit.Bool(ns.Ask(IsLoggedIn)) then hookSpellTooltips() end
