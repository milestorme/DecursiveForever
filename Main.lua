local ADDON_NAME = ...

-- Decursive's original micro-unit frames are 20px squares. This addon defaults to 30px,
-- arranged ten across near the upper-right area of the screen.
local DEFAULTS = {
    shown = true,
    scale = 1,
    point = "TOPRIGHT",
    x = -260,
    y = -150,
    locked = false,
    perRow = 10,
    tileSize = 30,
    tileSizeDefaultVersion = 2,
    layoutVersion = 2,
    spacing = 3,
    alpha = 1,
    growUp = false,
    spellOverrides = {},
    dispelKeys = {},
    includePets = true,
    includeFocus = true,
    priorityList = "",
    skipList = "",
    soundAlerts = true,
}

local DEFAULT_MINIMAP_POSITION = 220
local MAX_UNITS = 81 -- 40 players + up to 40 pets + one focus unit.
local TILE_SIZE = 30
local GAP = 3
local rows = {}
local activeUnitCount = 0
local container
local grip
local initialized = false
local knownSpellsByType = {}
local RefreshAuraSoundRegistrations
local RescanAndApplySpells
local ScheduleSpellbookRetry
local spellbookRetryScheduled = false
local spellbookRetryAttempts = 0
local pendingSpellScanAnnouncement = false
local spellbookScanPending = false
local MAX_SPELLBOOK_RETRIES = 15

-- Spell IDs and types follow Decursive's Forever/Classic spell registry.
-- A candidate is only used when the player or pet spellbook reports it as known.
local CANDIDATES = {
    { id = 2782, class = "DRUID", names = { "Remove Curse" }, types = { "CURSE" }, priority = 10 },
    { id = 2893, class = "DRUID", names = { "Abolish Poison" }, types = { "POISON" }, priority = 20 },
    { id = 8946, class = "DRUID", names = { "Cure Poison" }, types = { "POISON" }, priority = 10 },
    { id = 475, class = "MAGE", names = { "Remove Curse" }, types = { "CURSE" }, priority = 10 },
    { id = 412113, class = "MAGE", names = { "Remove Greater Curse" }, types = { "CURSE", "MAGIC" }, priority = 15 },
    { id = 118, class = "MAGE", names = { "Polymorph" }, types = { "CHARMED" }, priority = 10 },
    { id = 4987, class = "PALADIN", names = { "Cleanse" }, types = { "MAGIC", "DISEASE", "POISON" }, priority = 30 },
    { id = 1152, class = "PALADIN", names = { "Purify" }, types = { "DISEASE", "POISON" }, priority = 10 },
    { id = 527, class = "PRIEST", names = { "Dispel Magic" }, types = { "MAGIC", "ENEMYMAGIC" }, priority = 10 },
    { id = 988, class = "PRIEST", names = { "Dispel Magic" }, types = { "MAGIC", "ENEMYMAGIC" }, priority = 20 },
    { id = 552, class = "PRIEST", names = { "Abolish Disease" }, types = { "DISEASE" }, priority = 20 },
    { id = 528, class = "PRIEST", names = { "Cure Disease" }, types = { "DISEASE" }, priority = 10 },
    { id = 370, class = "SHAMAN", names = { "Purge" }, types = { "ENEMYMAGIC" }, priority = 10 },
    { id = 526, class = "SHAMAN", names = { "Cure Poison" }, types = { "POISON" }, priority = 5 },
    { id = 2870, class = "SHAMAN", names = { "Cure Disease" }, types = { "DISEASE" }, priority = 5 },
    { id = 5782, class = "WARLOCK", names = { "Fear" }, types = { "CHARMED" }, priority = 10 },
    { id = 19505, class = "WARLOCK", names = { "Devour Magic" }, types = { "MAGIC", "ENEMYMAGIC" }, priority = 10, pet = true },
    { id = 7744, names = { "Will of the Forsaken" }, types = { "CHARMED" }, priority = 10 },
}

-- Decursive-style type-to-click mapping. Modifier clicks let one tiny tile
-- expose separate secure actions while keeping each cure type deterministic.
local CURE_TYPES = { "MAGIC", "CURSE", "POISON", "DISEASE", "BLEED", "ENEMYMAGIC", "CHARMED" }
local ACTION_CHOICES = {
    { id = "LEFT",         label = "Left click",         button = "1", modifier = "" },
    { id = "RIGHT",        label = "Right click",        button = "2", modifier = "" },
    { id = "MIDDLE",       label = "Middle click",       button = "3", modifier = "" },
    { id = "SHIFT_LEFT",   label = "Shift + left click",  button = "1", modifier = "shift-" },
    { id = "SHIFT_RIGHT",  label = "Shift + right click", button = "2", modifier = "shift-" },
    { id = "SHIFT_MIDDLE", label = "Shift + middle click",button = "3", modifier = "shift-" },
    { id = "CTRL_LEFT",    label = "Ctrl + left click",   button = "1", modifier = "ctrl-" },
    { id = "CTRL_RIGHT",   label = "Ctrl + right click",  button = "2", modifier = "ctrl-" },
    { id = "CTRL_MIDDLE",  label = "Ctrl + middle click", button = "3", modifier = "ctrl-" },
    { id = "ALT_LEFT",     label = "Alt + left click",    button = "1", modifier = "alt-" },
    { id = "ALT_RIGHT",    label = "Alt + right click",   button = "2", modifier = "alt-" },
    { id = "ALT_MIDDLE",   label = "Alt + middle click",  button = "3", modifier = "alt-" },
}
local DEFAULT_DISPEL_KEYS = {
    MAGIC = "LEFT", CURSE = "RIGHT", POISON = "MIDDLE",
    DISEASE = "SHIFT_LEFT", BLEED = "SHIFT_RIGHT",
    ENEMYMAGIC = "CTRL_LEFT", CHARMED = "CTRL_RIGHT",
}
local DEFAULT_LEFT_PRIORITY = { "MAGIC", "DISEASE", "POISON", "CURSE", "BLEED" }
local CURSE_AURA_IDS = DecursiveForeverCurseAuraIDs or {}
DecursiveForeverCurseAuraIDs = nil
local BRIGHT_DISPEL_COLOR = CreateColor and CreateColor(1, 1, 1) or { r = 1, g = 1, b = 1 }
local BRIGHT_DISPEL_COLOR_MAP = {
    Magic = BRIGHT_DISPEL_COLOR,
    Curse = BRIGHT_DISPEL_COLOR,
    Disease = BRIGHT_DISPEL_COLOR,
    Poison = BRIGHT_DISPEL_COLOR,
    Bleed = BRIGHT_DISPEL_COLOR,
    Enrage = BRIGHT_DISPEL_COLOR,
}

local function GetTypeBindings()
    local bindings = {}
    for _, cureType in ipairs(CURE_TYPES) do
        local id = (DecursiveForeverDB.dispelKeys or {})[cureType] or DEFAULT_DISPEL_KEYS[cureType]
        local choice
        for _, item in ipairs(ACTION_CHOICES) do
            if item.id == id then choice = item; break end
        end
        choice = choice or ACTION_CHOICES[1]
        bindings[#bindings + 1] = {
            cureType = cureType, button = choice.button, modifier = choice.modifier,
            choiceID = choice.id, label = choice.label,
        }
    end
    return bindings
end

local function Print(message)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffDecursive Forever:|r " .. message)
end

local function SavePosition(frame)
    local point, _, _, x, y = frame:GetPoint(1)
    DecursiveForeverDB.point = point or "TOPRIGHT"
    DecursiveForeverDB.x = x or -260
    DecursiveForeverDB.y = y or -150
end

