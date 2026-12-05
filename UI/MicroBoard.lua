--===========================================================================
-- EzWoW - Spell Control
-- UI/MicroBoard.lua : the board (title, buttons, sections) and the look of
-- every cell. Secure frames come from Modules/Cells.lua; this file only
-- draws. Positions and sizes of secure frames change out of combat only
-- (Kit.AfterCombat); everything drawn here keeps updating in combat:
-- icons, names, badges, range, cooldowns, and the game's own aura displays
-- (aura containers) for buffs and debuffs that addon code can't read then.
-- The mouse follows what is drawn: a part that is not drawn (faded out,
-- folded, transparent) takes no click and no hover. A shown cell always draws
-- its frame; a faded-out board hides its cells (out of combat; at combat start
-- it comes back) and is woken by the cursor entering its area.
--===========================================================================
local ADDON_NAME, ns = ...
local type, pairs, ipairs, tostring, tonumber, pcall, select, unpack = type, pairs, ipairs, tostring, tonumber, pcall, select, unpack
local Kit = ns.Kit

local TacticalUnitBoard = {}
ns.Board = TacticalUnitBoard
ns.TacticalUnitBoard = TacticalUnitBoard

local ACCENT_R, ACCENT_G, ACCENT_B = 0.361, 0.878, 0.722
local STYLE = {
    bgMain     = { 0.071, 0.094, 0.122, 0.97 },
    bgSub      = { 0.114, 0.157, 0.192, 0.96 },
    border     = { 0.204, 0.298, 0.357, 1.00 },
    accent     = { ACCENT_R, ACCENT_G, ACCENT_B, 1.00 },
    textMain   = { 0.929, 0.957, 0.969, 1.00 },
    textSub    = { 0.655, 0.725, 0.773, 1.00 },
    textMuted  = { 0.388, 0.447, 0.482, 1.00 },
    warn       = { 0.906, 0.486, 0.439, 1.00 },
    gold       = { 0.950, 0.760, 0.330, 1.00 },
}
ns.STYLE = STYLE
ns.ACCENT_R, ns.ACCENT_G, ns.ACCENT_B = ACCENT_R, ACCENT_G, ACCENT_B
ns.DONATE_URL = "https://buymeacoffee.com/qqhrqqhr2"
ns.MEDIA_PATH = "Interface\\AddOns\\EzWoW-SpellControl\\Media\\"
ns.ICON_PATH = ns.MEDIA_PATH .. "Icon"
local MEDIA_PATH = ns.MEDIA_PATH
local DEFAULT_SLOT_ICON = "Interface\\Icons\\Spell_Holy_MagicalSentry"
local BACKDROP = BackdropTemplateMixin and "BackdropTemplate" or nil
local TITLE_H, FOOT_H = 28, 6

local hoverUI = false
local draggingTitle = false
local draggingSection = nil
local hoverExit = 0
-- The board's frame, outline and buttons come up only after the mouse has stayed on the title for
-- TITLE_HOVER_DELAY seconds (2026-11-22, user: passing over the title lit the board up); dragging the
-- title brings them at once. Once up they stay while the mouse is on the board.
local TITLE_HOVER_DELAY = 1
local titleHoverSince = nil
function TacticalUnitBoard.titleHoverDue(since, now, overTitle)
    if not overTitle or type(since) ~= "number" or type(now) ~= "number" then return false end
    return now - since >= TITLE_HOVER_DELAY
end

function TacticalUnitBoard.fitFontStringToWidth(fs, text, maxWidth, baseSize, minSize)
    if not fs then return end
    text = text or ""
    if fs._lastFitText == text and fs._lastFitWidth == maxWidth and fs._lastFitBase == baseSize then return end
    fs._lastFitText, fs._lastFitWidth, fs._lastFitBase = text, maxWidth, baseSize
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    -- SetTextScale keeps the font object (and any font addon's face)
    if fs.SetTextScale then fs:SetTextScale(1) end
    local font, rawSize, flags = fs:GetFont()
    if not font then
        fs:SetText(text)
        return
    end
    local function applySize(size)
        if fs.SetTextScale and rawSize and rawSize > 0 then
            fs:SetTextScale(size / rawSize)
        else
            fs:SetFont(font, size, flags)
        end
    end
    applySize(baseSize)
    fs:SetText(text)
    local size = baseSize
    local width = fs.GetUnboundedStringWidth or fs.GetStringWidth
    while size > minSize do
        -- (the width can be secret in combat: the size stays then)
        local w = width(fs)
        if Kit.IsSecret(w) or type(w) ~= "number" or w <= maxWidth then break end
        size = size - 0.5
        applySize(size)
    end
end
local fitText = TacticalUnitBoard.fitFontStringToWidth
ns.fitText = fitText

-- the first characters of a name (UTF-8 aware)
function TacticalUnitBoard.shortenUnitName(name, maxChars)
    if type(name) ~= "string" or name == "" then return "?" end
    maxChars = maxChars or 4
    local pos, count, bytes = 1, 0, #name
    while pos <= bytes and count < maxChars do
        local c = name:byte(pos)
        if c >= 240 then pos = pos + 4 elseif c >= 224 then pos = pos + 3 elseif c >= 192 then pos = pos + 2 else pos = pos + 1 end
        count = count + 1
    end
    return name:sub(1, pos - 1)
end

-- alpha from a yes/no that may be secret (the game decides then)
function TacticalUnitBoard.boolAlpha(frame, raw, secret, yes, no)
    if not frame then return end
    if secret then
        if frame.SetAlphaFromBoolean then
            if not pcall(frame.SetAlphaFromBoolean, frame, raw, yes, no) then frame:SetAlpha(yes) end
        else
            frame:SetAlpha(yes)
        end
    else
        frame:SetAlpha(raw and yes or no)
    end
end

local function classColor(classFile)
    local c = RAID_CLASS_COLORS and classFile and RAID_CLASS_COLORS[classFile]
    if c then return c end
    return { r = ACCENT_R, g = ACCENT_G, b = ACCENT_B }
end

-----------------------------------------------------------------------------
-- Section order (buff / cleanse), saved in sectionOrder
-----------------------------------------------------------------------------
local DEFAULT_SECTION_ORDER = { "buff", "cleanse" }
local sectionOrder = { "buff", "cleanse" }

-- side of a cell's picture (a pet's box is smaller)
local function cellSize(cell)
    local size = ns:GetCellSize()
    if cell and cell.ezPet then return ns.Cells.PetSize(size) end
    return size
end

function TacticalUnitBoard.resolveSectionGroupLabel(key)
    return ns:L(key == "cleanse" and "GROUP_CLEANSE" or "GROUP_BUFF")
end

function TacticalUnitBoard.prepareSectionOrder()
    local db = _G.EzWoW_SpellControlDB
    if type(db) ~= "table" then return sectionOrder end
    local order, seen = {}, {}
    if type(db.sectionOrder) == "table" then
        for _, key in ipairs(db.sectionOrder) do
            if (key == "buff" or key == "cleanse") and not seen[key] then
                order[#order + 1] = key
                seen[key] = true
            end
        end
    end
    for _, key in ipairs(DEFAULT_SECTION_ORDER) do
        if not seen[key] then
            order[#order + 1] = key
            seen[key] = true
        end
    end
    sectionOrder = order
    db.sectionOrder = order
    return order
end
ns.EnsureSectionOrder = TacticalUnitBoard.prepareSectionOrder
ns.GetSectionGroupLabel = TacticalUnitBoard.resolveSectionGroupLabel

-- which sections the class has
function TacticalUnitBoard.SectionWanted(key)
    local model = ns.Book.model
    if key == "cleanse" then return model.primary ~= nil end
    return #ns.Book.LearnedBuffs() > 0 or model.primary == nil
end

-----------------------------------------------------------------------------
-- Cell look
-----------------------------------------------------------------------------
local function edges(parent, anchor)
    local list = {}
    for i = 1, 4 do
        local t = parent:CreateTexture(nil, "OVERLAY")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetVertexColor(STYLE.gold[1], STYLE.gold[2], STYLE.gold[3], 1)
        if i == 1 then
            t:SetPoint("TOPLEFT", anchor, "TOPLEFT"); t:SetPoint("TOPRIGHT", anchor, "TOPRIGHT"); t:SetHeight(2)
        elseif i == 2 then
            t:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT"); t:SetHeight(2)
        elseif i == 3 then
            t:SetPoint("TOPLEFT", anchor, "TOPLEFT"); t:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT"); t:SetWidth(2)
        else
            t:SetPoint("TOPRIGHT", anchor, "TOPRIGHT"); t:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT"); t:SetWidth(2)
        end
        t:Hide()
        list[i] = t
    end
    return list
end

local function host(parent, anchor, level)
    local f = CreateFrame("Frame", nil, parent)
    f:EnableMouse(false)
    f:SetAllPoints(anchor)
    if level then f:SetFrameLevel(level) end
    return f
end

-- the drawn parts of a cell; they sit on an insecure "face" (the top square;
-- the 4 px under it are the row gap) and never take the mouse
function TacticalUnitBoard.DecorateCell(cell)
    if cell.ezDecorated then return end
    cell.ezDecorated = true
    local face = CreateFrame("Frame", nil, cell)
    face:EnableMouse(false)
    face:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, 0)
    if cell.ezPet then
        face:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", 0, 0)
    else
        -- (the picture; below it come the pet's box and the gap to the next row)
        face:SetPoint("TOPRIGHT", cell, "TOPRIGHT", 0, 0)
        face:SetHeight(ns:GetCellSize())
    end
    cell.face = face

    cell.border = face:CreateTexture(nil, "BACKGROUND")
    cell.border:SetAllPoints()
    cell.border:SetTexture("Interface\\Buttons\\WHITE8X8")
    cell.border:SetVertexColor(0.17, 0.22, 0.26, 0.90)

    cell.icon = face:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("TOPLEFT", 2, -2)
    cell.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    cell.icon:SetTexture(DEFAULT_SLOT_ICON)

    cell.innerBg = face:CreateTexture(nil, "ARTWORK", nil, 1)
    cell.innerBg:SetPoint("TOPLEFT", 2, -2)
    cell.innerBg:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.innerBg:SetColorTexture(0.06, 0.09, 0.12, 0.55)

    cell.classBar = face:CreateTexture(nil, "OVERLAY")
    cell.classBar:SetPoint("TOPLEFT", 2, -2)
    cell.classBar:SetPoint("TOPRIGHT", -2, -2)
    cell.classBar:SetHeight(3)
    cell.classBar:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 1)

    -- cooldown of the left click's spell (global cooldown too), under names and badges
    local okCd, cd = pcall(CreateFrame, "Cooldown", nil, face, "CooldownFrameTemplate")
    if okCd and cd then
        cd:SetAllPoints(cell.icon)
        cd:EnableMouse(false)
        if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        -- (no finish flash: it would go off on every cell after each global cooldown)
        if cd.SetDrawBling then cd:SetDrawBling(false) end
        if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(false) end
        cd:Hide()
        cell.cooldown = cd
    end

    local base = face:GetFrameLevel()
    if cell.cooldown then cell.cooldown:SetFrameLevel(base + 1) end
    cell.shadeHost = host(face, face, base + 2)
    cell.shadeHost:SetAlpha(0)
    cell.shade = cell.shadeHost:CreateTexture(nil, "OVERLAY")
    cell.shade:SetPoint("TOPLEFT", 2, -2)
    cell.shade:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.shade:SetColorTexture(0, 0, 0, 0.55)
    cell.activeEdgeHost = host(face, face, base + 2)
    cell.activeEdges = edges(cell.activeEdgeHost, face)
    cell.textHost = host(face, face, base + 3)
    cell.nameText = cell.textHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cell.nameText:SetPoint("TOPLEFT", face, "TOPLEFT", 2, -5)
    cell.nameText:SetPoint("TOPRIGHT", face, "TOPRIGHT", -2, -5)
    cell.nameText:SetJustifyH("CENTER")
    cell.inRangeBadgeHost = host(face, face, base + 3)
    cell.badgeText = cell.inRangeBadgeHost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cell.badgeText:SetPoint("BOTTOMLEFT", face, "BOTTOMLEFT", 1, 2)
    cell.badgeText:SetPoint("BOTTOMRIGHT", face, "BOTTOMRIGHT", -1, 2)
    cell.badgeText:SetJustifyH("CENTER")
    cell.oorBadgeHost = host(face, face, base + 3)
    cell.oorBadgeHost:SetAlpha(0)
    cell.oorBadgeText = cell.oorBadgeHost:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    cell.oorBadgeText:SetPoint("BOTTOMLEFT", face, "BOTTOMLEFT", 1, 2)
    cell.oorBadgeText:SetPoint("BOTTOMRIGHT", face, "BOTTOMRIGHT", -1, 2)
    cell.oorBadgeText:SetJustifyH("CENTER")
    -- (a pet's box is too small for words: the picture and the tooltip say it)
    if cell.ezPet then
        cell.badgeText:Hide()
        cell.oorBadgeText:Hide()
    end

    -- (the face takes no mouse: the hover glow is shown on enter / leave)
    local glow = cell.textHost:CreateTexture(nil, "BACKGROUND")
    glow:SetAllPoints(cell.icon)
    glow:SetColorTexture(1, 0.86, 0.52, 0.16)
    glow:Hide()
    cell.glow = glow
    local pushed = face:CreateTexture(nil, "OVERLAY")
    pushed:SetAllPoints(cell.icon)
    pushed:SetColorTexture(0, 0, 0, 0.30)
    pushed:Hide()
    cell.pushed = pushed

    -- the cell's unit was changed by the header (also in combat): drawn again
    if cell.HookScript then
        cell:HookScript("OnAttributeChanged", function(self, name)
            if name == "unit" then TacticalUnitBoard.UnitChanged(self) end
        end)
    end
    if ns.Protectable() then TacticalUnitBoard.EnsureAuraDisplay(cell) end
end

function TacticalUnitBoard.assignCellActiveEdges(cell, show, r, g, b)
    if not (cell and cell.activeEdges) then return end
    for _, e in ipairs(cell.activeEdges) do
        if show then
            e:SetVertexColor(r or STYLE.gold[1], g or STYLE.gold[2], b or STYLE.gold[3], 1)
            e:Show()
        else
            e:Hide()
        end
    end
end

-- a cell with nothing to show still draws its frame: a shown cell is never
-- an invisible click target
local function emptyLook(cell)
    cell._isEmptySlot = true
    cell.face:SetAlpha(1)
    cell.border:Show(); cell.border:SetVertexColor(0.17, 0.22, 0.26, 0.90)
    cell.innerBg:Show(); cell.innerBg:SetColorTexture(0.06, 0.09, 0.12, 0.78)
    cell.icon:Hide(); cell.classBar:Hide()
    cell.shadeHost:SetAlpha(0); cell.activeEdgeHost:SetAlpha(0)
    cell.inRangeBadgeHost:SetAlpha(1); cell.oorBadgeHost:SetAlpha(0)
    TacticalUnitBoard.assignCellActiveEdges(cell, false)
    cell.nameText:SetText(""); cell.nameText._lastFitText = ""
    cell.badgeText:SetText(""); cell.badgeText._lastFitText = ""
end

local function shownLook(cell)
    cell._isEmptySlot = false
    cell.face:SetAlpha(1)
    cell.border:Show(); cell.border:SetVertexColor(0.17, 0.22, 0.26, 0.90)
    cell.innerBg:Show(); cell.icon:Show(); cell.classBar:Show()
    cell.shadeHost:SetAlpha(0); cell.activeEdgeHost:SetAlpha(1)
    cell.inRangeBadgeHost:SetAlpha(1); cell.oorBadgeHost:SetAlpha(0)
end

-- range: alpha 1 / 0.42 on the drawn face, shade, badges, edges
local function rangeLook(cell, raw, secret, edgesInRange, size)
    TacticalUnitBoard.fitFontStringToWidth(cell.oorBadgeText, ns:L("BADGE_OUT_OF_RANGE"), size - 4, 9, 7)
    cell.oorBadgeText:SetTextColor(unpack(STYLE.warn))
    TacticalUnitBoard.boolAlpha(cell.face, raw, secret, 1.0, 0.42)
    TacticalUnitBoard.boolAlpha(cell.shadeHost, raw, secret, 0.0, 1.0)
    TacticalUnitBoard.boolAlpha(cell.inRangeBadgeHost, raw, secret, 1.0, 0.0)
    TacticalUnitBoard.boolAlpha(cell.oorBadgeHost, raw, secret, 0.0, 1.0)
    if edgesInRange then
        TacticalUnitBoard.boolAlpha(cell.activeEdgeHost, raw, secret, 1.0, 0.0)
    else
        cell.activeEdgeHost:SetAlpha(0)
    end
    cell.icon:SetDesaturated((not secret) and raw == false)
end

-- a cleanse cell with nothing to cure: frame, class colour and name, muted
local function idleLook(cell, state, size, badgeKey)
    emptyLook(cell)
    local c = cell._ezClassColor or classColor(state and state.classFile)
    cell.classBar:Show()
    cell.classBar:SetColorTexture(c.r, c.g, c.b, 0.6)
    TacticalUnitBoard.fitFontStringToWidth(cell.nameText, cell._ezShortName or "", size - 4, 10, 7)
    cell.nameText:SetTextColor(unpack(STYLE.textMuted))
    if badgeKey then
        TacticalUnitBoard.fitFontStringToWidth(cell.badgeText, ns:L(badgeKey), size - 4, 9, 7)
        cell.badgeText:SetTextColor(unpack(STYLE.textMuted))
    end
end

local function nameFor(cell, state)
    local name = state and state.name
    if cell.ezTarget then return "▶" .. TacticalUnitBoard.shortenUnitName(name, 3) end
    return TacticalUnitBoard.shortenUnitName(name, 4)
end

-----------------------------------------------------------------------------
-- Aura displays of the game (they draw what addon code can't read in combat)
-----------------------------------------------------------------------------
local auraAddonLoaded = false
local function loadAuraAddon()
    if auraAddonLoaded then return end
    auraAddonLoaded = true
    local load = ns.Api("C_AddOns", "LoadAddOn", "LoadAddOn")
    if load then pcall(load, "Blizzard_AuraContainer") end
end

local CLEANSE_SLOT_TYPES = { "Poison", "Disease", "Curse", "Magic" }

-- step colour curve: dispel type -> its colour
function TacticalUnitBoard.DispelCurve()
    if ns.dsCurve ~= nil then return ns.dsCurve or nil end
    ns.dsCurve = false
    local cu = _G.C_CurveUtil
    if type(cu) ~= "table" or type(cu.CreateColorCurve) ~= "function" then return nil end
    local ok, curve = pcall(cu.CreateColorCurve)
    if not ok or not curve then return nil end
    if curve.SetType and Enum and Enum.LuaCurveType then pcall(curve.SetType, curve, Enum.LuaCurveType.Step) end
    local enum = Enum and Enum.DispelType or {}
    local ids = { Magic = enum.Magic or 1, Curse = enum.Curse or 2, Disease = enum.Disease or 3, Poison = enum.Poison or 4 }
    if CreateColor then
        pcall(curve.AddPoint, curve, 0, CreateColor(0, 0, 0, 0))
        for t, id in pairs(ids) do
            local c = ns.DEBUFF_TYPES[t]
            pcall(curve.AddPoint, curve, id, CreateColor(c.r, c.g, c.b, 1))
        end
    end
    ns.dsCurve = curve
    return curve
end

local function cleanseFilters()
    local types = ns.Book.model.dispelTypes or {}
    local out = {}
    for _, t in ipairs(CLEANSE_SLOT_TYPES) do
        out[t] = types[t] and { includeDispelTypes = { [t] = true } } or { includeDispelTypes = {} }
    end
    return out
end

local function cleanseBadge(t)
    local entry = (ns.Book.model.dispelTypes or {})[t]
    if not entry then return "" end
    local fmt = (entry.buttonSlot == 2) and ns:L("BADGE_DISPEL_R") or ns:L("BADGE_DISPEL_L")
    return string.format(fmt, ns:L("SHORT_" .. t))
end

local function newContainer(cell)
    loadAuraAddon()
    local ok, ac = pcall(CreateFrame, "AuraContainer", nil, cell.face, "CustomAuraContainerTemplate")
    if not ok or not ac or type(ac.AddAuraSlot) ~= "function" then return nil end
    ac:EnableMouse(false)
    ac:SetAllPoints(cell.face)
    return ac
end

-- the parts drawn by an aura button that follow the cell (name, class colour, badge)
local function auraTexts(cell, ab, badge, level)
    local classBar = ab:CreateTexture(nil, "OVERLAY")
    classBar:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
    classBar:SetPoint("TOPRIGHT", ab, "TOPRIGHT", -2, -2)
    classBar:SetHeight(3)
    local nameText = ab:CreateFontString(nil, "OVERLAY")
    nameText:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
    nameText:SetPoint("TOPLEFT", ab, "TOPLEFT", 1, -5)
    nameText:SetPoint("TOPRIGHT", ab, "TOPRIGHT", -1, -5)
    nameText:SetJustifyH("CENTER")
    nameText:SetWordWrap(false)
    nameText:SetTextColor(unpack(STYLE.textMain))
    local badgeText = ab:CreateFontString(nil, "OVERLAY")
    badgeText:SetFont(STANDARD_TEXT_FONT, 8, "OUTLINE")
    badgeText:SetPoint("BOTTOMLEFT", ab, "BOTTOMLEFT", 1, 2)
    badgeText:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -1, 2)
    badgeText:SetJustifyH("CENTER")
    badgeText:SetWordWrap(false)
    local part = { name = nameText, bar = classBar, badge = badgeText, badgeKey = badge }
    cell._ezAuraParts = cell._ezAuraParts or {}
    cell._ezAuraParts[#cell._ezAuraParts + 1] = part
    -- the cell's present name and colour
    local c = cell._ezClassColor or classColor(nil)
    classBar:SetColorTexture(c.r, c.g, c.b, 1)
    nameText:SetText(cell._ezShortName or "")
    nameText:SetShown(cellSize(cell) > ns.SMALL_CELL_SIZE)
    badgeText:SetShown(not cell.ezPet)
    return part
end

local function buildCleanseContainer(cell)
    local ac = newContainer(cell)
    if not ac then return nil end
    local curve = TacticalUnitBoard.DispelCurve()
    local filters = cleanseFilters()
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset or 0
    for index, t in ipairs(CLEANSE_SLOT_TYPES) do
        local slotKey = "EZBC_DISPEL_" .. t
        local color = ns.DEBUFF_TYPES[t]
        pcall(ac.AddAuraSlot, ac, slotKey, "HARMFUL", {
            sortMethod = 0, sortDirection = 0,
            candidateFilters = filters[t],
            initializeFrame = function(ab)
                ab:EnableMouse(false)
                ab:ClearAllPoints()
                ab:SetAllPoints(cell.face)
                local entry = (ns.Book.model.dispelTypes or {})[t]
                ab:SetFrameLevel(cell.face:GetFrameLevel() + ((entry and entry.buttonSlot == 1) and 10 or 2) + (5 - index))
                local border = ab:CreateTexture(nil, "BACKGROUND")
                border:SetAllPoints(ab)
                border:SetColorTexture(1, 1, 1, 1)
                if ab.ClearDispelTypeTextures and ab.AddDispelTypeTexture and curve then
                    ab:ClearDispelTypeTextures()
                    ab:AddDispelTypeTexture(border, {
                        showIcon = false, showWhenHarmful = true, showWhenHelpful = false,
                        showWithoutDispelType = false, style = style, customDispelColorCurve = curve,
                    })
                else
                    border:SetColorTexture(color.r, color.g, color.b, 1)
                end
                local bg = ab:CreateTexture(nil, "BORDER")
                bg:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
                bg:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -2, 2)
                bg:SetColorTexture(0.06, 0.09, 0.12, 0.90)
                local icon = ab:CreateTexture(nil, "ARTWORK")
                icon:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
                icon:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -2, 2)
                icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                if ab.SetIcon then ab:SetIcon(icon) end
                local part = auraTexts(cell, ab, t)
                part.badge:SetTextColor(1, 0.95, 0.85)
                part.badge:SetText(cleanseBadge(t))
            end,
        })
    end
    pcall(ac.SetShown, ac, true)
    pcall(ac.SetEnabled, ac, true)
    cell._ezFilterSig = nil
    return ac
end

-- buffs in combat: a container per buff the cell's left click can cast,
-- showing the game's "present" picture over the cell's "missing" look
local function overlayFilter(def)
    local ids, any = {}, false
    for id in pairs(def and def.ids or {}) do
        ids[id] = true
        any = true
    end
    if not any then return nil end
    return { includeSpellIDs = ids }
end

local function buildOverlay(cell, def)
    local filter = overlayFilter(def)
    if not filter then return nil end
    local ac = newContainer(cell)
    if not ac then return nil end
    ac:SetAlpha(0)
    local ok = pcall(ac.AddAuraSlot, ac, "EZBC_BUFF_PRESENT", "HELPFUL", {
        sortMethod = 0, sortDirection = 0, candidateFilters = filter,
        initializeFrame = function(ab)
            ab:EnableMouse(false)
            ab:ClearAllPoints()
            ab:SetAllPoints(cell.face)
            ab:SetFrameLevel(cell.face:GetFrameLevel() + 12)
            local border = ab:CreateTexture(nil, "BACKGROUND")
            border:SetAllPoints(ab)
            border:SetColorTexture(0.17, 0.22, 0.26, 0.90)
            local icon = ab:CreateTexture(nil, "ARTWORK", nil, 0)
            icon:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
            icon:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -2, 2)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            if ab.SetIcon then ab:SetIcon(icon) end
            local tint = ab:CreateTexture(nil, "ARTWORK", nil, 1)
            tint:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
            tint:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -2, 2)
            tint:SetColorTexture(0.06, 0.09, 0.12, 0.78)
            if ab.SetDurationCooldown then
                local okCd, cd = pcall(CreateFrame, "Cooldown", nil, ab, "CooldownFrameTemplate")
                if okCd and cd then
                    cd:SetPoint("TOPLEFT", ab, "TOPLEFT", 2, -2)
                    cd:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", -2, 2)
                    if cd.SetDrawEdge then cd:SetDrawEdge(false) end
                    if cd.SetReverse then cd:SetReverse(true) end
                    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
                    cd:EnableMouse(false)
                    pcall(ab.SetDurationCooldown, ab, cd)
                end
            end
            local part = auraTexts(cell, ab, "OK")
            part.badge:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
            part.badge:SetText(ns:L("BADGE_BUFF_OK"))
        end,
    })
    if not ok then
        pcall(ac.SetEnabled, ac, false)
        pcall(ac.SetShown, ac, false)
        return nil
    end
    pcall(ac.SetShown, ac, true)
    pcall(ac.SetEnabled, ac, true)
    return ac