local function ScanPlayerSpellbook()
    local book = { byID = {}, byName = {}, count = 0, relevant = {} }
    if not C_SpellBook or not C_SpellBook.GetNumSpellBookSkillLines
        or not C_SpellBook.GetSpellBookSkillLineInfo or not C_SpellBook.GetSpellBookItemInfo then
        return book
    end

    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    for lineIndex = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local line = C_SpellBook.GetSpellBookSkillLineInfo(lineIndex)
        if line and not line.shouldHide and not (line.offSpecID and line.offSpecID ~= 0) then
            local first = (line.itemIndexOffset or 0) + 1
            local last = (line.itemIndexOffset or 0) + (line.numSpellBookItems or 0)
            for itemIndex = first, last do
                local item = C_SpellBook.GetSpellBookItemInfo(itemIndex, bank)
                if item and (not spellType or item.itemType == spellType) and not item.isPassive then
                    local id = item.spellID or item.actionID
                    local name = item.name
                    if id and name then
                        local entry = { id = id, name = name }
                        book.byID[id] = entry
                        book.byName[name:lower()] = entry
                        book.count = book.count + 1
                        local lowered = name:lower()
                        if lowered:find("purif", 1, true) or lowered:find("cleanse", 1, true)
                            or lowered:find("cure", 1, true) or lowered:find("corruption", 1, true)
                            or lowered:find("abolish", 1, true) or lowered:find("curse", 1, true)
                            or lowered:find("detox", 1, true) or lowered:find("dispel", 1, true)
                            or lowered:find("purge", 1, true) or lowered:find("polymorph", 1, true)
                            or lowered:find("fear", 1, true) or lowered:find("devour", 1, true)
                            or lowered:find("expunge", 1, true) or lowered:find("naturalize", 1, true)
                            or lowered:find("cauterizing", 1, true) then
                            book.relevant[#book.relevant + 1] = name .. " (" .. id .. ")"
                        end
                    end
                end
            end
        end
    end
    return book
end

local HasKnownSpell
local function FindKnownSpell(candidate, book)
    local found = not candidate.pet and book.byID[candidate.id]
    if found then
        found.isPet = candidate.pet or false
        return found
    end

    if HasKnownSpell(candidate.id, book, candidate.pet) then
        local spellInfo = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(candidate.id)
        local name = spellInfo and spellInfo.name or (candidate.names and candidate.names[1])
        if name then return { id = candidate.id, name = name, isPet = candidate.pet or false } end
    end

    local spellInfo = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(candidate.id)
    if spellInfo and spellInfo.name then
        found = book.byName[spellInfo.name:lower()]
        if found then
            found.isPet = candidate.pet or false
            return found
        end
    end
    for _, name in ipairs(candidate.names or {}) do
        found = book.byName[name:lower()]
        if found then
            found.isPet = candidate.pet or false
            return found
        end
    end
end

HasKnownSpell = function(spellID, book, isPet)
    if not isPet and book.byID[spellID] then return true end
    if not C_SpellBook then return false end
    local banks = Enum and Enum.SpellBookSpellBank
    local bank
    if isPet then
        bank = banks and banks.Pet
        if not bank or not UnitExists("pet") or UnitIsDead("pet") then return false end
    else
        bank = banks and banks.Player or 0
    end
    if C_SpellBook.IsSpellInSpellBook then
        return C_SpellBook.IsSpellInSpellBook(spellID, bank, true) or false
    end
    return C_SpellBook.FindSpellBookSlotForSpell
        and C_SpellBook.FindSpellBookSlotForSpell(spellID, bank) ~= nil or false
end

local function GetCurrentSpec()
    local getSpec = GetSpecialization or (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization)
    local specIndex = getSpec and getSpec()
    if not specIndex then return nil end
    local getInfo = GetSpecializationInfo or (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo)
    if not getInfo then return nil end
    local _, name = getInfo(specIndex)
    return name
end

local function DetectCureSpells()
    if InCombatLockdown() then return false end

    local _, class = UnitClass("player")
    local book = ScanPlayerSpellbook()
    -- A zero-entry book during login means the client has not populated the
    -- spellbook API yet. Do not replace a previous valid scan with empty data.
    if book.count == 0 then return false end
    local selected = {}
    local found = {}
    local foundIDs = {}
    local foundNames = {}

    for _, candidate in ipairs(CANDIDATES) do
        if not candidate.class or candidate.class == class then
            local known = FindKnownSpell(candidate, book)
            if known then
                local spell = {
                    id = known.id, name = known.name, priority = candidate.priority,
                    isPet = known.isPet or candidate.pet or false,
                }
                local normalizedName = known.name:lower()
                if not foundIDs[known.id] and not foundNames[normalizedName] then
                    foundIDs[known.id] = true
                    foundNames[normalizedName] = true
                    found[#found + 1] = spell
                end
                for _, cureType in ipairs(candidate.types) do
                    local current = selected[cureType]
                    if not current or candidate.priority > current.priority then
                        selected[cureType] = spell
                    end
                end
            end
        end
    end

    knownSpellsByType = selected
    if RefreshAuraSoundRegistrations then RefreshAuraSoundRegistrations() end
    return true, class, GetCurrentSpec(), found, book.count, book.relevant
end

local function GetSpellForType(cureType)
    local override = DecursiveForeverDB.spellOverrides and DecursiveForeverDB.spellOverrides[cureType]
    if override and override ~= "" then return { name = override } end
    return knownSpellsByType[cureType]
end

local auraSoundHandles = {}
local validCurseAuraIDs
local auraSoundRetryScheduled = false
local ALERT_SOUND_FILE = "Interface\\AddOns\\DecursiveForever\\Sounds\\AfflictionAlert.ogg"

local function ScheduleAuraSoundRetry()
    if auraSoundRetryScheduled or not C_Timer or not C_Timer.After then return end
    auraSoundRetryScheduled = true
    C_Timer.After(5, function()
        auraSoundRetryScheduled = false
        if DecursiveForeverDB and DecursiveForeverDB.soundAlerts then
            RefreshAuraSoundRegistrations()
        end
    end)
end

local function AreAuraDetailsRestricted()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret
        and C_Secrets.ShouldAurasBeSecret() or false
end

RefreshAuraSoundRegistrations = function()
    if not C_UnitAuras or not C_UnitAuras.AddAuraSound or not C_UnitAuras.RemoveAuraSound
        or not C_Spell or not C_Spell.DoesSpellExist then
        return false
    end
    if not DecursiveForeverDB.soundAlerts or not GetSpellForType("CURSE") then
        for key, handle in pairs(auraSoundHandles) do
            if pcall(C_UnitAuras.RemoveAuraSound, handle) then auraSoundHandles[key] = nil end
        end
        return true
    end
    if AreAuraDetailsRestricted() then
        ScheduleAuraSoundRetry()
        return false
    end

    if not validCurseAuraIDs or #validCurseAuraIDs == 0 then
        local ids = {}
        for _, spellID in ipairs(CURSE_AURA_IDS) do
            local ok, exists = pcall(C_Spell.DoesSpellExist, spellID)
            if ok and exists then ids[#ids + 1] = spellID end
        end
        if #ids == 0 then
            ScheduleAuraSoundRetry()
            return false
        end
        validCurseAuraIDs = ids
    end

    local desired = {}
    local registrationFailed = false
    local trigger = Enum and Enum.UnitAuraSoundTrigger and Enum.UnitAuraSoundTrigger.Added or 0
    for index = 1, activeUnitCount do
        local unit = rows[index] and rows[index].unit
        if unit then
            for _, spellID in ipairs(validCurseAuraIDs) do
                local key = unit .. ":" .. spellID
                desired[key] = true
                if not auraSoundHandles[key] then
                    local soundInfo = {
                        unitToken = unit,
                        spellID = spellID,
                        soundFileName = ALERT_SOUND_FILE,
                        outputChannel = "Master",
                        throttleSeconds = 3,
                    }
                    local ok, handle = pcall(C_UnitAuras.AddAuraSound, trigger, soundInfo)
                    if ok and handle then
                        auraSoundHandles[key] = handle
                    else
                        registrationFailed = true
                    end
                end
            end
        end
    end

    for key, handle in pairs(auraSoundHandles) do
        if not desired[key] then
            local ok = pcall(C_UnitAuras.RemoveAuraSound, handle)
            if ok then auraSoundHandles[key] = nil end
        end
    end
    if registrationFailed then ScheduleAuraSoundRetry() end
    return true
end

local function GetDefaultLeftSpell()
    for _, cureType in ipairs(DEFAULT_LEFT_PRIORITY) do
        local spell = GetSpellForType(cureType)
        if spell and spell.name then return spell, cureType end
    end
end

local function BuildTooltipCureRows()
    local clickPriority = {}
    for index, choice in ipairs(ACTION_CHOICES) do
        clickPriority[choice.id] = index
    end

    local curesByName = {}
    local cureRows = {}
    local function AddCure(spell, choiceID, label)
        if not spell or not spell.name then return end
        local priority = clickPriority[choiceID] or (#ACTION_CHOICES + 1)
        local row = curesByName[spell.name]
        if row then
            if priority < row.priority then
                row.priority = priority
                row.label = label
            end
            return
        end
        row = { name = spell.name, label = label, priority = priority }
        curesByName[spell.name] = row
        cureRows[#cureRows + 1] = row
    end

    local leftAssigned = false
    for _, binding in ipairs(GetTypeBindings()) do
        local spell = GetSpellForType(binding.cureType)
        if spell and spell.name then
            if binding.choiceID == "LEFT" then leftAssigned = true end
            AddCure(spell, binding.choiceID, binding.label or "Click")
        end
    end
    if not leftAssigned then
        AddCure(GetDefaultLeftSpell(), "LEFT", "Left click")
    end

    table.sort(cureRows, function(left, right)
        if left.priority == right.priority then return left.name < right.name end
        return left.priority < right.priority
    end)
    return cureRows
end

local function AddTooltipCureRows(tooltip)
    for _, row in ipairs(BuildTooltipCureRows()) do
        tooltip:AddLine(row.label .. ": " .. row.name, 1, 0.85, 0.2)
    end
end

-- Read only the dispel category, never the aura title. Keep the data scoped
-- to this hover so an expired aura or reassigned unit cannot leave stale text.
local DISPEL_FILTER = "HARMFUL|RAID_PLAYER_DISPELLABLE"
local function IsRestrictedValue(value)
    if canaccessvalue then return not canaccessvalue(value) end
    return issecretvalue and issecretvalue(value) or false
end

local function ReadTileDebuffType(tile)
    local unit = tile.unit or "player"
    if C_UnitAuras and C_UnitAuras.GetDebuffDataByIndex then
        local ok, value = pcall(function()
            local aura = C_UnitAuras.GetDebuffDataByIndex(unit, 1, DISPEL_FILTER)
            if IsRestrictedValue(aura) or not aura then return nil end
            return aura.dispelName
        end)
        if ok then
            if IsRestrictedValue(value) then return value end
            if type(value) == "string" and value ~= "" then
                return _G["DEBUFF_TYPE_" .. value:upper()] or value
            end
        end
    end
    -- The native aura tooltip has the category in the first line's right
    -- column. Request its data only; never create or show an aura tooltip.
    if C_TooltipInfo and C_TooltipInfo.GetUnitDebuff then
        local ok, value = pcall(function()
            local data = C_TooltipInfo.GetUnitDebuff(unit, 1, DISPEL_FILTER)
            return data and data.lines and data.lines[1] and data.lines[1].rightText
        end)
        if ok then
            if IsRestrictedValue(value) then return value end
            if type(value) == "string" and value ~= "" then
                for _, category in ipairs({"Magic", "Curse", "Disease", "Poison", "Bleed", "Enrage"}) do
                    if value == category or value == _G["DEBUFF_TYPE_" .. category:upper()] then return value end
                end
            end
        end
    end
    -- Blizzard owns this region; it may be inaccessible under restrictions.
    local ok, value = pcall(function()
        return tile.auraButton.decursiveDispelTypeText:GetText()
    end)
    if ok then
        if IsRestrictedValue(value) then return value end
        if type(value) == "string" and value ~= "" then return value end
    end
end

local function AddTileDebuffType(tooltip, tile)
    local value = ReadTileDebuffType(tile)
    if IsRestrictedValue(value) then
        -- Like Decursive, hand display-only text directly to the renderer.
        -- Never compare, concatenate, format or infer a secret category.
        pcall(tooltip.AddLine, tooltip, value, 1, 0.85, 0.2)
    elseif type(value) == "string" and value ~= "" then
        tooltip:AddLine(value, 1, 0.85, 0.2)
    end
end

-- One tooltip, with the native category rendered in place when aura data
-- is restricted. Never read or copy the native right-hand font string.
local tileTooltip = CreateFrame("GameTooltip", "DecursiveForeverTileTooltip", UIParent, "GameTooltipTemplate")
tileTooltip:SetClampedToScreen(true)
local function SetTileTooltip(tooltip, tile)
    local unit = tile.unit or "player"
    local name = UnitName(unit) or "Unit"
    tooltip:SetOwner(tile, "ANCHOR_RIGHT")
    tooltip:ClearLines()
    local value = ReadTileDebuffType(tile)
    if not IsRestrictedValue(value) and type(value) == "string" and value ~= "" then
        tooltip:SetText(name, 1, 1, 1)
        tooltip:AddLine(value, 1, 0.85, 0.2)
        AddTooltipCureRows(tooltip)
        tooltip:Show()
        return
    end
    local ok, rendered = pcall(function()
        tooltip:SetUnitDebuff(unit, 1, DISPEL_FILTER)
        local count = tooltip:NumLines()
        if count < 1 then return false end
        local prefix = tooltip:GetName()
        local left = _G[prefix .. "TextLeft1"]
        local right = _G[prefix .. "TextRight1"]
        if not left or not right then return false end
        -- Keep Blizzard's category on the right of the header. Replace all
        -- other native text without inspecting secret text or its visibility.
        left:SetText(name)
        left:SetTextColor(1, 1, 1)
        local rows = BuildTooltipCureRows()
        for i = 2, count do
            local l = _G[prefix .. "TextLeft" .. i]
            local r = _G[prefix .. "TextRight" .. i]
            local row = rows[i - 1]
            if l then
                l:SetText(row and (row.label .. ": " .. row.name) or "")
                l:SetTextColor(1, 0.85, 0.2)
                if row then l:Show() else l:Hide() end
            end
            if r then r:SetText(""); r:Hide() end
        end
        for i = count, #rows do
            local row = rows[i]
            tooltip:AddLine(row.label .. ": " .. row.name, 1, 0.85, 0.2)
        end
        return true
    end)
    if not ok or not rendered then
        -- A missing aura can reset tooltip ownership. Restore it only
        -- on this fallback, leaving the successful native category intact.
        tooltip:SetOwner(tile, "ANCHOR_RIGHT")
        tooltip:ClearLines()
        tooltip:SetText(name, 1, 1, 1)
        AddTileDebuffType(tooltip, tile)
        AddTooltipCureRows(tooltip)
    end
    tooltip:Show()
end

local function ConfigureTileActions(tile)
    tile.emptyClickActions = nil
    -- Secure button attributes may only be changed outside combat. Clear each
    -- binding first so spellbook/spec changes cannot leave stale actions.
    for _, binding in ipairs(GetTypeBindings()) do
        local prefix = binding.modifier
        tile:SetAttribute(prefix .. "type" .. binding.button, nil)
        tile:SetAttribute(prefix .. "spell" .. binding.button, nil)
        tile:SetAttribute(prefix .. "macrotext" .. binding.button, nil)
        local spell = GetSpellForType(binding.cureType)
        if spell and spell.name then
            if spell.isPet and tile.unit then
                tile:SetAttribute(prefix .. "type" .. binding.button, "macro")
                tile:SetAttribute(prefix .. "macrotext" .. binding.button,
                    "/cast [@" .. tile.unit .. ",help][@" .. tile.unit .. ",harm] " .. spell.name)
            else
                tile:SetAttribute(prefix .. "type" .. binding.button, "spell")
                tile:SetAttribute(prefix .. "spell" .. binding.button, spell.name)
            end
        end
    end

    -- Keep ordinary left-click useful when the character has no magic cure
    -- (for example, a low-level paladin who only knows Purify for disease and poison).
    if not tile:GetAttribute("type1") then
        local spell = GetDefaultLeftSpell()
        if spell then
            tile:SetAttribute("type1", "spell")
            tile:SetAttribute("spell1", spell.name)
        end
    end
end

local function ConfigureAllTileActions()
    if InCombatLockdown() then return false end
    for _, tile in ipairs(rows) do ConfigureTileActions(tile) end
    return true
end

ScheduleSpellbookRetry = function()
    if spellbookRetryScheduled or not C_Timer or not C_Timer.After then return end
    if spellbookRetryAttempts >= MAX_SPELLBOOK_RETRIES then
        if pendingSpellScanAnnouncement then
            Print("Spellbook data is not ready yet. It will retry after spell changes or combat; use /df rescan to retry manually.")
            pendingSpellScanAnnouncement = false
        end
        return
    end

    spellbookRetryScheduled = true
    C_Timer.After(1, function()
        spellbookRetryScheduled = false
        if not spellbookScanPending then return end
        spellbookRetryAttempts = spellbookRetryAttempts + 1
        RescanAndApplySpells(false, false)
    end)
end

RescanAndApplySpells = function(announce, resetRetries)
    if announce then pendingSpellScanAnnouncement = true end
    if resetRetries then spellbookRetryAttempts = 0 end
    local success, class, spec, found, scannedCount, relevantSpells = DetectCureSpells()
    if not success then
        spellbookScanPending = true
        ScheduleSpellbookRetry()
        return false
    end
    spellbookScanPending = false
    spellbookRetryAttempts = 0
    ConfigureAllTileActions()

    if pendingSpellScanAnnouncement then
        local details = {}
        for _, spell in ipairs(found or {}) do
            details[#details + 1] = spell.name
        end
        local className = class or "Unknown class"
        local specName = spec and (" / " .. spec) or ""
        if #details > 0 then
            Print("Detected " .. className .. specName .. "; supported spells: " .. table.concat(details, ", ") .. ".")
        else
            local matches = {}
            for i = 1, math.min(5, #(relevantSpells or {})) do matches[i] = relevantSpells[i] end
            local suffix = #matches > 0 and (" Found related entries: " .. table.concat(matches, ", ") .. ".") or ""
            Print("Detected " .. className .. specName .. "; no supported spells found in spellbook scan (" .. (scannedCount or 0) .. " spells checked)." .. suffix)
        end
        pendingSpellScanAnnouncement = false
    end
    return true
end

local function CreateAuraButton(button, tile)
    button:SetSize(16, 16)
    -- The secure parent tile is the sole mouse/tooltip owner.
    button:EnableMouse(false)
    if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
    if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
    tile.auraButton = button
    button.tile = tile

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(button)
    button:SetIcon(icon)

    -- Let Blizzard render the dispel-type border as part of the protected aura
    -- button. Its native visibility tracking also brightens the parent tile;
    -- no Lua script is attached to the secret-protected aura button. The
    -- registered regions must be owned by this aura button, so the highlight
    -- is a button texture anchored to the parent tile.
    if button.AddDispelTypeTexture and Enum and Enum.CustomAuraButtonDispelTypeTextureStyle then
        if tile then
            local tileHighlight = button:CreateTexture(nil, "BACKGROUND", nil, 1)
            tileHighlight:SetPoint("TOPLEFT", tile, "TOPLEFT", 2, -2)
            tileHighlight:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -2, 2)
            tileHighlight:SetTexture("Interface\\Buttons\\WHITE8X8")
            tileHighlight:SetAlpha(0.48)
            local style = Enum.CustomAuraButtonDispelTypeTextureStyle
            if style.PreserveAsset then
                button:AddDispelTypeTexture(tileHighlight, {
                    showWhenHarmful = true,
                    showWhenHelpful = false,
                    style = style.PreserveAsset,
                    customDispelColorMap = BRIGHT_DISPEL_COLOR_MAP,
                })
            end
        end

        local dispelBorder = button:CreateTexture(nil, "OVERLAY")
        dispelBorder:SetAllPoints(button)
        button:AddDispelTypeTexture(dispelBorder, {
            showWhenHarmful = true,
            showWhenHelpful = false,
            style = Enum.CustomAuraButtonDispelTypeTextureStyle.BorderWithIcon,
        })
    end

    local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cooldown:SetAllPoints(button)
    button:SetDurationCooldown(cooldown)
    if cooldown.SetHideCountdownNumbers then
        cooldown:SetHideCountdownNumbers(true)
    end
    -- Some Forever builds do not implement SetHideCountdownNumbers. Their
    -- CooldownFrameTemplate still contains a text region, so hide any text
    -- regions owned by this cooldown and its child frames as a fallback.
    local function HideCountdownText(frame)
        if frame.GetRegions then
            for _, region in ipairs({ frame:GetRegions() }) do
                if region and region.IsObjectType and region:IsObjectType("FontString") then
                    region:SetText("")
                    region:SetAlpha(0)
                    region:Hide()
                end
            end
        end
        if frame.GetChildren then
            for _, child in ipairs({ frame:GetChildren() }) do
                HideCountdownText(child)
            end
        end
    end
    HideCountdownText(cooldown)

    local dispelType = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dispelType:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    button.decursiveDispelTypeText = dispelType
    button:SetDispelTypeText(dispelType, {
        showWhenHarmful = true,
        showWhenHelpful = false,
    })

end

-- Only suppress an action when the client positively confirms an empty
-- dispellable-aura slot. Never inspect secret values or mutate protected
-- attributes in combat. Unknown aura state must leave cures available.
local function ConfirmNothingToDispel(tile)
    if not tile.unit or not C_UnitAuras or not C_UnitAuras.GetDebuffDataByIndex then return false end
    local ok, empty = pcall(function()
        if AreAuraDetailsRestricted() then return false end
        local aura = C_UnitAuras.GetDebuffDataByIndex(tile.unit, 1, DISPEL_FILTER)
        if IsRestrictedValue(aura) then return false end
        return aura == nil
    end)
    return ok and empty == true
end

local function SuppressEmptyTileClick(tile)
    if InCombatLockdown() or not ConfirmNothingToDispel(tile) then return end
    local saved = {}
    for _, choice in ipairs(ACTION_CHOICES) do
        local key = choice.modifier .. "type" .. choice.button
        local action = tile:GetAttribute(key)
        if action then
            saved[key] = action
            tile:SetAttribute(key, nil)
        end
    end
    tile.emptyClickActions = saved
end

local function RestoreEmptyTileClick(tile)
    if not tile.emptyClickActions or InCombatLockdown() then return end
    for key, action in pairs(tile.emptyClickActions) do
        tile:SetAttribute(key, action)
    end
    tile.emptyClickActions = nil
end

local function CreateTile(index)
    local tile = CreateFrame("Button", nil, container, "SecureActionButtonTemplate,BackdropTemplate")
    local tileSize = DecursiveForeverDB.tileSize or TILE_SIZE
    tile:SetSize(tileSize, tileSize)
    tile:RegisterForClicks("AnyDown", "AnyUp")
    tile:SetAttribute("useOnKeyDown", false)
    tile:SetFrameStrata("MEDIUM")
    tile:SetClampedToScreen(true)
    tile:SetBackdrop({
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 7,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    tile:SetBackdropBorderColor(0.65, 0.65, 0.65, 0.9)

    local fill = tile:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", tile, "TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -2, 2)
    fill:SetColorTexture(0.12, 0.12, 0.12, 0.9)
    tile.fill = fill

    local aura = CreateFrame("AuraContainer", nil, tile, "CustomAuraContainerTemplate")
    aura:SetPoint("CENTER", tile, "CENTER")
    aura:SetSize(16, 16)
    aura:SetUnit("player")
    aura.tile = tile
    aura:AddAuraGroup("playerDispellable", "HARMFUL|RAID_PLAYER_DISPELLABLE", {
        maxFrameCount = 1,
        initializeFrame = function(button) CreateAuraButton(button, tile) end,
    })

    tile.auraContainer = aura
    tile.index = index
    tile:SetScript("PreClick", SuppressEmptyTileClick)
    tile:SetScript("PostClick", RestoreEmptyTileClick)
    tile:SetScript("OnEnter", function(self)
        SetTileTooltip(tileTooltip, self)
    end)
    tile:SetScript("OnLeave", function(self)
        tileTooltip:Hide()
    end)
    tile:SetScript("OnShow", function(self)
        if self.unit then
            self.auraContainer:SetUnit(self.unit)
        end
    end)

    return tile
end

local function UpdateTileLayout(activeCount)
    local tileSize = DecursiveForeverDB.tileSize or TILE_SIZE
    local perRow = math.max(1, math.min(20, DecursiveForeverDB.perRow or 10))
    local spacing = math.max(0, math.min(20, DecursiveForeverDB.spacing or GAP))
    if activeCount ~= nil then activeUnitCount = activeCount end
    local tileCount = math.max(0, math.min(#rows, activeUnitCount))
    for i, tile in ipairs(rows) do
        if i > tileCount then
            tile:ClearAllPoints()
        else
        tile:ClearAllPoints()
        local col = (i - 1) % perRow
        local row = math.floor((i - 1) / perRow)
        if DecursiveForeverDB.growUp then
            tile:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", col * (tileSize + spacing), row * (tileSize + spacing))
        else
            tile:SetPoint("TOPLEFT", container, "TOPLEFT", col * (tileSize + spacing), -row * (tileSize + spacing))
        end
        end
    end

    local gridWidth = math.min(perRow, tileCount) * tileSize + math.max(0, math.min(perRow, tileCount) - 1) * spacing
    local gridHeight = math.ceil(tileCount / perRow) * tileSize + math.max(0, math.ceil(tileCount / perRow) - 1) * spacing
    container:SetSize(math.max(1, gridWidth), math.max(1, gridHeight))
end

local function Trim(text)
    return (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function ParseUnitRules(value)
    local rules = {}
    for token in tostring(value or ""):gmatch("[^,\n]+") do
        token = Trim(token):lower()
        if token ~= "" then rules[#rules + 1] = token end
    end
    return rules
end

local function UnitNameKeys(unit)
    local keys = {}
    local name, realm = UnitName(unit)
    if name and name ~= "" then
        keys[name:lower()] = true
        if realm and realm ~= "" then
            keys[(name .. " " .. realm):lower()] = true
            keys[(name .. "-" .. realm):lower()] = true
        end
    end
    if UnitFullName then
        local fullName, fullRealm = UnitFullName(unit)
        if fullName and fullName ~= "" then
            keys[fullName:lower()] = true
            if fullRealm and fullRealm ~= "" then
                keys[(fullName .. " " .. fullRealm):lower()] = true
                keys[(fullName .. "-" .. fullRealm):lower()] = true
            end
        end
    end
    return keys, name
end

local function UnitMatchesRule(record, rule)
    local kind, value = rule:match("^([%a]+)%s*:%s*(.-)$")
    if kind == "class" then
        return record.class and record.class:lower() == value
    elseif kind == "group" then
        return record.group and tostring(record.group) == value
    elseif kind == "role" then
        return record.role and record.role:lower() == value
    end
    return record.nameKeys[rule] or false
end

local function GetUnitGroup(unit, raidIndex)
    if raidIndex and GetRaidRosterInfo then
        local _, _, subgroup = GetRaidRosterInfo(raidIndex)
        return subgroup
    end
    return IsInGroup() and 1 or nil
end

local function UpdateUnits()
    if not initialized or InCombatLockdown() then return end

    local members = {}
    local seen = {}
    local sequence = 0
    local skipRules = ParseUnitRules(DecursiveForeverDB.skipList)
    local priorityRules = ParseUnitRules(DecursiveForeverDB.priorityList)
    local function AddUnit(unit, group, isPet, isFocus)
        if not unit or not UnitExists(unit) then return end
        local guid = UnitGUID(unit)
        local key = guid or unit
        if seen[key] then return end
        local nameKeys, displayName = UnitNameKeys(unit)
        if not displayName then return end
        local _, class = UnitClass(unit)
        sequence = sequence + 1
        local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) or "NONE"
        local record = {
            unit = unit, guid = guid, name = displayName, nameKeys = nameKeys,
            class = class, group = group, role = role, isPet = isPet or false,
            isFocus = isFocus or false, sequence = sequence,
        }
        for _, rule in ipairs(skipRules) do
            if UnitMatchesRule(record, rule) then
                seen[key] = true
                return
            end
        end
        seen[key] = true
        record.priority = math.huge
        for index, rule in ipairs(priorityRules) do
            if UnitMatchesRule(record, rule) then
                record.priority = index
                break
            end
        end
        members[#members + 1] = record
    end

    AddUnit("player", IsInGroup() and 1 or nil, false, false)
    local raid = IsInRaid()
    local memberCount = IsInGroup() and math.min(GetNumGroupMembers(), 40) or 1
    if raid then
        for index = 1, memberCount do
            local unit = "raid" .. index
            AddUnit(unit, GetUnitGroup(unit, index), false, false)
        end
    else
        for index = 1, memberCount - 1 do
            local unit = "party" .. index
            AddUnit(unit, 1, false, false)
        end
    end

    if DecursiveForeverDB.includePets then
        AddUnit("pet", IsInGroup() and 1 or nil, true, false)
        if raid then
            for index = 1, memberCount do
                local unit = "raidpet" .. index
                AddUnit(unit, GetUnitGroup("raid" .. index, index), true, false)
            end
        else
            for index = 1, memberCount - 1 do
                AddUnit("partypet" .. index, 1, true, false)
            end
        end
    end

    if DecursiveForeverDB.includeFocus and UnitExists("focus") and UnitIsFriend("player", "focus") then
        AddUnit("focus", nil, false, true)
    end

    table.sort(members, function(a, b)
        if a.unit == "player" then return b.unit ~= "player" end
        if b.unit == "player" then return false end
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.sequence < b.sequence
    end)

    for index, tile in ipairs(rows) do
        local record = members[index]
        if record then
            tile.unit = record.unit
            tile:SetAttribute("unit", record.unit)
            ConfigureTileActions(tile)
            tile.auraContainer:SetUnit(record.unit)

            local color = record.class and RAID_CLASS_COLORS[record.class]
            if color then
                tile.classColor = { r = color.r, g = color.g, b = color.b }
            else
                tile.classColor = nil
            end
            if tile.classColor then
                tile.fill:SetColorTexture(tile.classColor.r * 0.24, tile.classColor.g * 0.24, tile.classColor.b * 0.24, 0.95)
                tile:SetBackdropBorderColor(tile.classColor.r, tile.classColor.g, tile.classColor.b, 1)
            else
                tile:SetBackdropBorderColor(0.65, 0.65, 0.65, 0.9)
                tile.fill:SetColorTexture(0.12, 0.12, 0.12, 0.9)
            end
            tile:Show()
        else
            tile.unit = nil
            tile:SetAttribute("unit", nil)
            tile:Hide()
        end
    end
    UpdateTileLayout(#members)
    if RefreshAuraSoundRegistrations then RefreshAuraSoundRegistrations() end
end

local function CreateFrames()
    container = CreateFrame("Frame", "DecursiveForeverMUFs", UIParent)
    container:SetSize(1, 1)
    container:SetScale(DecursiveForeverDB.scale)
    container:SetFrameStrata("MEDIUM")
    container:SetClampedToScreen(true)

    -- The small grip stays separate from the 20px secure unit buttons.
    grip = CreateFrame("Button", nil, container, "BackdropTemplate")
    grip:SetSize(8, DecursiveForeverDB.tileSize or TILE_SIZE)
    -- Anchor to the first tile, not the container's vertical center. The
    -- container reserves room for all 40 buttons, so a center anchor makes
    -- the grip look detached from the only visible tile in small groups.
    grip:SetBackdrop({
        bgFile = "Interface/Tooltips/UI-Tooltip-Background",
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        edgeSize = 7,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    grip:SetBackdropColor(0.05, 0.05, 0.05, 0.65)
    grip:SetBackdropBorderColor(0.55, 0.45, 0.25, 0.8)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function()
        if not DecursiveForeverDB.locked and not InCombatLockdown() then
            container:StartMoving()
        end
    end)
    grip:SetScript("OnDragStop", function()
        container:StopMovingOrSizing()
        SavePosition(container)
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Decursive micro-frame position")
        GameTooltip:AddLine("Drag to move. /df lock to lock.", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, MAX_UNITS do
        rows[i] = CreateTile(i)
    end
    grip:SetPoint("RIGHT", rows[1], "LEFT", 0, 0)
    UpdateTileLayout()

    container:ClearAllPoints()
    container:SetPoint(DecursiveForeverDB.point, UIParent, DecursiveForeverDB.point, DecursiveForeverDB.x, DecursiveForeverDB.y)
    container:SetMovable(true)
    container:SetAlpha(DecursiveForeverDB.alpha or 1)
    container:SetShown(DecursiveForeverDB.shown)
    UpdateUnits()
end

local optionsPanel
local function OpenOptions()
    if Settings and Settings.OpenToCategory and optionsPanel and optionsPanel.category then
        Settings.OpenToCategory(optionsPanel.category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory and optionsPanel then
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
        InterfaceOptionsFrame_OpenToCategory(optionsPanel)
    end
end

local function RefreshKeyDropdowns()
    if not optionsPanel or not optionsPanel.keyMenus then return end
    for cureType, menu in pairs(optionsPanel.keyMenus) do
        local id = (DecursiveForeverDB.dispelKeys or {})[cureType] or DEFAULT_DISPEL_KEYS[cureType]
        local label = "Left click"
        for _, choice in ipairs(ACTION_CHOICES) do
            if choice.id == id then label = choice.label; break end
        end
        -- Some Forever builds omit the legacy selected-value helper. Keep the
        -- selected value on the menu and update its visible label directly.
        menu.selectedValue = id
        if UIDropDownMenu_SetText then
            UIDropDownMenu_SetText(menu, label)
        elseif menu.Text then
            menu.Text:SetText(label)
        end
    end
end

local function RefreshUnitControls()
    if not optionsPanel or not optionsPanel.unitControls then return end
    local controls = optionsPanel.unitControls
    controls.pets:SetChecked(DecursiveForeverDB.includePets)
    controls.focus:SetChecked(DecursiveForeverDB.includeFocus)
    controls.priority:SetText(DecursiveForeverDB.priorityList or "")
    controls.skip:SetText(DecursiveForeverDB.skipList or "")
end

local function RefreshSoundControl()
    if optionsPanel and optionsPanel.soundControl then
        optionsPanel.soundControl:SetChecked(DecursiveForeverDB.soundAlerts)
    end
end

local function SetUnitToggle(key, value, checkbox)
    if InCombatLockdown() then
        Print("Unit display settings can only be changed out of combat.")
        checkbox:SetChecked(DecursiveForeverDB[key])
        return
    end
    DecursiveForeverDB[key] = value and true or false
    UpdateUnits()
end

local function SetSoundAlerts(value, checkbox)
    if InCombatLockdown() then
        Print("Sound alert settings can only be changed out of combat.")
        checkbox:SetChecked(DecursiveForeverDB.soundAlerts)
        return
    end
    DecursiveForeverDB.soundAlerts = value and true or false
    if RefreshAuraSoundRegistrations then RefreshAuraSoundRegistrations() end
end

local function ApplyUnitRules()
    if InCombatLockdown() then
        Print("Unit priority and skip lists can only be changed out of combat.")
        RefreshUnitControls()
        return
    end
    local controls = optionsPanel.unitControls
    DecursiveForeverDB.priorityList = Trim(controls.priority:GetText())
    DecursiveForeverDB.skipList = Trim(controls.skip:GetText())
    UpdateUnits()
    Print("Unit priority and skip lists updated.")
end

local function RefreshTileSizeControl()
    if not optionsPanel or not optionsPanel.tileSizeSlider then return end
    local size = DecursiveForeverDB.tileSize or TILE_SIZE
    optionsPanel.tileSizeSlider:SetValue(size)
    optionsPanel.tileSizeText:SetText("Tile size: " .. size .. " px (16–40)")
end

local function ApplyTileSize(value)
    local size = math.max(16, math.min(40, math.floor((value + 1) / 2) * 2))
    if InCombatLockdown() then
        Print("Tile size can only be changed out of combat.")
        RefreshTileSizeControl()
        return
    end
    DecursiveForeverDB.tileSize = size
    for _, tile in ipairs(rows) do
        tile:SetSize(size, size)
    end
    if grip then grip:SetSize(8, size) end
    UpdateTileLayout()
    RefreshTileSizeControl()
end

local function SetDispelKey(cureType, choiceID)
    if InCombatLockdown() then
        Print("Dispel click settings can only be changed out of combat.")
        RefreshKeyDropdowns()
        return
    end
    DecursiveForeverDB.dispelKeys[cureType] = choiceID
    ConfigureAllTileActions()
    RefreshKeyDropdowns()
end

local function CreateOptionsPanel()
    if optionsPanel then return end
    optionsPanel = CreateFrame("Frame", "DecursiveForeverOptionsPanel", UIParent)
    optionsPanel.name = "Decursive Forever"
    optionsPanel.keyMenus = {}
    optionsPanel.unitControls = {}
    optionsPanel:SetSize(640, 620)
    local scrollFrame = CreateFrame("ScrollFrame", "DecursiveForeverOptionsScrollFrame", optionsPanel, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", optionsPanel, "TOPLEFT", 8, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", optionsPanel, "BOTTOMRIGHT", -28, 8)
    scrollFrame:EnableMouseWheel(true)
    local panelContent = CreateFrame("Frame", nil, scrollFrame)
    panelContent:SetSize(610, 1040)
    scrollFrame:SetScrollChild(panelContent)
    local function ScrollOptions(_, delta)
        local maximum = scrollFrame:GetVerticalScrollRange()
        local position = scrollFrame:GetVerticalScroll() - delta * 40
        scrollFrame:SetVerticalScroll(math.max(0, math.min(maximum, position)))
    end
    scrollFrame:SetScript("OnMouseWheel", ScrollOptions)
    panelContent:EnableMouseWheel(true)
    panelContent:SetScript("OnMouseWheel", ScrollOptions)

    local title = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Decursive Forever")
    local subtitle = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetText("Choose the click combination used for each dispel type. Changes apply immediately out of combat.")

    local header = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -22)
    header:SetText("Dispel type")
    local keyHeader = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    keyHeader:SetPoint("LEFT", header, "LEFT", 220, 0)
    keyHeader:SetText("Click combination")

    for index, cureType in ipairs(CURE_TYPES) do
        local label = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -10 - (index - 1) * 38)
        label:SetText(cureType)

        local menu = CreateFrame("Frame", "DecursiveForeverKeyMenu" .. cureType, panelContent, "UIDropDownMenuTemplate")
        menu:SetPoint("LEFT", label, "LEFT", 188, -2)
        UIDropDownMenu_SetWidth(menu, 180)
        UIDropDownMenu_Initialize(menu, function(self, level)
            for _, choice in ipairs(ACTION_CHOICES) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = choice.label
                info.value = choice.id
                info.checked = ((DecursiveForeverDB.dispelKeys or {})[cureType] or DEFAULT_DISPEL_KEYS[cureType]) == choice.id
                for _, otherType in ipairs(CURE_TYPES) do
                    if otherType ~= cureType
                        and ((DecursiveForeverDB.dispelKeys or {})[otherType] or DEFAULT_DISPEL_KEYS[otherType]) == choice.id then
                        info.disabled = true
                        break
                    end
                end
                info.func = function() SetDispelKey(cureType, choice.id) end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        optionsPanel.keyMenus[cureType] = menu
    end

    local reset = CreateFrame("Button", nil, panelContent, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -10 - #CURE_TYPES * 38)
    reset:SetText("Reset click settings")
    reset:SetScript("OnClick", function()
        if InCombatLockdown() then
            Print("Dispel click settings can only be reset out of combat.")
            return
        end
        DecursiveForeverDB.dispelKeys = {}
        ConfigureAllTileActions()
        RefreshKeyDropdowns()
    end)

    local note = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -12)
    note:SetText("Left click remains the primary known cure when no cure type is assigned to left click.")

    local tileSizeText = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    tileSizeText:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -16)
    optionsPanel.tileSizeText = tileSizeText
    local tileSizeSlider = CreateFrame("Slider", "DecursiveForeverTileSizeSlider", panelContent, "OptionsSliderTemplate")
    tileSizeSlider:SetSize(240, 16)
    tileSizeSlider:SetPoint("TOPLEFT", tileSizeText, "BOTTOMLEFT", 0, -12)
    tileSizeSlider:SetMinMaxValues(16, 40)
    tileSizeSlider:SetValueStep(2)
    if tileSizeSlider.SetObeyStepOnDrag then tileSizeSlider:SetObeyStepOnDrag(true) end
    optionsPanel.tileSizeSlider = tileSizeSlider
    local tileSizeCombatWarning = false
    tileSizeSlider:SetScript("OnValueChanged", function(_, value)
        if InCombatLockdown() then
            if not tileSizeCombatWarning then
                Print("Tile size can only be changed out of combat.")
                tileSizeCombatWarning = true
            end
            RefreshTileSizeControl()
            return
        end
        tileSizeCombatWarning = false
        tileSizeText:SetText("Tile size: " .. math.floor((value + 1) / 2) * 2 .. " px (16–40)")
        ApplyTileSize(value)
    end)

    local soundControl = CreateFrame("CheckButton", "DecursiveForeverSoundAlerts", panelContent, "InterfaceOptionsCheckButtonTemplate")
    soundControl:SetPoint("TOPLEFT", tileSizeSlider, "BOTTOMLEFT", -4, -28)
    soundControl.Text:SetText("Play a sound when a known curse needs dispelling")
    soundControl:SetScript("OnClick", function(self) SetSoundAlerts(self:GetChecked(), self) end)
    optionsPanel.soundControl = soundControl
    local soundNote = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    soundNote:SetPoint("TOPLEFT", soundControl, "BOTTOMLEFT", 4, -2)
    soundNote:SetWidth(560)
    soundNote:SetJustifyH("LEFT")
    soundNote:SetText("Uses Decursive's known Forever curse list. Sound registration refreshes when aura data is available.")

    local unitsHeader = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    unitsHeader:SetPoint("TOPLEFT", soundNote, "BOTTOMLEFT", 0, -20)
    unitsHeader:SetText("Unit controls")
    local unitsHelp = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitsHelp:SetPoint("TOPLEFT", unitsHeader, "BOTTOMLEFT", 0, -6)
    unitsHelp:SetText("Choose extra units and prioritize or skip by name, class, group, or role.")

    local pets = CreateFrame("CheckButton", "DecursiveForeverIncludePets", panelContent, "InterfaceOptionsCheckButtonTemplate")
    pets:SetPoint("TOPLEFT", unitsHelp, "BOTTOMLEFT", -4, -10)
    pets.Text:SetText("Include friendly pets")
    pets:SetScript("OnClick", function(self) SetUnitToggle("includePets", self:GetChecked(), self) end)
    optionsPanel.unitControls.pets = pets

    local focus = CreateFrame("CheckButton", "DecursiveForeverIncludeFocus", panelContent, "InterfaceOptionsCheckButtonTemplate")
    focus:SetPoint("LEFT", pets, "RIGHT", 180, 0)
    focus.Text:SetText("Include friendly focus")
    focus:SetScript("OnClick", function(self) SetUnitToggle("includeFocus", self:GetChecked(), self) end)
    optionsPanel.unitControls.focus = focus

    local function AddRuleField(name, labelText, anchor, controlKey)
        local label = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -12)
        label:SetText(labelText)
        local edit = CreateFrame("EditBox", "DecursiveForever" .. name .. "Rules", panelContent, "InputBoxTemplate")
        edit:SetAutoFocus(false)
        edit:SetSize(460, 28)
        edit:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
        edit:SetMaxLetters(500)
        edit:SetScript("OnEnterPressed", function(self)
            ApplyUnitRules()
            self:ClearFocus()
        end)
        optionsPanel.unitControls[controlKey] = edit
        return edit
    end

    local priority = AddRuleField("Priority", "Prioritize first (comma-separated)", focus, "priority")
    local skip = AddRuleField("Skip", "Skip these units (comma-separated)", priority, "skip")
    local rulesHelp = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rulesHelp:SetPoint("TOPLEFT", skip, "BOTTOMLEFT", 0, -6)
    rulesHelp:SetWidth(580)
    rulesHelp:SetJustifyH("LEFT")
    rulesHelp:SetText("Examples: Alex, Alex-Realm, class:PRIEST, group:2, role:TANK. Separate entries with commas.")

    local applyRules = CreateFrame("Button", nil, panelContent, "UIPanelButtonTemplate")
    applyRules:SetSize(130, 24)
    applyRules:SetPoint("TOPLEFT", rulesHelp, "BOTTOMLEFT", 0, -10)
    applyRules:SetText("Apply unit lists")
    applyRules:SetScript("OnClick", ApplyUnitRules)

    local unitNote = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitNote:SetPoint("LEFT", applyRules, "RIGHT", 12, 0)
    unitNote:SetText("Unit changes apply out of combat.")

    optionsPanel:SetScript("OnShow", function()
        RefreshKeyDropdowns()
        RefreshUnitControls()
        RefreshTileSizeControl()
        RefreshSoundControl()
    end)

    local categoryRegistered = false
    if Settings and type(Settings.RegisterCanvasLayoutCategory) == "function"
        and type(Settings.RegisterAddOnCategory) == "function" then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, optionsPanel, optionsPanel.name)
        if ok and category then
            local registered = pcall(Settings.RegisterAddOnCategory, category)
            if registered then
                optionsPanel.category = category
                categoryRegistered = true
            end
        end
    end
    if not categoryRegistered and type(InterfaceOptions_AddCategory) == "function" then
        local ok = pcall(InterfaceOptions_AddCategory, optionsPanel)
        categoryRegistered = ok
    end
    if not categoryRegistered then
        Print("The Blizzard options API could not register the Decursive Forever panel.")
    end
    RefreshKeyDropdowns()
    RefreshUnitControls()
    RefreshTileSizeControl()
    RefreshSoundControl()
end

local minimapButton
local function CreateMinimapButton()
    if minimapButton or not Minimap or type(LibStub) ~= "table" then return end
    local dbIcon = LibStub:GetLibrary("LibDBIcon-1.0", true)
    local dataBroker = LibStub:GetLibrary("LibDataBroker-1.1", true)
    if not dbIcon or not dataBroker then
        Print("Minimap icon libraries could not be loaded.")
        return
    end

    -- Match the LibDBIcon approach used by ClickLinks: angle-based placement
    -- around the minimap, minimap-shape handling, and drag position in SavedVariables.
    DecursiveForeverDB.minimap = DecursiveForeverDB.minimap or {}
    if DecursiveForeverDB.minimap.minimapPos == nil then
        DecursiveForeverDB.minimap.minimapPos = DecursiveForeverDB.minimapAngle or DEFAULT_MINIMAP_POSITION
    end
    if DecursiveForeverDB.minimap.hide == nil then
        DecursiveForeverDB.minimap.hide = false
    end
    DecursiveForeverDB.minimapAngle = nil

    local dataObject = dataBroker:NewDataObject("DecursiveForever", {
        type = "launcher",
        label = "Decursive Forever",
        text = "Decursive Forever",
        icon = "Interface\\AddOns\\DecursiveForever\\Logo.tga",
        OnClick = function(_, button)
            if button == "RightButton" then
                OpenOptions()
            elseif button == "LeftButton" then
                DecursiveForeverDB.shown = not DecursiveForeverDB.shown
                container:SetShown(DecursiveForeverDB.shown)
                grip:SetShown(DecursiveForeverDB.shown)
            end
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine("Decursive Forever")
            tooltip:AddLine("Left-click: show or hide dispel frames", 1, 1, 1)
            tooltip:AddLine("Right-click: open addon options", 1, 1, 1)
            tooltip:AddLine("Drag to move this icon", 1, 1, 1)
        end,
    })

    dbIcon:Register("DecursiveForever", dataObject, DecursiveForeverDB.minimap)
    if DecursiveForeverDB.minimap.hide then
        dbIcon:Hide("DecursiveForever")
    end
    minimapButton = dbIcon:GetMinimapButton("DecursiveForever")
end

local function HandleSlashCommand(message)
    local cureType, spell = message:match("^spell%s+(%a+)%s+(.+)$")
    if cureType and spell then
        if InCombatLockdown() then
            Print("Change cure spells outside combat.")
            return
        end
        cureType = cureType:upper()
        if not ({ MAGIC = true, CURSE = true, POISON = true, DISEASE = true, BLEED = true, ENEMYMAGIC = true, CHARMED = true })[cureType] then
            Print("Use one of: MAGIC, CURSE, POISON, DISEASE, BLEED, ENEMYMAGIC, CHARMED.")
            return
        end
        DecursiveForeverDB.spellOverrides[cureType] = spell
        ConfigureAllTileActions()
        Print("Manual " .. cureType .. " spell set to " .. spell .. ".")
        return
    end

    local command = message:lower()
    if command == "options" or command == "config" then
        OpenOptions()
        return
    end
    if InCombatLockdown() and (command == "hide" or command == "show" or command == "toggle"
        or command:match("^rows%s+") or command:match("^spacing%s+")
        or command == "grow up" or command == "grow down"
        or command:match("^alpha%s+") or command:match("^scale%s+")) then
        Print("Change the frame layout or visibility out of combat.")
        return
    end
    if command == "hide" then
        DecursiveForeverDB.shown = false
        container:Hide()
        grip:Hide()
    elseif command == "show" then
        DecursiveForeverDB.shown = true
        container:Show()
        grip:Show()
    elseif command == "toggle" or command == "" then
        DecursiveForeverDB.shown = not DecursiveForeverDB.shown
        container:SetShown(DecursiveForeverDB.shown)
        grip:SetShown(DecursiveForeverDB.shown)
    elseif command == "lock" then
        DecursiveForeverDB.locked = true
        Print("Micro-frame group locked.")
    elseif command == "unlock" then
        DecursiveForeverDB.locked = false
        Print("Micro-frame group unlocked. Drag the small grip to move it.")
    elseif command == "rescan" then
        RescanAndApplySpells(true)
    elseif command == "spells" then
        local primarySpell, primaryType = GetDefaultLeftSpell()
        if primarySpell then Print("Left click → primary " .. primaryType .. ": " .. primarySpell.name .. ".") end
        for _, binding in ipairs(GetTypeBindings()) do
            local spellInfo = GetSpellForType(binding.cureType)
            if spellInfo then
                local click = binding.label or (({ ["1"] = "Left", ["2"] = "Right", ["3"] = "Middle" })[binding.button] .. " click")
                Print(binding.cureType .. " → " .. spellInfo.name .. " (" .. click .. ").")
            end
        end
    elseif command:match("^rows%s+") then
        local perRow = tonumber(command:match("^rows%s+(%d+)$"))
        if perRow and perRow >= 1 and perRow <= 20 then
            DecursiveForeverDB.perRow = perRow
            UpdateTileLayout()
        else
            Print("Usage: /df rows 1-20")
        end
    elseif command:match("^spacing%s+") then
        local spacing = tonumber(command:match("^spacing%s+(%d+)$"))
        if spacing and spacing >= 0 and spacing <= 20 then
            DecursiveForeverDB.spacing = spacing
            UpdateTileLayout()
        else
            Print("Usage: /df spacing 0-20")
        end
    elseif command == "grow up" or command == "grow down" then
        DecursiveForeverDB.growUp = command == "grow up"
        UpdateTileLayout()
    elseif command:match("^alpha%s+") then
        local alpha = tonumber(command:match("^alpha%s+([%d%.]+)$"))
        if alpha and alpha >= 0.1 and alpha <= 1 then
            DecursiveForeverDB.alpha = alpha
            container:SetAlpha(alpha)
        else
            Print("Usage: /df alpha 0.1-1.0")
        end
    elseif command:match("^scale%s+") then
        local scale = tonumber(command:match("^scale%s+([%d%.]+)$"))
        if scale and scale >= 0.6 and scale <= 1.5 then
            DecursiveForeverDB.scale = scale
            container:SetScale(scale)
        else
            Print("Usage: /df scale 0.6 to 1.5")
        end
    else
        Print("Commands: /df toggle, /df options, /df spells, /df rescan, /df spell <type> <name>, /df rows, /df spacing, /df grow up|down, /df alpha, /df scale, /df lock, /df unlock")
    end
end

SLASH_DECURSIVEFOREVER1 = "/df"
SlashCmdList.DECURSIVEFOREVER = HandleSlashCommand

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_FOCUS_CHANGED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("SPELLS_CHANGED")
eventFrame:RegisterEvent("PLAYER_TALENT_UPDATE")
eventFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
eventFrame:RegisterEvent("UNIT_PET")
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        DecursiveForeverDB = DecursiveForeverDB or {}
        if DecursiveForeverDB.layoutVersion ~= DEFAULTS.layoutVersion then
            DecursiveForeverDB.point = DEFAULTS.point
            DecursiveForeverDB.x = DEFAULTS.x
            DecursiveForeverDB.y = DEFAULTS.y
        end
        if DecursiveForeverDB.tileSizeDefaultVersion ~= DEFAULTS.tileSizeDefaultVersion then
            -- Upgrade only the old 20px default; keep any size the user chose.
            if DecursiveForeverDB.tileSize == nil or DecursiveForeverDB.tileSize == 20 then
                DecursiveForeverDB.tileSize = DEFAULTS.tileSize
            end
            DecursiveForeverDB.tileSizeDefaultVersion = DEFAULTS.tileSizeDefaultVersion
        end
        for key, value in pairs(DEFAULTS) do
            if DecursiveForeverDB[key] == nil then DecursiveForeverDB[key] = value end
        end
        DecursiveForeverDB.spellOverrides = DecursiveForeverDB.spellOverrides or {}
        DecursiveForeverDB.dispelKeys = DecursiveForeverDB.dispelKeys or {}
        initialized = true
        RescanAndApplySpells(true)
        local framesOK, framesError = pcall(CreateFrames)
        if not framesOK then
            Print("The dispel tiles could not be created: " .. tostring(framesError))
        end
        local optionsOK, optionsError = pcall(CreateOptionsPanel)
        if not optionsOK then
            Print("The options panel could not be created: " .. tostring(optionsError))
        end
        local minimapOK, minimapError = pcall(CreateMinimapButton)
        if not minimapOK then
            Print("The minimap button could not be created: " .. tostring(minimapError))
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        RescanAndApplySpells(false, true)
        UpdateUnits()
    elseif event == "PLAYER_ENTERING_WORLD" then
        RescanAndApplySpells(false, true)
        UpdateUnits()
        if RefreshAuraSoundRegistrations then RefreshAuraSoundRegistrations() end
    elseif event == "GROUP_ROSTER_UPDATE" then
        UpdateUnits()
    elseif event == "PLAYER_FOCUS_CHANGED" then
        UpdateUnits()
    elseif event == "UNIT_PET" then
        if arg1 == "player" then RescanAndApplySpells(false, true) end
        UpdateUnits()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or (event == "PLAYER_SPECIALIZATION_CHANGED" and (not arg1 or arg1 == "player")) then
        RescanAndApplySpells(false, true)
    end
end)