end

-- the unit an aura display follows (out of combat; in combat only when the
-- display is not protected, else it is hidden until combat ends)
local function containerUnit(cell, ac, unit)
    if not ac then return end
    if ac._ezUnit == unit then return end
    if Kit.InCombat() then
        local okP, protected = pcall(ac.IsProtected, ac)
        if not okP or protected or not pcall(ac.SetUnit, ac, unit) then
            ac._ezUnit = "\001"
            return
        end
    else
        pcall(ac.SetUnit, ac, unit)
    end
    ac._ezUnit = unit
end

-- the aura displays of a cell (out of combat): made, filtered, pointed at the unit
function TacticalUnitBoard.EnsureAuraDisplay(cell)
    if not ns.Protectable() or not cell.face then return end
    local unit = ns.Cells.Unit(cell)
    if cell.ezRole == "CLEANSE" then
        if not cell.auraContainer and not cell._ezNoContainer then
            cell.auraContainer = buildCleanseContainer(cell)
            if not cell.auraContainer then cell._ezNoContainer = true end
        end
        local ac = cell.auraContainer
        if ac then
            local filters = cleanseFilters()
            local sig = ""
            for _, t in ipairs(CLEANSE_SLOT_TYPES) do sig = sig .. t .. ((ns.Book.model.dispelTypes or {})[t] and "1" or "0") end
            if cell._ezFilterSig ~= sig and ac.SetAuraSlotCandidateFilters then
                for _, t in ipairs(CLEANSE_SLOT_TYPES) do
                    pcall(ac.SetAuraSlotCandidateFilters, ac, "EZBC_DISPEL_" .. t, filters[t])
                end
                cell._ezFilterSig = sig
            end
            containerUnit(cell, ac, unit)
        end
        return
    end
    -- buff cells: one display per buff the left click may cast
    local b = cell.bound
    if not b then return end
    cell.overlays = cell.overlays or {}
    local wanted = {}
    local function want(choice)
        if choice and choice.def then wanted[choice.def.key] = choice.def end
    end
    want(b.left)
    for _, c in ipairs(b.wheel or {}) do want(c) end
    for _, s in ipairs(b.seq and b.seq.steps or {}) do want(s.choice) end
    for key, def in pairs(wanted) do
        if cell.overlays[key] == nil then
            cell.overlays[key] = buildOverlay(cell, def) or false
        end
    end
    for _, ac in pairs(cell.overlays) do
        if ac then containerUnit(cell, ac, unit) end
    end
end

-- the name, colour and badges drawn on the aura buttons (pcall: refused while auras are secret)
local function syncAuraTexts(cell)
    local parts = cell._ezAuraParts
    if not parts then return end
    local c = cell._ezClassColor or classColor(nil)
    local showName = cellSize(cell) > ns.SMALL_CELL_SIZE
    for _, part in ipairs(parts) do
        if part.shownName ~= cell._ezShortName and pcall(part.name.SetText, part.name, cell._ezShortName or "") then
            part.shownName = cell._ezShortName
        end
        if part.shownColor ~= c and pcall(part.bar.SetColorTexture, part.bar, c.r, c.g, c.b, 1) then
            part.shownColor = c
        end
        if part.nameShown ~= showName and pcall(part.name.SetShown, part.name, showName) then
            part.nameShown = showName
        end
        if part.badgeKey and part.badgeKey ~= "OK" then
            local text = cleanseBadge(part.badgeKey)
            if part.shownBadge ~= text and pcall(part.badge.SetText, part.badge, text) then part.shownBadge = text end
        end
    end
end

-----------------------------------------------------------------------------
-- Drawing a cell
-----------------------------------------------------------------------------
function TacticalUnitBoard.UnitChanged(cell)
    if ns.Engine and ns.Engine.ForgetCells then ns.Engine.ForgetCells() end
    local unit = ns.Cells.Unit(cell)
    if unit then
        local state = ns.Planner.State(unit)
        ns.Auras.ReadUnit(unit, state)
        if cell.ezTarget then state.eligible = ns.Auras.TargetEligible() end
    end
    if cell.auraContainer then containerUnit(cell, cell.auraContainer, unit) end
    for _, ac in pairs(cell.overlays or {}) do
        if ac then containerUnit(cell, ac, unit) end
    end
    Kit.Defer(cell, function() TacticalUnitBoard.RefreshCell(cell) end)
end

-- the buff the cell is "about": what the left click casts now
local function aboutChoice(cell)
    return ns.Cells.LeftChoice(cell)
end

function TacticalUnitBoard.RefreshCell(cell)
    if not (cell and cell.face) then return end
    local unit = ns.Cells.Unit(cell)
    local state = unit and ns.Planner.states[unit]
    local size = cellSize(cell)
    cell.unit = unit
    cell.nameText:SetShown(size > ns.SMALL_CELL_SIZE)
    local overlays = cell.overlays or {}
    local function overlaysOff()
        for _, ac in pairs(overlays) do if ac then ac:SetAlpha(0) end end
    end
    local exists = state and state.exists
    if cell.ezTarget and exists and not state.eligible then exists = false end
    if not unit or not exists then
        if cell.auraContainer then cell.auraContainer:SetAlpha(0) end
        overlaysOff()
        emptyLook(cell)
        TacticalUnitBoard.RefreshCooldown(cell)
        return
    end
    local c = classColor(state.classFile)
    cell._ezShortName, cell._ezClassColor = nameFor(cell, state), c
    syncAuraTexts(cell)
    local b = cell.bound or {}

    if cell.ezRole == "CLEANSE" then
        local d = b.dispel1 or b.dispel2
        local raw, secret = ns.Auras.Range(d and d.id, unit)
        if not state.connected or state.dead then
            if cell.auraContainer then cell.auraContainer:SetAlpha(0) end
            idleLook(cell, state, size, state.dead and "BADGE_DEAD" or "BADGE_OFFLINE")
            TacticalUnitBoard.RefreshCooldown(cell)
            return
        end
        -- the game's display is always on; our own picture adds what can be
        -- read out of combat (the Abolish state)
        local ac = cell.auraContainer
        if ac then
            -- (a display still on the cell's last unit stays hidden until combat ends)
            if ac._ezUnit == unit then TacticalUnitBoard.boolAlpha(ac, raw, secret, 1.0, 0.42) else ac:SetAlpha(0) end
        end
        idleLook(cell, state, size)
        TacticalUnitBoard.boolAlpha(cell.face, raw, secret, 1.0, 0.42)
        -- (a debuff is drawn by the game's display: the cooldown of the cure shows over it)
        if state.topDebuff or ns.Auras.Restricted() then cell._isEmptySlot = false end
        if state.abolishing and not state.topDebuff then
            -- an Abolish spell is already curing it: our "Active" picture instead of the game's
            if ac then ac:SetAlpha(0) end
            shownLook(cell)
            cell.classBar:SetColorTexture(c.r, c.g, c.b, 1)
            fitText(cell.nameText, cell._ezShortName, size - 4, 10, 7)
            cell.nameText:SetTextColor(unpack(STYLE.textMain))
            local dt = ns.DEBUFF_TYPES[state.abolishing.dispelType] or { r = 0.3, g = 0.8, b = 0.5 }
            if state.abolishing.icon then pcall(cell.icon.SetTexture, cell.icon, state.abolishing.icon) end
            cell.innerBg:SetColorTexture(dt.r * 0.15, dt.g * 0.15, dt.b * 0.15, 0.72)
            fitText(cell.badgeText, ns:L("BADGE_ABOLISHING"), size - 4, 9, 7)
            cell.badgeText:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
            rangeLook(cell, raw, secret, false, size)
        end
        TacticalUnitBoard.RefreshCooldown(cell)
        return
    end

    -- buff cell
    shownLook(cell)
    cell.classBar:SetColorTexture(c.r, c.g, c.b, 1)
    fitText(cell.nameText, cell._ezShortName, size - 4, 10, 7)
    local about = aboutChoice(cell)
    local aboutDef = about and about.def
    local present = aboutDef and state.present[aboutDef.key]
    if present == true and aboutDef and state.expiring[aboutDef.key] then present = false end
    local unknown = aboutDef ~= nil and present == nil
    -- the game's "present" picture only where we can't read the buff
    for key, ac in pairs(overlays) do
        if ac then
            local on = unknown and aboutDef.key == key and state.connected and not state.dead and ac._ezUnit == unit
            ac:SetAlpha(on and 1 or 0)
        end
    end
    if not state.connected or state.dead then
        cell.icon:SetTexture(DEFAULT_SLOT_ICON)
        cell.icon:SetDesaturated(true)
        cell.innerBg:SetColorTexture(state.dead and 0.18 or 0.05, 0.05, state.dead and 0.05 or 0.08, 0.80)
        cell.shadeHost:SetAlpha(1)
        TacticalUnitBoard.assignCellActiveEdges(cell, false)
        local col = state.dead and STYLE.warn or STYLE.textMuted
        cell.nameText:SetTextColor(unpack(col))
        fitText(cell.badgeText, ns:L(state.dead and "BADGE_DEAD" or "BADGE_OFFLINE"), size - 4, 9, 7)
        cell.badgeText:SetTextColor(unpack(col))
        TacticalUnitBoard.RefreshCooldown(cell)
        return
    end
    cell.nameText:SetTextColor(unpack(STYLE.textMain))
    local raw, secret = ns.Auras.Range(about and about.rank and about.rank.id, unit)
    -- what is missing: the left click's buff first, then the right click's
    local missing, onRight
    if about and (present == false or unknown) then
        missing = about
    else
        local right = ns.Cells.RightChoice(cell)
        local rp = right and right.def and state.present[right.def.key]
        if rp == true and state.expiring[right.def.key] then rp = false end
        if right and rp == false and ns.Setting("trackSecondBuff") ~= false and not right.def.isOptionalBuff then
            missing, onRight = right, true
        end
    end
    if missing then
        cell.icon:SetTexture((missing.def and missing.def.icon) or DEFAULT_SLOT_ICON)
        cell.innerBg:SetColorTexture(0.18, 0.14, 0.04, 0.58)
        TacticalUnitBoard.assignCellActiveEdges(cell, true, STYLE.gold[1], STYLE.gold[2], STYLE.gold[3])
        fitText(cell.badgeText, ns:L(onRight and "BADGE_TARGET_BUFF_R" or "BADGE_TARGET_BUFF_L"), size - 4, 9, 7)
        if missing.isDownranked then
            cell.badgeText:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
        else
            cell.badgeText:SetTextColor(unpack(STYLE.gold))
        end
        rangeLook(cell, raw, secret, true, size)
    else
        local icon = (about and about.def and about.def.icon)
        if not icon then
            local learned = ns.Book.LearnedBuffs()
            icon = (learned[1] and learned[1].icon) or (ns.Book.model.primary and ns.Book.model.primary.icon) or DEFAULT_SLOT_ICON
        end
        cell.icon:SetTexture(icon)
        cell.innerBg:SetColorTexture(0.06, 0.09, 0.12, 0.78)
        TacticalUnitBoard.assignCellActiveEdges(cell, false)
        fitText(cell.badgeText, ns:L("BADGE_BUFF_OK"), size - 4, 9, 7)
        cell.badgeText:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
        rangeLook(cell, raw, secret, false, size)
    end
    TacticalUnitBoard.RefreshCooldown(cell)
end

-- range only (the slow tick and range events)
function TacticalUnitBoard.RefreshRange(cell)
    if not (cell and cell.face) or cell._isEmptySlot then return end
    local unit = ns.Cells.Unit(cell)
    if not unit then return end
    local size = cellSize(cell)
    local b = cell.bound or {}
    if cell.ezRole == "CLEANSE" then
        local d = b.dispel1 or b.dispel2
        local raw, secret = ns.Auras.Range(d and d.id, unit)
        local ac = cell.auraContainer
        if ac and ac._ezUnit == unit then TacticalUnitBoard.boolAlpha(ac, raw, secret, 1.0, 0.42) end
        return
    end
    local about = aboutChoice(cell)
    local raw, secret = ns.Auras.Range(about and about.rank and about.rank.id, unit)
    rangeLook(cell, raw, secret, cell.activeEdges and cell.activeEdges[1]:IsShown(), size)
end

-----------------------------------------------------------------------------
-- Cooldown of the left click's spell
-----------------------------------------------------------------------------
-- spell whose cooldown a cell shows; nil = nothing to show
function TacticalUnitBoard.cellCooldownSpellID(cell)
    if not cell or cell._isEmptySlot or not cell:IsShown() then return nil end
    local b = cell.bound
    if cell.ezRole == "CLEANSE" then
        local d = b and b.dispel1
        return d and d.id or nil
    end
    local choice = ns.Cells.LeftChoice(cell)
    local rank = choice and choice.rank
    if rank and rank.id then return rank.id end
    local def = ns.Planner.SlotDef(1)
    return def and def.highestSingle and def.highestSingle.id or nil
end

-- In combat cooldowns are secret: drawn by the game's DurationObject (or
-- handed to SetCooldown unread), only when the game says a cooldown changed
-- (changed = true) or the cell's spell changed. Out of combat a cooldown is
-- drawn again when its times change.
function TacticalUnitBoard.refreshCellCooldown(cell, changed)
    local cd = cell and cell.cooldown
    if not cd then return end
    local spellID = TacticalUnitBoard.cellCooldownSpellID(cell)
    if not spellID or not (C_Spell and type(C_Spell.GetSpellCooldown) == "function") then
        if cd:IsShown() then cd:Hide() end
        cell._ezCdSpell, cell._ezCdStart, cell._ezCdDur, cell._ezCdSecret = nil, nil, nil, nil
        return
    end
    if cell._ezCdSpell ~= spellID then
        cell._ezCdSpell = spellID
        changed = true
    end
    local start, duration, modRate
    local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
    if ok and type(info) == "table" and not Kit.IsSecret(info) then
        start, duration, modRate = info.startTime, info.duration, info.modRate
    end
    if Kit.IsSecret(start) or Kit.IsSecret(duration) or Kit.IsSecret(modRate) then
        if changed or not cell._ezCdSecret then
            local drawn = false
            if type(C_Spell.GetSpellCooldownDuration) == "function" and type(cd.SetCooldownFromDurationObject) == "function" then
                local okD, obj = pcall(C_Spell.GetSpellCooldownDuration, spellID)
                if okD and obj and pcall(cd.SetCooldownFromDurationObject, cd, obj) then drawn = true end
            end
            if not drawn and cd.SetCooldown then pcall(cd.SetCooldown, cd, start, duration) end
            cell._ezCdSecret = true
            cell._ezCdStart, cell._ezCdDur = nil, nil
        end
        if not cd:IsShown() then cd:Show() end
        return
    end
    cell._ezCdSecret = nil
    start, duration = tonumber(start) or 0, tonumber(duration) or 0
    if start > 0 and duration > 0 and (start + duration) > ns.Now() then
        if changed or cell._ezCdStart ~= start or cell._ezCdDur ~= duration then
            cd:SetCooldown(start, duration, tonumber(modRate) or 1)
            cell._ezCdStart, cell._ezCdDur = start, duration
        end
        if not cd:IsShown() then cd:Show() end
    else
        if cd:IsShown() then cd:Hide() end
        cell._ezCdStart, cell._ezCdDur = nil, nil
    end
end
TacticalUnitBoard.RefreshCooldown = TacticalUnitBoard.refreshCellCooldown

function TacticalUnitBoard.refreshAllCellCooldowns(changed)
    local board = TacticalUnitBoard.frame
    if not board or not board:IsShown() then return end
    for _, cell in ipairs(ns.Cells.list) do
        if cell:IsShown() then TacticalUnitBoard.refreshCellCooldown(cell, changed) end
    end
end

-----------------------------------------------------------------------------
-- Tooltips
-----------------------------------------------------------------------------
local function tooltipSig(cell, unit, state)
    local b = cell.bound or {}
    local about = aboutChoice(cell)
    local parts = {
        cell.ezRole, tostring(unit), tostring(state.name), tostring(state.level), tostring(state.classFile),
        tostring(state.connected), tostring(state.dead), tostring(about and about.castText),
        tostring(b.right and b.right.castText), tostring(b.gen), tostring(cell.wheelPick),
        tostring(Kit.InCombat()), tostring(ns.Sequence.NextText(cell)),
    }
    for _, d in ipairs(state.debuffs or {}) do parts[#parts + 1] = tostring(d.name) .. tostring(d.count) end
    for k, v in pairs(state.present or {}) do parts[#parts + 1] = k .. tostring(v) end
    return table.concat(parts, "|")
end

function TacticalUnitBoard.presentCellTooltip(cell, force)
    if not (cell and GameTooltip) then return end
    local unit = ns.Cells.Unit(cell)
    local state = unit and ns.Planner.states[unit]
    if not (state and state.exists) then
        if GameTooltip:IsOwned(cell) then GameTooltip:Hide() end
        return
    end
    local role = cell.ezRole
    local restricted = ns.Auras.Restricted()
    if role == "CLEANSE" and (not state.connected or state.dead or (not restricted and not state.topDebuff and not state.abolishing)) then
        if GameTooltip:IsOwned(cell) then GameTooltip:Hide() end
        return
    end
    local sig = tooltipSig(cell, unit, state)
    if not force and cell._lastTipSig == sig and GameTooltip:IsOwned(cell) and GameTooltip:IsShown() then return end
    cell._lastTipSig = sig
    local b = cell.bound or {}

    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    local c = classColor(state.classFile)
    local suffix = cell.ezTarget and (" |cff5CE0B8" .. ns:L("TIP_TARGET_TAG") .. "|r") or ""
    GameTooltip:AddLine(string.format("%s (%s)%s", state.name or unit,
        string.format(ns:L("TIP_UNIT_LEVEL"), tonumber(state.level) or 0, state.classLocale or ""), suffix), c.r, c.g, c.b)
    if not state.connected then
        GameTooltip:AddLine(ns:L("STATUS_OFFLINE"), unpack(STYLE.textMuted))
    elseif state.dead then
        GameTooltip:AddLine(ns:L("STATUS_DEAD"), unpack(STYLE.warn))
    elseif role == "CLEANSE" then
        if #(state.debuffs or {}) > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns:L("TIP_DEBUFF_HEADER"), unpack(STYLE.warn))
            for _, d in ipairs(state.debuffs) do
                local dt = ns.DEBUFF_TYPES[d.dispelType]
                local stack = (d.count and d.count > 1) and (" x" .. d.count) or ""
                local slot = (d.cure and d.cure.buttonSlot == 2) and "BADGE_DISPEL_R" or "BADGE_DISPEL_L"
                local badge = string.format(ns:L(slot), ns:L("SHORT_" .. d.dispelType))
                GameTooltip:AddLine(string.format(" • [%s] %s%s (%s)", badge, d.name, stack, ns:L("DEBUFF_" .. d.dispelType)),
                    dt and dt.r or 1, dt and dt.g or 0.4, dt and dt.b or 0.4)
            end
            if state.topDebuff and state.cureSpell then
                GameTooltip:AddLine(string.format(ns:L("TIP_CAST_DISPEL"), state.cureSpell.name or "?"), ACCENT_R, ACCENT_G, ACCENT_B)
            elseif state.abolishing then
                GameTooltip:AddLine(ns:L("TIP_ABOLISH_ACTIVE"), ACCENT_R, ACCENT_G, ACCENT_B)
            end
        end
    else
        local plan = state.plan or {}
        local about = aboutChoice(cell)
        local right = b.right
        local choices = plan.choices or {}
        if #choices > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns:L("TIP_BUFF_LIST_HEADER"), unpack(STYLE.gold))
            for _, ch in ipairs(choices) do
                local tag = " • "
                if about and ch.def == about.def then
                    tag = "|cffF1BD57[" .. ns:L("BADGE_TARGET_BUFF_L") .. "]|r"
                elseif right and ch.def == right.def then
                    tag = "|cffA7B9C5[" .. ns:L("BADGE_TARGET_BUFF_R") .. "]|r"
                end
                local p = state.present[ch.def.key]
                if p == true and state.expiring[ch.def.key] then p = false end
                local stateText = ""
                if p == false then
                    stateText = "|cffF1BD57(" .. ns:L("TIP_BUFF_STATE_MISSING") .. ")|r"
                elseif p == true then
                    stateText = "|cff5CE0B8(" .. ns:L("TIP_BUFF_STATE_ACTIVE") .. ")|r"
                end
                GameTooltip:AddLine(string.format(" %s %s %s", tag, ch.display or ch.castText or "?", stateText), unpack(STYLE.textMain))
                if ch.isDownranked and ch.rank then
                    GameTooltip:AddLine(string.format("   " .. ns:L("TIP_DOWNRANK_NOTE"), ch.targetLevel or state.level or 1,
                        ch.rank.minTargetLvl or 1), ACCENT_R, ACCENT_G, ACCENT_B)
                end
                local reagent = ch.isGroup and ch.rank and ns.Book.GroupReagent(ch.rank.id)
                if reagent then
                    if ns.Book.ReagentWaived(reagent) then
                        GameTooltip:AddLine("   " .. ns:L("TIP_REAGENT_WAIVED"), unpack(STYLE.textSub))
                    else
                        local name, count = ns.Book.ReagentInfo(reagent)
                        GameTooltip:AddLine(string.format("   " .. ns:L("TIP_REAGENT_COUNT"), name, count),
                            unpack(count < ns.REAGENT_LOW_STOCK and STYLE.warn or STYLE.textSub))
                    end
                end
            end
        end
        if #(plan.missing or {}) == 0 and not restricted then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns:L("STATUS_CLEAN"), ACCENT_R, ACCENT_G, ACCENT_B)
        end
        for _, tl in ipairs(plan.tooLow or {}) do
            GameTooltip:AddLine(string.format(ns:L("TIP_TOO_LOW_FOR_BUFF"), tonumber(tl.targetLevel) or 1,
                tl.def.displayName or "?", tl.minRank.minTargetLvl or 1), unpack(STYLE.textMuted))
        end
    end

    GameTooltip:AddLine(" ")
    if role == "BUFF" then
        local about = aboutChoice(cell)
        if about then
            GameTooltip:AddLine(string.format(ns:L("TIP_ACTION_LCLICK_BUFF"), about.display or about.castText), ACCENT_R, ACCENT_G, ACCENT_B)
            local later = not cell.wheelPick and ns.Sequence.NextText(cell)
            if later then GameTooltip:AddLine(string.format(ns:L("TIP_ACTION_LCLICK_NEXT"), later), unpack(STYLE.textSub)) end
        end
        if b.right then
            GameTooltip:AddLine(string.format(ns:L("TIP_ACTION_RCLICK_BUFF"), b.right.display or b.right.castText), unpack(STYLE.textSub))
        end
        if b.wheel and #b.wheel > 1 then
            GameTooltip:AddLine(ns:L("TIP_ACTION_CTRL_WHEEL_BUFF"), 0.95, 0.76, 0.33)
        end
    else
        if b.dispel1 then
            GameTooltip:AddLine(string.format(ns:L("TIP_ACTION_LCLICK_DISPEL"), b.dispel1.name), ACCENT_R, ACCENT_G, ACCENT_B)
        end
        if b.dispel2 then
            GameTooltip:AddLine(string.format(ns:L("TIP_ACTION_RCLICK_DISPEL"), b.dispel2.name), unpack(STYLE.textSub))
        end
    end
    GameTooltip:AddLine(ns:L("TIP_ACTION_ALT_LCLICK_TARGET"), unpack(STYLE.textMuted))
    if Kit.InCombat() and ns.Cells.Stale(cell) then
        GameTooltip:AddLine(ns:L("TIP_COMBAT_FIXED"), unpack(STYLE.textMuted))
    end
    GameTooltip:Show()
end

function TacticalUnitBoard.RefreshTooltip(cell)
    if cell and cell._isHovered and GameTooltip and GameTooltip:IsOwned(cell) then
        TacticalUnitBoard.presentCellTooltip(cell, false)
    end
end

function TacticalUnitBoard.CellEnter(cell)
    cell._isHovered = true
    if cell.glow then cell.glow:Show() end
    TacticalUnitBoard.Wake()
    local unit = ns.Cells.Unit(cell)
    if unit and ns.Engine and not Kit.InCombat() then ns.Engine.Rescan(unit, true) end
    TacticalUnitBoard.presentCellTooltip(cell, true)
end

function TacticalUnitBoard.CellLeave(cell)
    cell._isHovered = false
    if cell.glow then cell.glow:Hide() end
    cell._lastTipSig = nil
    if GameTooltip and GameTooltip:IsOwned(cell) then GameTooltip:Hide() end
end

-- after a click: the cell again shortly (the cast lands a moment later)
function TacticalUnitBoard.AfterClick(cell)
    local function again()
        local unit = ns.Cells.Unit(cell)
        if unit and ns.Engine then ns.Engine.Rescan(unit, true) end
        TacticalUnitBoard.RefreshCell(cell)
        if cell._isHovered then TacticalUnitBoard.presentCellTooltip(cell, true) end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, again)
        C_Timer.After(0.25, again)
    else
        again()
    end
end

-----------------------------------------------------------------------------
-- The board frame
-----------------------------------------------------------------------------
function TacticalUnitBoard.persistBoardPosition(frame)
    local db = ns.DB()
    if not db or not frame then return end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    db.boardPoint = { point or "TOPLEFT", relPoint or "BOTTOMLEFT", math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) }
end

local dragBadge
local function prepareDragBadge()
    if dragBadge then return dragBadge end
    dragBadge = CreateFrame("Frame", nil, UIParent, BACKDROP)
    dragBadge:SetSize(140, 22)
    dragBadge:SetFrameStrata("TOOLTIP")
    dragBadge:Hide()
    ns.UIKit:ApplyBackdrop(dragBadge)
    dragBadge:SetBackdropColor(0.11, 0.20, 0.22, 0.96)
    dragBadge:SetBackdropBorderColor(ACCENT_R, ACCENT_G, ACCENT_B, 1)
    dragBadge.text = dragBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dragBadge.text:SetPoint("CENTER")
    return dragBadge
end

local function buildSectionBar(board, key)
    -- the headers hang from this empty frame, not from the bar: the bar is then
    -- no secure frame's anchor and its mouse can be turned off in combat
    local spacer = CreateFrame("Frame", nil, board)
    spacer:EnableMouse(false)
    spacer:SetHeight(20)
    local bar = CreateFrame("Button", nil, board)
    bar.spacer = spacer
    bar:SetPoint("TOPLEFT", spacer, "TOPLEFT")
    bar:SetPoint("BOTTOMRIGHT", spacer, "BOTTOMRIGHT")
    bar:RegisterForClicks("AnyUp")
    bar:RegisterForDrag("LeftButton")
    bar.key = key
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(0.114, 0.157, 0.192, 0.92)
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bar.label:SetPoint("LEFT", 12, 0)
    bar.label:SetJustifyH("LEFT")
    bar.label:SetTextColor(0.929, 0.957, 0.969)
    bar.grip = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bar.grip:SetPoint("RIGHT", -8, 0)
    bar.grip:SetText("↕")
    bar.grip:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.85)
    bar.accent = bar:CreateTexture(nil, "ARTWORK")
    bar.accent:SetColorTexture(ACCENT_R, ACCENT_G, ACCENT_B, 0.95)
    bar.accent:SetPoint("TOPLEFT")
    bar.accent:SetPoint("BOTTOMLEFT")
    bar.accent:SetWidth(2)
    bar:SetScript("OnClick", function(self)
        if self.justDragged then
            self.justDragged = nil
            return
        end
        local db = ns.DB()
        if not db or Kit.InCombat() then return end
        if not hoverUI and db.lockBoard then return end
        db.collapsedGroups = type(db.collapsedGroups) == "table" and db.collapsedGroups or {}
        db.collapsedGroups[key] = not db.collapsedGroups[key]
        TacticalUnitBoard.Layout()
        if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
    end)
    bar:SetScript("OnDragStart", function(self)
        local db = ns.DB()
        if not db or db.lockBoard or Kit.InCombat() then return end
        self.justDragged = true
        draggingSection = key
        self.bg:SetColorTexture(0.16, 0.25, 0.28, 0.98)
        local badge = prepareDragBadge()
        badge.text:SetText("↕  " .. TacticalUnitBoard.resolveSectionGroupLabel(key))
        badge:SetWidth(math.max(110, (badge.text:GetStringWidth() or 80) + 24))
        badge:Show()
        TacticalUnitBoard.Wake()
    end)
    bar:SetScript("OnDragStop", function(self)
        if draggingSection ~= key then return end
        draggingSection = nil
        if dragBadge then dragBadge:Hide() end
        self.bg:SetColorTexture(0.114, 0.157, 0.192, 0.92)
        TacticalUnitBoard.Layout()
        if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
    end)
    bar:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(0.16, draggingSection == key and 0.25 or 0.22, draggingSection == key and 0.28 or 0.27, 0.98)
        TacticalUnitBoard.Wake()
    end)
    bar:SetScript("OnLeave", function(self)
        local dragging = draggingSection == key
        self.bg:SetColorTexture(dragging and 0.16 or 0.114, dragging and 0.25 or 0.157, dragging and 0.28 or 0.192, dragging and 0.98 or 0.92)
    end)
    return bar
end

local function toolbarButton(parent, name, iconName, offset, tipKey, onClick)
    local b = CreateFrame("Button", name, parent, BACKDROP)
    b:SetSize(23, 23)
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", offset, -3)
    ns.UIKit:ApplyBackdrop(b)
    b:SetBackdropColor(0.114, 0.157, 0.192, 0.92)
    b:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.95)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    b.icon:SetTexture(MEDIA_PATH .. iconName .. ".tga")
    b:SetScript("OnEnter", function(self)
        self:SetBackdropColor(0.16, 0.24, 0.26, 0.98)
        self:SetBackdropBorderColor(ACCENT_R, ACCENT_G, ACCENT_B, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(ns:L("ADDON_TITLE"), ACCENT_R, ACCENT_G, ACCENT_B)
        GameTooltip:AddLine(ns:L(tipKey), 0.929, 0.957, 0.969, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.114, 0.157, 0.192, 0.92)
        self:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.95)
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", onClick)
    b:Hide()
    return b
end

function TacticalUnitBoard.Build()
    if TacticalUnitBoard.frame then return TacticalUnitBoard.frame end
    local board = CreateFrame("Frame", "EzWoWSpellControlBoard", UIParent)
    board:SetSize(216, TITLE_H)
    board:SetClampedToScreen(true)
    board:SetMovable(true)
    board:EnableMouse(false)
    TacticalUnitBoard.frame = board
    ns.boardFrame = board
    TacticalUnitBoard.PlaceBoard()

    -- background and outline (follows the content, also when cells come in combat)
    local bg = CreateFrame("Frame", nil, board, BACKDROP)
    bg:EnableMouse(false)
    bg:SetFrameLevel(math.max(0, board:GetFrameLevel()))
    ns.UIKit:ApplyBackdrop(bg, 1, 1)
    bg:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.90)
    bg:SetBackdropColor(0.071, 0.094, 0.122, 0.93)
    board.bg = bg

    local titleBar = CreateFrame("Frame", nil, board)
    titleBar:SetHeight(TITLE_H)
    titleBar:EnableMouse(false)
    board.titleBar = titleBar
    local title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 12, -8)
    title:SetTextColor(ACCENT_R, ACCENT_G, ACCENT_B)
    title:SetText(ns:L("BOARD_TITLE"))
    board.title = title

    local titleHover = CreateFrame("Frame", nil, titleBar, BACKDROP)
    -- (only as wide as the title text: the empty strip next to it takes no mouse)
    titleHover:SetPoint("TOPLEFT", titleBar, "TOPLEFT", 5, -3)
    titleHover:SetSize(math.max(60, (Kit.Num(title:GetStringWidth()) or 120) + 14), 23)
    if titleHover.SetBackdrop then
        titleHover:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        titleHover:SetBackdropBorderColor(ACCENT_R, ACCENT_G, ACCENT_B, 0)
    end
    titleHover:EnableMouse(true)
    titleHover:RegisterForDrag("LeftButton")
    titleHover:SetScript("OnDragStart", function()
        if Kit.InCombat() then return end
        local db = ns.DB()
        if not Kit.Bool(ns.Ask(IsControlKeyDown)) and db and db.lockBoard then return end
        draggingTitle = true
        board:StartMoving()
        if not hoverUI then TacticalUnitBoard.ShowHoverUI(true) end
    end)
    titleHover:SetScript("OnDragStop", function()
        if not draggingTitle then return end
        draggingTitle = false
        board:StopMovingOrSizing()
        TacticalUnitBoard.persistBoardPosition(board)
    end)
    titleHover:SetScript("OnEnter", function(self)
        titleHoverSince = ns.Now()
        TacticalUnitBoard.Wake()
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(ns:L("ADDON_TITLE"), ACCENT_R, ACCENT_G, ACCENT_B)
        GameTooltip:AddLine(ns:L("TITLE_HELP_1"), 0.929, 0.957, 0.969, true)
        GameTooltip:AddLine(ns:L("TITLE_HELP_2"), 0.655, 0.725, 0.773, true)
        GameTooltip:AddLine(ns:L("TITLE_HELP_3"), 0.655, 0.725, 0.773, true)
        GameTooltip:Show()
    end)
    titleHover:SetScript("OnLeave", function()
        titleHoverSince = nil
        GameTooltip:Hide()
    end)
    board.titleHover = titleHover

    board.foldBtn = toolbarButton(titleBar, "EzBCFoldButton", "fold", -57, "FOLD_TIP", function()
        local db = ns.DB()
        if not db or Kit.InCombat() then return end
        db.collapsedGroups = type(db.collapsedGroups) == "table" and db.collapsedGroups or {}
        local all = db.collapsedGroups.buff and db.collapsedGroups.cleanse
        db.collapsedGroups.buff, db.collapsedGroups.cleanse = not all, not all
        TacticalUnitBoard.Layout()
        if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
    end)
    board.lockBtn = toolbarButton(titleBar, "EzBCLockButton", "unlock", -32, "LOCK_TIP", function()
        local db = ns.DB()
        if not db then return end
        db.lockBoard = not db.lockBoard
        TacticalUnitBoard.ShowHoverUI(hoverUI)
        TacticalUnitBoard.Layout()
        if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
    end)
    board.gearBtn = toolbarButton(titleBar, "EzBCSettingsButton", "gear", -6, "GEAR_TIP", function()
        if ns.ToggleSettingsWindow then ns:ToggleSettingsWindow() end
    end)

    local grip = CreateFrame("Button", "EzWoWSpellControlResizeHandle", board)
    grip:SetSize(19, 19)
    grip:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(board:GetFrameLevel() + 30)
    local gripIcon = grip:CreateTexture(nil, "ARTWORK")
    gripIcon:SetAllPoints()
    gripIcon:SetTexture(MEDIA_PATH .. "resize.tga")
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function(self)
        local db = ns.DB()
        if not db or db.lockBoard or Kit.InCombat() then return end
        self.startX = select(1, GetCursorPosition()) / (board:GetEffectiveScale() or 1)
        self.startW = board:GetWidth()
        self.sizing = true
        TacticalUnitBoard.Wake()
    end)
    grip:SetScript("OnDragStop", function(self)
        if not self.sizing then return end
        self.sizing = false
        local db = ns.DB()
        if not db or Kit.InCombat() then return end
        local x = select(1, GetCursorPosition()) / (board:GetEffectiveScale() or 1)
        local width = math.max(165, math.min(900, math.floor((self.startW or 200) + x - (self.startX or x) + 0.5)))
        local size = ns:GetCellSize()
        db.manualWidth = width
        db.manualHeight = nil
        db.columns = math.max(1, math.min(10, math.floor((width - 16) / (size + 4))))
        ns.Cells.ConfigureHeaders()
        TacticalUnitBoard.Layout()
        if ns.RefreshSettingsTexts then ns:RefreshSettingsTexts() end
    end)
    grip:Hide()
    board.resizeGrip = grip

    board.sectionBars = { buff = buildSectionBar(board, "buff"), cleanse = buildSectionBar(board, "cleanse") }
    board.buffHeader, board.cleanseHeader = board.sectionBars.buff, board.sectionBars.cleanse
    board.sectionHeaders = board.sectionBars

    -- the secure part (headers, cells) at once: also after a /reload in combat
    ns.Cells.Build(board)
    TacticalUnitBoard.LayoutNow()
    return board
end

function TacticalUnitBoard.PlaceBoard()
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not ns.Protectable() then return end
    board:ClearAllPoints()
    local p = db and db.boardPoint
    if type(p) == "table" and p[1] then
        board:SetPoint(p[1], UIParent, p[2] or p[1], tonumber(p[3]) or 0, tonumber(p[4]) or 0)
    else
        board:SetPoint("CENTER", UIParent, "CENTER", -260, 60)
    end
end

function TacticalUnitBoard.ResetPosition()
    local db = ns.DB()
    if db then
        db.boardPoint, db.manualWidth, db.manualHeight = nil, nil, nil
        db.sectionOrder = { "buff", "cleanse" }
    end
    if not Kit.InCombat() and TacticalUnitBoard.frame then
        TacticalUnitBoard.frame:ClearAllPoints()
        TacticalUnitBoard.frame:SetPoint("CENTER", UIParent, "CENTER", -260, 60)
    end
    ns.Cells.ConfigureHeaders()
    TacticalUnitBoard.Layout()
end

-----------------------------------------------------------------------------
-- Layout (out of combat): the board's parts hang from each other, so rows
-- added by the headers in combat push everything below them down (or up
-- with "grow upward") and the background follows.
-----------------------------------------------------------------------------
function TacticalUnitBoard.Layout()
    return Kit.AfterCombat("EzWoW-SpellControl.layout", TacticalUnitBoard.LayoutNow)
end

local function boardWidth()
    local db = ns.DB() or {}
    local size = ns:GetCellSize()
    local cols = math.max(1, tonumber(db.columns) or 5)
    local w = tonumber(db.manualWidth) or (16 + cols * (size + 4))
    return math.max(165, w)
end

local function setShown(f, shown)
    if not f then return end
    if shown then f:Show() else f:Hide() end
end

function TacticalUnitBoard.LayoutNow()
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db or not ns.Protectable() then return end
    local width = boardWidth()
    local growUp = db.growUp and true or false
    local collapsed = type(db.collapsedGroups) == "table" and db.collapsedGroups or {}
    local elements = {}   -- { frame, gapAbove }
    local loose = {}      -- target cells that hang under the board
    local faded = board.ezFaded and true or false
    TacticalUnitBoard.prepareSectionOrder()
    for _, key in ipairs(sectionOrder) do
        local section = ns.Cells.sections[key]
        local bar = board.sectionBars[key]
        local wanted = section and TacticalUnitBoard.SectionWanted(key)
        local open = wanted and not collapsed[key]
        setShown(bar, wanted)
        setShown(bar.spacer, wanted)
        if wanted then
            bar.spacer:SetWidth(width - 16)
            elements[#elements + 1] = { bar.spacer, #elements == 0 and 4 or 5 }
        end
        for _, h in ipairs(section and section.headers or {}) do
            local inBoard = open
            -- (a faded-out board keeps its shape: the headers stay in place, hidden)
            setShown(h, inBoard and not faded)
            if inBoard then elements[#elements + 1] = { h, (h.ezGroup == 1) and 5 or 0 } end
        end
        local t = section and section.target
        if t then
            local mode = ns.Cells.TargetMode()
            ns.Cells.ConfigureTarget(section, not open or faded)
            if open and mode == "keep" then
                elements[#elements + 1] = { t, 0 }
            elseif open and mode == "loose" then
                loose[#loose + 1] = t
            end
        end
    end
    local titleBar, bg = board.titleBar, board.bg
    -- switching between growing up and down: the content stays where it is on
    -- screen (the board's anchor becomes the foot, or the title)
    if board.ezGrowUp ~= nil and board.ezGrowUp ~= growUp then
        local left, top, bottom = bg:GetLeft(), bg:GetTop(), bg:GetBottom()
        if left and top and bottom then
            board:ClearAllPoints()
            if growUp then
                board:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
            else
                board:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
            end
            TacticalUnitBoard.persistBoardPosition(board)
        end
    end
    board.ezGrowUp = growUp
    board:SetWidth(width)
    board:SetHeight(growUp and FOOT_H or TITLE_H)
    titleBar:ClearAllPoints()
    bg:ClearAllPoints()
    for _, e in ipairs(elements) do e[1]:ClearAllPoints() end
    if growUp then
        -- the board is the foot; the last part sits on it, the title on the first
        local below = nil
        for i = #elements, 1, -1 do
            local f = elements[i][1]
            if below then
                f:SetPoint("BOTTOMLEFT", below, "TOPLEFT", 0, elements[i + 1][2])
            else
                f:SetPoint("BOTTOMLEFT", board, "TOPLEFT", 8, 2)
            end
            below = f
        end
        if below then
            titleBar:SetPoint("BOTTOMLEFT", below, "TOPLEFT", -8, elements[1][2])
        else
            titleBar:SetPoint("BOTTOMLEFT", board, "TOPLEFT", 0, 0)
        end
        titleBar:SetWidth(width)
        bg:SetPoint("BOTTOMLEFT", board, "BOTTOMLEFT")
        bg:SetPoint("RIGHT", board, "RIGHT")
        bg:SetPoint("TOP", titleBar, "TOP")
        for i, t in ipairs(loose) do
            t:ClearAllPoints()
            t:SetPoint("BOTTOMLEFT", titleBar, "TOPLEFT", 8 + (i - 1) * (ns:GetCellSize() + 4), 2)
        end
    else
        titleBar:SetPoint("TOPLEFT", board, "TOPLEFT")
        titleBar:SetPoint("TOPRIGHT", board, "TOPRIGHT")
        local above = nil
        for _, e in ipairs(elements) do
            if above then
                e[1]:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -e[2])
            else
                e[1]:SetPoint("TOPLEFT", board, "BOTTOMLEFT", 8, -e[2])
            end
            above = e[1]
        end
        bg:SetPoint("TOPLEFT", board, "TOPLEFT")
        bg:SetPoint("RIGHT", board, "RIGHT")
        bg:SetPoint("BOTTOM", above or board, "BOTTOM", 0, -FOOT_H)
        for i, t in ipairs(loose) do
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", bg, "BOTTOMLEFT", 8 + (i - 1) * (ns:GetCellSize() + 4), -2)
        end
    end
    if board.lockBtn and board.lockBtn.icon then
        board.lockBtn.icon:SetTexture(MEDIA_PATH .. (db.lockBoard and "lock" or "unlock") .. ".tga")
    end
    if board.titleHover and board.title then
        board.titleHover:SetWidth(math.max(60, (Kit.Num(board.title:GetStringWidth()) or 120) + 14))
    end
    TacticalUnitBoard.UpdateLabels()
    TacticalUnitBoard.ShowHoverUI(hoverUI)
    setShown(board, db.showBoard ~= false)
    TacticalUnitBoard.Wake()
end

-- section bar texts: "v  Buffs  |  N" (+ reagent warning); safe in combat
function TacticalUnitBoard.UpdateLabels()
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db then return end
    local collapsed = type(db.collapsedGroups) == "table" and db.collapsedGroups or {}
    local width = board:GetWidth() or 200
    for key, bar in pairs(board.sectionBars) do
        local count = 0
        for _, cell in ipairs(ns.Cells.list) do
            if cell.ezSection == key and cell:IsShown() and ns.Cells.Unit(cell) and not (cell.ezTarget and cell._isEmptySlot) then
                count = count + 1
            end
        end
        local base = (collapsed[key] and ">  " or "v  ") .. TacticalUnitBoard.resolveSectionGroupLabel(key) .. "  |  " .. count
        local suffix = ""
        if key == "buff" then
            local item = ns.Planner.SlotGroupReagent()
            if item then
                local name, have, icon = ns.Book.ReagentInfo(item)
                if have < ns.REAGENT_LOW_STOCK then
                    local tag = icon and ("|T" .. tostring(icon) .. ":0|t") or name
                    suffix = "  |cffE77C70" .. tag .. " " .. string.format(ns:L("HDR_REAGENT_LOW"), have) .. "|r"
                end
            end
        end
        local text = base .. suffix
        if bar._ezText ~= text then
            bar._ezText = text
            bar.label:SetText(text)
            ns.UIKit:FitFontString(bar.label, width - 50, 1)
        end
        if bar.grip then bar.grip:SetAlpha(db.lockBoard and 0 or 1) end
    end
end

-----------------------------------------------------------------------------
-- Hover look, fade (driven only while something moves or the mouse is on it)
-----------------------------------------------------------------------------
function TacticalUnitBoard.ShowHoverUI(show)
    hoverUI = show and true or false
    hoverExit = 0
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db then return end
    local locked = db.lockBoard
    local clear = locked and not show
    for _, bar in pairs(board.sectionBars) do
        if bar.bg then bar.bg:SetAlpha(clear and 0 or 1) end
        if bar.accent then bar.accent:SetAlpha(clear and 0 or 1) end
    end
    TacticalUnitBoard.UpdateMouse()
    setShown(board.foldBtn, show)
    setShown(board.gearBtn, show)
    setShown(board.lockBtn, show)
    setShown(board.resizeGrip, show and not locked)
    if board.titleHover and board.titleHover.SetBackdropBorderColor then
        board.titleHover:SetBackdropBorderColor(ACCENT_R, ACCENT_G, ACCENT_B, show and 0.90 or 0)
    end
    local bg = board.bg
    if show then
        bg:SetBackdropColor(0.071, 0.094, 0.122, 0.88)
        bg:SetBackdropBorderColor(ACCENT_R, ACCENT_G, ACCENT_B, 0.90)
    else
        bg:SetBackdropColor(0.071, 0.094, 0.122, locked and 0 or 0.93)
        bg:SetBackdropBorderColor(0.204, 0.298, 0.357, locked and 0 or 0.90)
    end
end

local driver
local function mouseOnBoard(board)
    if board.bg:IsMouseOver() or (board.resizeGrip and board.resizeGrip:IsShown() and board.resizeGrip:IsMouseOver()) then return true end
    return board.titleBar:IsMouseOver()
end

local function tick(_, elapsed)
    elapsed = elapsed or 0
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db then driver:Hide() return end
    local busy = false
    local over = mouseOnBoard(board)
    if not hoverUI and titleHoverSince then
        busy = true
        local overTitle = board.titleHover:IsMouseOver()
        if not overTitle then
            titleHoverSince = nil
        elseif TacticalUnitBoard.titleHoverDue(titleHoverSince, ns.Now(), overTitle) then
            titleHoverSince = nil
            TacticalUnitBoard.ShowHoverUI(true)
        end
    end
    if hoverUI then
        busy = true
        if draggingTitle or draggingSection or over or (board.resizeGrip and board.resizeGrip.sizing) then
            hoverExit = 0
        else
            hoverExit = hoverExit + elapsed
            if hoverExit >= 0.15 then TacticalUnitBoard.ShowHoverUI(false) end
        end
    end
    if draggingSection and not Kit.InCombat() then
        busy = true
        local x, y = GetCursorPosition()
        local scale = board:GetEffectiveScale() or 1
        local cy = y / scale
        if dragBadge and dragBadge:IsShown() then
            local s = dragBadge:GetEffectiveScale() or 1
            dragBadge:ClearAllPoints()
            dragBadge:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s + 16)
        end
        TacticalUnitBoard.prepareSectionOrder()
        for index, key in ipairs(sectionOrder) do
            local bar = board.sectionBars[key]
            if bar and bar:IsShown() and key ~= draggingSection then
                local top, bottom = bar:GetTop(), bar:GetBottom()
                if top and bottom and cy <= top + 6 and cy >= bottom - 6 then
                    local from
                    for i, k in ipairs(sectionOrder) do if k == draggingSection then from = i break end end
                    if from and from ~= index then
                        table.remove(sectionOrder, from)
                        table.insert(sectionOrder, index, draggingSection)
                        db.sectionOrder = sectionOrder
                        TacticalUnitBoard.LayoutNow()
                    end
                    break
                end
            end
        end
    end
    local target = tonumber(db.opacity) or 1
    -- (no fading in combat: hidden cells could not come back until it ends)
    local fadeOut = db.fade and not Kit.InCombat() and not (hoverUI or draggingTitle or draggingSection or over
        or (ns.settingsFrame and ns.settingsFrame:IsShown()))
    if fadeOut then target = 0 end
    if db.fade and over then busy = true end
    if board.ezFaded and not fadeOut then TacticalUnitBoard.SetFaded(false) end
    local alpha = board:GetAlpha() or 1
    if math.abs(alpha - target) > 0.005 then
        busy = true
        local step = elapsed * 5
        if alpha < target then alpha = math.min(target, alpha + step) else alpha = math.max(target, alpha - step) end
        board:SetAlpha(alpha)
    end
    -- faded out: nothing of it takes the mouse any more
    if fadeOut and alpha <= 0.005 and not board.ezFaded then TacticalUnitBoard.SetFaded(true) end
    if not busy then driver:Hide() end
end

-- the parts of the board that take the mouse: only while they are drawn
function TacticalUnitBoard.UpdateMouse()
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db then return end
    local faded = board.ezFaded and true or false
    if board.titleHover then board.titleHover:EnableMouse(not faded) end
    local clear = faded or (db.lockBoard and not hoverUI)
    for _, bar in pairs(board.sectionBars) do bar:EnableMouse(not clear) end
end

-- "show only on mouseover": faded out, its cells are hidden (out of combat)
-- and a light look at the cursor (10 times a second, only then) wakes it
local fadeTicker
local function fadeWatch()
    local board = TacticalUnitBoard.frame
    if not (board and board.ezFaded) then
        if fadeTicker then fadeTicker:Cancel() end
        fadeTicker = nil
        return
    end
    if mouseOnBoard(board) then TacticalUnitBoard.Wake() end
end

function TacticalUnitBoard.SetFaded(faded)
    local board = TacticalUnitBoard.frame
    if not board or not ns.Protectable() then return end
    faded = faded and true or false
    if (board.ezFaded and true or false) == faded then return end
    board.ezFaded = faded
    TacticalUnitBoard.LayoutNow()
    TacticalUnitBoard.UpdateMouse()
    if faded then
        if not fadeTicker and C_Timer and C_Timer.NewTicker then fadeTicker = C_Timer.NewTicker(0.1, fadeWatch) end
    else
        if fadeTicker then fadeTicker:Cancel() end
        fadeTicker = nil
        if ns.Engine then ns.Engine.MarkAll() end
    end
end

-- combat starts (still allowed): a faded-out board is shown at once
function TacticalUnitBoard.BeforeCombat()
    local board = TacticalUnitBoard.frame
    local db = ns.DB()
    if not board or not db then return end
    if board.ezFaded then TacticalUnitBoard.SetFaded(false) end
    if db.fade then board:SetAlpha(tonumber(db.opacity) or 1) end
end

-- (no per-frame work while nothing moves: woken by mouse enter, settings, drags)
function TacticalUnitBoard.Wake()
    if not driver then
        driver = CreateFrame("Frame")
        driver:Hide()
        driver:SetScript("OnUpdate", tick)
    end
    driver:Show()
end

-----------------------------------------------------------------------------
-- Everything again (after a new binding, a language change)
-----------------------------------------------------------------------------
function TacticalUnitBoard.RefreshAll()
    for _, cell in ipairs(ns.Cells.list) do
        if ns.Protectable() then TacticalUnitBoard.EnsureAuraDisplay(cell) end
        TacticalUnitBoard.RefreshCell(cell)
        TacticalUnitBoard.RefreshTooltip(cell)
    end
    TacticalUnitBoard.UpdateLabels()
end

-- the developer check's view of the board (plain values only)
function TacticalUnitBoard.DevRows()
    local rows = {}
    local board = TacticalUnitBoard.frame
    if not board or not board:IsVisible() then return rows end
    for _, cell in ipairs(ns.Cells.list) do
        if #rows >= 60 then break end
        if cell:IsVisible() and cell.icon then
            local okT, tex = pcall(cell.icon.GetTexture, cell.icon)
            local okD, desat = pcall(cell.icon.IsDesaturated, cell.icon)
            local b = cell.bound or {}
            local about = ns.Cells.LeftChoice(cell)
            rows[#rows + 1] = {
                name = Kit.Str(cell.nameText:GetText()), badge = Kit.Str(cell.badgeText:GetText()),
                icon = okT and ns.Plain(tex) or nil, desaturated = okD and Kit.Bool(desat) or nil,
                alpha = Kit.Num(cell.face:GetAlpha()), outOfRangeAlpha = Kit.Num(cell.oorBadgeHost:GetAlpha()),
                unit = ns.Cells.Unit(cell), cell = cell:GetName(),
                left = about and about.castText or (b.dispel1 and b.dispel1.name) or nil,
                right = (b.right and b.right.castText) or (b.dispel2 and b.dispel2.name) or nil,
                stale = ns.Cells.Stale(cell) or nil,
            }
        end
    end
    return rows
end
