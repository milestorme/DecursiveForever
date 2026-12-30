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
    syncDanders = true,
    sortMode = "Roster",
    playerPosition = "First",
    vertical = false,
    reverseOrder = false,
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
local scannedPlayerSpells = {}
local RefreshAuraSoundRegistrations
local RescanAndApplySpells
local ScheduleSpellbookRetry
local spellbookRetryScheduled = false
local spellbookRetryAttempts = 0
local pendingSpellScanAnnouncement = false
local spellbookScanPending = false
local MAX_SPELLBOOK_RETRIES = 15
local RANGE_UPDATE_INTERVAL = 0.5
local friendlyRangeSpells = {}
local friendlyRangeByType = {}
local nativeDispelTypes = {}
local nativeFilterSignature = ""
local NATIVE_DISPEL_NAMES = { MAGIC = "Magic", CURSE = "Curse", POISON = "Poison", DISEASE = "Disease", BLEED = "Bleed" }
local RefreshTileRanges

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

-- Repair imported or older settings before compiling any secure actions.
local function NormalizeKeys()
    local keys, used, valid = DecursiveForeverDB.dispelKeys, {}, {}
    for _, choice in ipairs(ACTION_CHOICES) do valid[choice.id] = true end
    local missing = {}
    for _, kind in ipairs(CURE_TYPES) do
        local id = keys[kind] or DEFAULT_DISPEL_KEYS[kind]
        if valid[id] and not used[id] then
            used[id] = true
        else
            missing[#missing+1] = kind
        end
    end
    for _, kind in ipairs(missing) do
        local id = DEFAULT_DISPEL_KEYS[kind]
        if used[id] then
            for _, choice in ipairs(ACTION_CHOICES) do
                if not used[choice.id] then id = choice.id; break end
            end
        end
        keys[kind], used[id] = id, true
    end
end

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

    if candidate.pet then return nil end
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

local lastPetDead
local function DetectCureSpells()
    if InCombatLockdown() then return false end

    local _, class = UnitClass("player")
    if class == "WARLOCK" then lastPetDead = UnitExists("pet") and UnitIsDead("pet") or false end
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
                    isPet = known.isPet or candidate.pet or false, types = candidate.types,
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

    scannedPlayerSpells = book.byName
    knownSpellsByType = selected
    return true, class, GetCurrentSpec(), found, book.count, book.relevant
end

local function ValidOverride(kind, name)
    if type(name) ~= "string" or name == "" then return end
    local known = knownSpellsByType[kind]
    if known and known.name:lower() == name:lower() then return known end
    local entry = scannedPlayerSpells[name:lower()]
    if not entry then return end
    local _, class = UnitClass("player")
    for _, candidate in ipairs(CANDIDATES) do
        if not candidate.pet and (not candidate.class or class == candidate.class)
            and (candidate.id == entry.id or candidate.names[1]:lower() == entry.name:lower()) then
            for _, category in ipairs(candidate.types) do
                if category == kind then return { id = entry.id, name = entry.name, types = candidate.types } end
            end
        end
    end
end

local function GetSpellForType(kind)
    return ValidOverride(kind, DecursiveForeverDB.spellOverrides[kind]) or knownSpellsByType[kind]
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
        if DecursiveForeverDB and (DecursiveForeverDB.soundAlerts or next(auraSoundHandles)) then
            RefreshAuraSoundRegistrations()
        end
    end)
end

local function AreAuraDetailsRestricted()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret
        and C_Secrets.ShouldAurasBeSecret() or false
end

-- Limit the cost of joining/leaving a raid. Refresh replaces pending work
-- with the latest roster, so a queued callback never uses an old snapshot.
local pendingSounds, soundWorkerQueued = {}, false
local function ProcessSoundBatch()
    soundWorkerQueued = false
    for i = 1, 2 do
        local job = table.remove(pendingSounds)
        if not job then return end
        local unit = job.unit
        local handles = auraSoundHandles[unit] or {}
        if job.remove then
            handles.complete = nil
            for id, handle in pairs(handles) do
                local ok, result = pcall(C_UnitAuras.RemoveAuraSound, handle)
                if ok and result ~= false then handles[id] = nil end
            end
            if next(handles) == nil then auraSoundHandles[unit] = nil
            else ScheduleAuraSoundRetry() end
        elseif AreAuraDetailsRestricted() then
            wipe(pendingSounds)
            ScheduleAuraSoundRetry()
            return
        else
            local trigger = Enum and Enum.UnitAuraSoundTrigger and Enum.UnitAuraSoundTrigger.Added or 0
            auraSoundHandles[unit] = handles
            handles.complete = true
            for _, id in ipairs(validCurseAuraIDs) do
                if not handles[id] then
                    local ok, handle = pcall(C_UnitAuras.AddAuraSound, trigger, {
                        unitToken = unit, spellID = id, soundFileName = ALERT_SOUND_FILE,
                        outputChannel = "Master", throttleSeconds = 3,
                    })
                    if ok and handle then handles[id] = handle
                    else handles.complete = nil; ScheduleAuraSoundRetry() end
                end
            end
        end
    end
    if #pendingSounds > 0 then
        soundWorkerQueued = true
        C_Timer.After(0, ProcessSoundBatch)
    end
end

RefreshAuraSoundRegistrations = function()
    wipe(pendingSounds)
    if not C_UnitAuras or not C_UnitAuras.AddAuraSound or not C_UnitAuras.RemoveAuraSound
        or not C_Spell or not C_Spell.DoesSpellExist then return false end
    local desired = {}
    if activeUnitCount > 0 and DecursiveForeverDB.soundAlerts and GetSpellForType("CURSE") then
        if not validCurseAuraIDs and not AreAuraDetailsRestricted() then
            local ids = {}
            for _, id in ipairs(CURSE_AURA_IDS) do
                local ok, exists = pcall(C_Spell.DoesSpellExist, id)
                if ok and exists then ids[#ids+1] = id end
            end
            if #ids > 0 then validCurseAuraIDs = ids end
        end
        -- Pop from the end so player and party are covered before pets.
        for i = activeUnitCount, 1, -1 do
            local unit = rows[i].unit
            desired[unit] = true
            if not validCurseAuraIDs then ScheduleAuraSoundRetry()
            elseif not auraSoundHandles[unit] or not auraSoundHandles[unit].complete then
                pendingSounds[#pendingSounds+1] = {unit = unit}
            end
        end
    end
    for unit in pairs(auraSoundHandles) do
        if not desired[unit] then pendingSounds[#pendingSounds+1] = {unit = unit, remove = true} end
    end
    if not soundWorkerQueued and #pendingSounds > 0 then ProcessSoundBatch() end
    return true
end

local function GetDefaultLeftSpell()
    for _, cureType in ipairs(DEFAULT_LEFT_PRIORITY) do
        local spell = GetSpellForType(cureType)
        if spell and spell.name then return spell, cureType end
    end
end

local function BuildTooltipCureRows(tile)
    local result, seen = {}, {}
    for _, choice in ipairs(ACTION_CHOICES) do
        local key = choice.modifier .. "type" .. choice.button
        local action = tile.rangeActions and tile.rangeActions[key]
        if action and tile.macros[key] and not seen[action.spell.name] then
            seen[action.spell.name] = true
            result[#result+1] = {name = action.spell.name, label = choice.label}
        end
    end
    return result
end

local function AddTooltipCureRows(tooltip, tile)
    for _, row in ipairs(BuildTooltipCureRows(tile)) do
        tooltip:AddLine(row.label .. ": " .. row.name, 1, 0.85, 0.2)
    end
end

-- Retain the working native dispellable filter and additionally require a
-- category supported by this character's known cures.
local DISPEL_FILTER = "HARMFUL|RAID_PLAYER_DISPELLABLE"
local function IsRestrictedValue(value)
    if canaccessvalue then return not canaccessvalue(value) end
    return issecretvalue and issecretvalue(value) or false
end

-- The range API may return nil or a restricted value. Neither means out of
-- range; never branch on a secret or use a generic 40-yard approximation.
local function QuerySpellRange(spell, unit)
    if not spell or not unit then return nil end
    local ok, result = pcall(function()
        if spell.isPet then
            if not spell.rangeSlot or not C_SpellBook or not C_SpellBook.IsSpellBookItemInRange then return nil end
            return C_SpellBook.IsSpellBookItemInRange(spell.rangeSlot, spell.rangeBank, unit)
        end
        if C_Spell and C_Spell.IsSpellInRange then
            return C_Spell.IsSpellInRange(spell.name, unit)
        end
        if IsSpellInRange then return IsSpellInRange(spell.name, unit) end
    end)
    if not ok or IsRestrictedValue(result) then return nil end
    if result == true or result == 1 then return true end
    if result == false or result == 0 then return false end
    return nil
end

-- Readable path: scan until a matching cure is found, not just slot one.
-- Unknown/restricted fields must never be treated as a confirmed affliction.
-- The native candidate filter handles presentation when data is secret.
local function ReadRangeAura(tile, wantDetails, selectedSpell)
    if not tile.unit or not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return nil end
    if #friendlyRangeSpells == 0 then return false end
    local ok, present, category, auraName = pcall(function()
        local uncertain = false
        for index = 1, 255 do
            if C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret then
                local restricted = C_Secrets.ShouldUnitAuraIndexBeSecret(tile.unit, index, DISPEL_FILTER)
                if IsRestrictedValue(restricted) or restricted then return nil end
            end
            local aura = C_UnitAuras.GetAuraDataByIndex(tile.unit, index, DISPEL_FILTER)
            if IsRestrictedValue(aura) then return nil end
            if aura == nil then
                if uncertain then return nil end
                return false
            end
            local dispelType = aura.dispelName
            local harmful = aura.isHarmful
            local helpful = aura.isHelpful
            if IsRestrictedValue(dispelType) or IsRestrictedValue(harmful) or IsRestrictedValue(helpful) then
                uncertain = true
            elseif harmful ~= false and helpful ~= true and type(dispelType) == "string" then
                local key = dispelType:upper()
                if friendlyRangeByType[key] and (not selectedSpell or selectedSpell.categories[key]) then
                    local name
                    if wantDetails then
                        local value = aura.name
                        if not IsRestrictedValue(value) and type(value) == "string" then name = value end
                    end
                    return true, key, name
                end
            end
        end
        -- A defensive cap is not proof that there are no curable auras.
        return nil
    end)
    if ok then return present, category, auraName end
end

local function GetTileRangeState(tile, category)
    if not tile.unit or #friendlyRangeSpells == 0 then return nil end
    local applicable = category and friendlyRangeByType[category]
    if applicable then
        local result = QuerySpellRange(applicable, tile.unit)
        if result == true then return "in" elseif result == false then return "out" end
        return nil
    end
    local inCount, outCount = 0, 0
    -- Probe distinct spells. Category is cached from the last readable aura
    -- event, never queried by the range ticker.
    for _, spell in ipairs(friendlyRangeSpells) do
        local result = QuerySpellRange(spell, tile.unit)
        if result == true then inCount = inCount + 1
        elseif result == false then outCount = outCount + 1 end
    end
    if outCount == #friendlyRangeSpells then return "out" end
    if inCount == #friendlyRangeSpells then return "in" end
    if outCount == 0 then return nil end
    return "partial"
end

local function SetTileRangeState(tile, state, rangeOnly)
    if tile.rangeState == state and tile.rangeOnly == rangeOnly then return end
    tile.rangeState, tile.rangeOnly = state, rangeOnly
    tile.rangeMark:ClearAllPoints()
    if rangeOnly then
        tile.rangeMark:SetPoint("TOPRIGHT", tile.rangeOverlay, "TOPRIGHT", -2, -1)
    else
        tile.rangeMark:SetPoint("CENTER", tile.rangeOverlay, "CENTER")
    end
    if state == "out" then
        tile.rangeShade:SetAlpha(rangeOnly and 0 or 0.68)
        tile.rangeMark:SetText("×")
        tile.rangeMark:SetTextColor(1, 0.28, 0.28)
        tile.rangeOverlay:SetAlpha(1)
    elseif state == "partial" then
        tile.rangeShade:SetAlpha(rangeOnly and 0 or 0.25)
        tile.rangeMark:SetText("!")
        tile.rangeMark:SetTextColor(1, 0.76, 0.25)
        tile.rangeOverlay:SetAlpha(1)
    else
        tile.rangeOverlay:SetAlpha(0)
    end
end

-- Readable auras: poll only afflicted tiles. Restricted or unavailable
-- aura data: keep range feedback independent of the protected aura display.
-- Stagger unknown units across eight buckets (one pass per second).
local rangeTilesByUnit = {}
local afflictedRangeTiles = {}
local unknownBuckets = {{}, {}, {}, {}, {}, {}, {}, {}}
local unknownCount = 0
local rangeTicker, fallbackTicker
local fallbackBucket = 0
local rangeRefreshQueued = false
local lastAuraRestriction

local function StopRangeTicker()
    if rangeTicker then rangeTicker:Cancel(); rangeTicker = nil end
end

local function StopFallbackTicker()
    if fallbackTicker then fallbackTicker:Cancel(); fallbackTicker = nil end
    fallbackBucket = 0
end

local function RemoveUnknown(tile)
    local bucket = unknownBuckets[(tile.index - 1) % 8 + 1]
    if bucket[tile] then
        bucket[tile] = nil
        unknownCount = unknownCount - 1
    end
end

local function ClearRangeTracking()
    StopRangeTicker()
    StopFallbackTicker()
    for tile in pairs(afflictedRangeTiles) do SetTileRangeState(tile, nil) end
    wipe(afflictedRangeTiles)
    for _, bucket in ipairs(unknownBuckets) do
        for tile in pairs(bucket) do SetTileRangeState(tile, nil) end
        wipe(bucket)
    end
    unknownCount = 0
end

local function RangeContextChanged()
    if not container or not container:IsShown() then
        ClearRangeTracking()
        return true
    end
    if AreAuraDetailsRestricted() ~= lastAuraRestriction then
        RefreshTileRanges()
        return true
    end
    return false
end

local function RangeTick()
    if RangeContextChanged() then return end
    for tile, info in pairs(afflictedRangeTiles) do
        SetTileRangeState(tile, GetTileRangeState(tile, info.category))
    end
end

local function FallbackTick()
    if RangeContextChanged() then return end
    fallbackBucket = fallbackBucket % 8 + 1
    for tile in pairs(unknownBuckets[fallbackBucket]) do
        SetTileRangeState(tile, GetTileRangeState(tile), true)
    end
end

local function SyncRangeTicker()
    if next(afflictedRangeTiles) == nil then
        StopRangeTicker()
    elseif not rangeTicker then
        rangeTicker = C_Timer.NewTicker(RANGE_UPDATE_INTERVAL, RangeTick)
    end
    if unknownCount == 0 then
        StopFallbackTicker()
    elseif not fallbackTicker then
        fallbackTicker = C_Timer.NewTicker(0.125, FallbackTick)
    end
end

local function UpdateRangeAura(tile)
    -- Combat is not itself a reason to skip a readable aura.
    local present, category = ReadRangeAura(tile)
    if present == nil then
        -- Unknown is not empty. Never disable range feedback in battlegrounds.
        if afflictedRangeTiles[tile] then SetTileRangeState(tile, nil) end
        afflictedRangeTiles[tile] = nil
        local bucket = unknownBuckets[(tile.index - 1) % 8 + 1]
        if not bucket[tile] then
            bucket[tile] = true
            unknownCount = unknownCount + 1
        end
        return
    end
    RemoveUnknown(tile)
    if present == false then
        afflictedRangeTiles[tile] = nil
        SetTileRangeState(tile, nil)
        return
    end
    local previous = afflictedRangeTiles[tile]
    if not previous or previous.category ~= category then
        afflictedRangeTiles[tile] = { category = category }
        SetTileRangeState(tile, GetTileRangeState(tile, category))
    end
end

RefreshTileRanges = function()
    ClearRangeTracking()
    wipe(rangeTilesByUnit)
    if not container then return end
    lastAuraRestriction = AreAuraDetailsRestricted()
    for i = 1, activeUnitCount do
        local tile = rows[i]
        if tile and tile.unit then rangeTilesByUnit[tile.unit] = tile end
    end
    if not container:IsShown() or #friendlyRangeSpells == 0 then return end
    for _, tile in pairs(rangeTilesByUnit) do UpdateRangeAura(tile) end
    SyncRangeTicker()
end

local function HandleRangeAuraEvent(unit)
    if not container or not container:IsShown() or #friendlyRangeSpells == 0 then return end
    local restricted = AreAuraDetailsRestricted()
    if restricted ~= lastAuraRestriction then
        RefreshTileRanges()
        return
    end
    if IsRestrictedValue(unit) or type(unit) ~= "string" then return end
    local tile = rangeTilesByUnit[unit]
    if not tile then return end
    UpdateRangeAura(tile)
    SyncRangeTicker()
end

-- Restriction state may not take effect until the event finishes dispatching.
local function QueueRangeRestrictionRefresh()
    if rangeRefreshQueued then return end
    rangeRefreshQueued = true
    C_Timer.After(0, function()
        rangeRefreshQueued = false
        if container then RefreshTileRanges() end
    end)
end

local function AddRangeTooltipLine(tooltip, tile)
    if tile.rangeState == "out" then
        tooltip:AddLine(tile.rangeOnly and "Unit out of dispel range" or "Out of dispel range", 1, 0.3, 0.3)
    elseif tile.rangeState == "partial" then
        tooltip:AddLine("Some cures out of range", 1, 0.76, 0.25)
    end
end

-- Only use the matched readable aura, or display-only text from the
-- native filtered slot. Never ask for the first unfiltered aura in a tooltip.
local tileTooltip = CreateFrame("GameTooltip", "DecursiveForeverTileTooltip", UIParent, "GameTooltipTemplate")
tileTooltip:SetClampedToScreen(true)
local function SetTileTooltip(tooltip, tile)
    local unit = tile.unit or "player"
    local name = UnitName(unit)
    if IsRestrictedValue(name) or type(name) ~= "string" then name = "Unit" end
    tooltip:SetOwner(tile, "ANCHOR_RIGHT")
    tooltip:ClearLines()
    tooltip:SetText(name, 1, 1, 1)
    local present, category, auraName = ReadRangeAura(tile, true)
    if present then
        tooltip:AddLine(_G["DEBUFF_TYPE_" .. category] or NATIVE_DISPEL_NAMES[category] or category, 1, 0.85, 0.2)
        if auraName then tooltip:AddLine(auraName, 1, 1, 1) end
    elseif present == nil and tile.auraButton then
        -- Access can be blocked entirely in combat; in that case the native
        -- tile still shows the filtered aura and the tooltip stays generic.
        local ok, value = pcall(function()
            local button = tile.auraButton
            local visible = button:IsShown()
            if IsRestrictedValue(visible) or not visible then return nil end
            return button.decursiveDispelTypeText:GetText()
        end)
        if ok then
            if IsRestrictedValue(value) then
                pcall(tooltip.AddLine, tooltip, value, 1, 0.85, 0.2)
            elseif type(value) == "string" and value ~= "" then
                for key in pairs(friendlyRangeByType) do
                    if value == NATIVE_DISPEL_NAMES[key] or value == _G["DEBUFF_TYPE_" .. key] then
                        tooltip:AddLine(value, 1, 0.85, 0.2)
                        break
                    end
                end
            end
        end
    end
    AddTooltipCureRows(tooltip, tile)
    AddRangeTooltipLine(tooltip, tile)
    tooltip:Show()
end

-- Compile the same binding plan for every unit, and deduplicate friendly
-- range probes by actual spell. Hostile-only actions are not friendly cures.
local function BuildTileActionPlan()
    NormalizeKeys()
    local plan, byName = {}, {}
    friendlyRangeSpells, friendlyRangeByType = {}, {}
    local function AddAction(key, spell, cureType)
        if not spell or not spell.name or spell.name:find("[\r\n]") then return end
        local nameKey = (spell.isPet and "pet:" or "player:") .. spell.name
        local entry = byName[nameKey]
        if not entry then
            entry = { name = spell.name, id = spell.id, isPet = spell.isPet, categories = {} }
            for _, category in ipairs(spell.types or {}) do
                if NATIVE_DISPEL_NAMES[category] then entry.categories[category] = true end
            end
            if spell.isPet and spell.id and C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell then
                local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
                if bank ~= nil then
                    local ok, slot = pcall(C_SpellBook.FindSpellBookSlotForSpell, spell.id, bank)
                    if ok and not IsRestrictedValue(slot) and type(slot) == "number" then
                        entry.rangeSlot, entry.rangeBank = slot, bank
                    end
                end
            end
            byName[nameKey] = entry
        end
        plan[key] = { spell = entry, cureType = cureType }
        if cureType == "ENEMYMAGIC" then entry.enemyMagic = true end
        if cureType ~= "ENEMYMAGIC" and cureType ~= "CHARMED" then
            if not entry.friendlyRange then
                entry.friendlyRange = true
                friendlyRangeSpells[#friendlyRangeSpells + 1] = entry
            end
            entry.categories[cureType] = true
            friendlyRangeByType[cureType] = entry
        end
    end
    for _, binding in ipairs(GetTypeBindings()) do
        AddAction(binding.modifier .. "type" .. binding.button, GetSpellForType(binding.cureType), binding.cureType)
    end
    if not plan.type1 then
        local spell, cureType = GetDefaultLeftSpell()
        AddAction("type1", spell, cureType)
    end
    local types, keys = {}, {}
    for cureType in pairs(friendlyRangeByType) do
        local name = NATIVE_DISPEL_NAMES[cureType]
        if name then types[name] = true; keys[#keys + 1] = name end
    end
    table.sort(keys)
    nativeDispelTypes = types
    nativeFilterSignature = table.concat(keys, "|")
    return plan
end

local function ConfigureNativeFilter(tile)
    if not tile.unit then
        tile.auraContainer:SetAuraSlotEnabled("playerDispellable", false)
        tile.nativeFilterSignature = nil
        return
    end
    if tile.nativeFilterSignature == nativeFilterSignature then return end
    -- Native API handles secret aura categories; no script hooks on aura frames.
    tile.auraContainer:SetAuraSlotCandidateFilters("playerDispellable", { includeDispelTypes = nativeDispelTypes })
    tile.auraContainer:SetAuraSlotEnabled("playerDispellable", nativeFilterSignature ~= "")
    tile.nativeFilterSignature = nativeFilterSignature
end

local function ConfigureTileActions(tile, plan)
    if tile.emptyClickActions then
        for key in pairs(tile.emptyClickActions) do tile.macros[key] = nil end
        tile.emptyClickActions = nil
    end
    tile.rangeActions = plan
    ConfigureNativeFilter(tile)
    local macros = tile.macros or {}
    tile.macros = macros
    for _, choice in ipairs(ACTION_CHOICES) do
        local prefix = choice.modifier
        local key = prefix .. "type" .. choice.button
        local action = tile.unit and plan[key]
        local macro
        if action then
            local spell, cureType = action.spell, action.cureType
            local friendly = "[@" .. tile.unit .. ",help,nodead]"
            local hostile = "[@" .. tile.unit .. ",harm,nodead]"
            local condition = friendly
            if cureType == "CHARMED" and spell.id == 7744 then
                condition = tile.unit == "player" and "[@player,exists,nodead]" or nil
            elseif spell.isPet or (spell.enemyMagic and spell.friendlyRange) then
                condition = friendly .. hostile
            elseif cureType == "ENEMYMAGIC" or cureType == "CHARMED" then
                condition = hostile
            end
            if condition then macro = "/cast " .. condition .. " " .. spell.name end
        end
        if macros[key] ~= macro then
            tile:SetAttribute(prefix .. "macrotext" .. choice.button, macro)
            tile:SetAttribute(key, macro and "macro" or nil)
            macros[key] = macro
        end
    end
end

local function ConfigureAllTileActions()
    if InCombatLockdown() then return false end
    local plan = BuildTileActionPlan()
    for i = 1, activeUnitCount do ConfigureTileActions(rows[i], plan) end
    RefreshAuraSoundRegistrations()
    RefreshTileRanges()
    return true
end

ScheduleSpellbookRetry = function()
    if spellbookRetryScheduled or not C_Timer or not C_Timer.After then return end
    if spellbookRetryAttempts >= MAX_SPELLBOOK_RETRIES then
        if pendingSpellScanAnnouncement then
            Print("Spellbook data is not ready yet. It will retry after spell changes or combat; use /dcf rescan to retry manually.")
            pendingSpellScanAnnouncement = false
        end
        return
    end

    spellbookRetryScheduled = true
    C_Timer.After(1, function()
        spellbookRetryScheduled = false
        if not spellbookScanPending or InCombatLockdown() then return end
        spellbookRetryAttempts = spellbookRetryAttempts + 1
        RescanAndApplySpells(false, false)
    end)
end

RescanAndApplySpells = function(announce, resetRetries, deferApply)
    if announce then pendingSpellScanAnnouncement = true end
    if resetRetries then spellbookRetryAttempts = 0 end
    local success, class, spec, found, scannedCount, relevantSpells = DetectCureSpells()
    if not success then
        spellbookScanPending = true
        if not InCombatLockdown() then ScheduleSpellbookRetry() end
        return false
    end
    spellbookScanPending = false
    spellbookRetryAttempts = 0
    if not deferApply then ConfigureAllTileActions() end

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
local function SuppressEmptyTileClick(tile, button)
    if InCombatLockdown() then return end
    local suffix = ({ LeftButton = "1", RightButton = "2", MiddleButton = "3" })[button]
    local key
    if suffix then
        local prefix = (IsAltKeyDown() and "alt-" or "") .. (IsControlKeyDown() and "ctrl-" or "") .. (IsShiftKeyDown() and "shift-" or "")
        key = prefix .. "type" .. suffix
    end
    local action = key and tile.rangeActions and tile.rangeActions[key]
    if not action or not tile.macros[key] then return end
    local kind, spell = action.cureType, action.spell
    local friendly = kind ~= "CHARMED" and spell.friendlyRange
    if friendly and spell.enemyMagic and UnitCanAttack then
        local hostile = UnitCanAttack("player", tile.unit)
        if IsRestrictedValue(hostile) or hostile then friendly = false end
    end
    local empty = friendly and ReadRangeAura(tile, false, spell) == false
    if not empty and QuerySpellRange(spell, tile.unit) ~= false then return end
    local previous = tile:GetAttribute(key)
    if previous then
        tile.emptyClickActions = { [key] = previous }
        tile:SetAttribute(key, nil)
    end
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
    tile:SetAttribute("checkselfcast", false)
    tile:SetAttribute("checkfocuscast", false)
    tile:SetAttribute("checkmouseovercast", false)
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
    aura:AddAuraSlot("playerDispellable", DISPEL_FILTER, {
        candidateFilters = { includeDispelTypes = nativeDispelTypes },
        initializeFrame = function(button)
            button:SetPoint("CENTER", tile, "CENTER")
            CreateAuraButton(button, tile)
        end,
    })
    aura:SetAuraSlotEnabled("playerDispellable", false)

    tile.auraContainer = aura
    -- Independent, non-secure visual layer above the native aura icon.
    -- No hooks on the protected aura button, no mouse interception.
    local overlay = CreateFrame("Frame", nil, tile)
    overlay:SetAllPoints(tile)
    overlay:SetFrameLevel(tile:GetFrameLevel() + 20)
    overlay:EnableMouse(false)
    local shade = overlay:CreateTexture(nil, "OVERLAY")
    shade:SetPoint("TOPLEFT", tile, "TOPLEFT", 2, -2)
    shade:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -2, 2)
    shade:SetColorTexture(0, 0, 0, 1)
    local mark = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    mark:SetPoint("CENTER", overlay, "CENTER")
    mark:SetText("×")
    tile.rangeOverlay, tile.rangeShade, tile.rangeMark = overlay, shade, mark
    overlay:SetAlpha(0)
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

-- Read the public DandersFrames API only during out-of-combat roster work.
-- Compress screen coordinates to tile cells, retaining gaps in partial groups.
local syncedGrid
local function ReadDandersGrid(members)
    local points, seen, extras = {}, {}, {}
    for _, frame in ipairs(DandersFrames_GetAllFrames()) do
        if frame:IsVisible() then
            local unit = frame.unit or frame:GetAttribute("unit")
            local guid = unit and UnitGUID(unit)
            if guid then
                local x, y = frame:GetCenter()
                local scale = frame:GetEffectiveScale()
                if not x or not y or not scale then return end
                if seen[guid] then return end -- transitional duplicate headers
                seen[guid] = {x = x * scale, y = -y * scale}
            end
        end
    end
    for _, member in ipairs(members) do
        local point = seen[member.guid]
        if member.isPet or member.isFocus then
            extras[#extras + 1] = member
        elseif not point then
            -- Incomplete or hidden headers must never drop a dispel target.
            return
        else
            point.member = member
            points[#points + 1] = point
        end
    end
    if #points == 0 then return end
    local function AssignAxis(axis)
        table.sort(points, function(a,b) return a[axis] < b[axis] end)
        local count, last = 0, nil
        for _, point in ipairs(points) do
            local value = point[axis]
            if not last or value - last > 2 then
                count, last = count + 1, value
            end
            point[axis] = count - 1
        end
        return count
    end
    local width, height = AssignAxis("x"), AssignAxis("y")
    local cells = {}
    for _, point in ipairs(points) do
        local index = point.y * width + point.x
        if cells[index] then return end
        cells[index] = true
    end
    table.sort(points, function(a,b) return a.y * width + a.x < b.y * width + b.x end)
    -- Keep a narrow player column intact, but wrap extras separately.
    local wrap = math.min(#extras, math.max(width, math.min(20, DecursiveForeverDB.perRow or 10)))
    for i, member in ipairs(extras) do
        points[#points + 1] = {member = member, x = (i-1) % wrap, y = height + math.floor((i-1)/wrap)}
    end
    return {points = points, width = math.max(width, wrap), height = height + (wrap > 0 and math.ceil(#extras / wrap) or 0)}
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
        if DecursiveForeverDB.vertical then col, row = row, col end
        if syncedGrid then
            local point = syncedGrid.points[i]
            tile:SetPoint("TOPLEFT", container, "TOPLEFT", point.x * (tileSize + spacing), -point.y * (tileSize + spacing))
        elseif DecursiveForeverDB.growUp then
            tile:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", col * (tileSize + spacing), row * (tileSize + spacing))
        else
            tile:SetPoint("TOPLEFT", container, "TOPLEFT", col * (tileSize + spacing), -row * (tileSize + spacing))
        end
        end
    end

    local gridWidth = math.min(perRow, tileCount) * tileSize + math.max(0, math.min(perRow, tileCount) - 1) * spacing
    local gridHeight = math.ceil(tileCount / perRow) * tileSize + math.max(0, math.ceil(tileCount / perRow) - 1) * spacing
    if DecursiveForeverDB.vertical then gridWidth, gridHeight = gridHeight, gridWidth end
    if syncedGrid then
        gridWidth = syncedGrid.width * (tileSize + spacing) - spacing
        gridHeight = syncedGrid.height * (tileSize + spacing) - spacing
    end
    container:SetSize(math.max(1, gridWidth), math.max(1, gridHeight))
    if grip then grip:SetShown(tileCount > 0 and DecursiveForeverDB.shown) end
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

local roleOrder = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local function UpdateUnits(force)
    if not initialized or InCombatLockdown() or not container or #rows < MAX_UNITS then return end

    local db = DecursiveForeverDB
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
        if db.sortMode == "Name" then record.sortKey = displayName:lower()
        elseif db.sortMode == "Role" then record.sortKey = roleOrder[role] or 4
        elseif db.sortMode == "Raid group" then record.sortKey = group or 99
        else record.sortKey = 0 end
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

    local raid = IsInRaid()
    local memberCount = IsInGroup() and math.min(GetNumGroupMembers(), 40) or 1
    local playerGroup = IsInGroup() and 1 or nil
    if raid then
        local guid = UnitGUID("player")
        playerGroup = nil
        for i = 1, memberCount do
            if guid and UnitGUID("raid" .. i) == guid then
                playerGroup = GetUnitGroup("raid" .. i, i)
                break
            end
        end
    end
    -- In normal mode preserve the player's actual raid index.
    if not raid or db.playerPosition ~= "Normal" then
        AddUnit("player", playerGroup, false, false)
    end
    if raid then
        for index = 1, memberCount do
            local unit = "raid" .. index
            local isSelf = db.playerPosition == "Normal" and UnitIsUnit(unit, "player")
            AddUnit(isSelf and "player" or unit, GetUnitGroup(unit, index), false, false)
        end
    else
        for index = 1, memberCount - 1 do
            local unit = "party" .. index
            AddUnit(unit, 1, false, false)
        end
    end

    if DecursiveForeverDB.includePets then
        AddUnit("pet", playerGroup, true, false)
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

    local function ManualOrder(a, b)
        if db.playerPosition ~= "Normal" and a.unit ~= b.unit then
            if a.unit == "player" then return db.playerPosition == "First" end
            if b.unit == "player" then return db.playerPosition == "Last" end
        end
        if db.reverseOrder then a, b = b, a end
        if a.priority ~= b.priority then return a.priority < b.priority end
        if a.sortKey ~= b.sortKey then return a.sortKey < b.sortKey end
        return a.sequence < b.sequence
    end

    local grid
    if db.syncDanders and type(DandersFrames_GetAllFrames) == "function" then
        local ok, result = pcall(ReadDandersGrid, members)
        if ok then grid = result end
    end
    if grid then
        for i, point in ipairs(grid.points) do
            members[i] = point.member
            point.member = nil
        end
    else
        table.sort(members, ManualOrder)
    end
    local layoutChanged = (grid == nil) ~= (syncedGrid == nil)
    if grid and syncedGrid then
        for i, point in ipairs(grid.points) do
            local old = syncedGrid.points[i]
            if not old or old.x ~= point.x or old.y ~= point.y then layoutChanged = true; break end
        end
    end
    syncedGrid = grid
    if not force and #members == activeUnitCount then
        local changed = false
        for i, member in ipairs(members) do
            local tile = rows[i]
            if tile.unit ~= member.unit or tile.memberGUID ~= member.guid or tile.memberClass ~= member.class
                or tile.emptyClickActions then changed = true; break end
        end
        if not changed then
            if layoutChanged then UpdateTileLayout() end
            return
        end
    end
    -- A stationary mouse does not fire OnEnter when its tile is rebound.
    if tileTooltip:IsShown() then tileTooltip:Hide() end
    local plan = BuildTileActionPlan()
    for index, tile in ipairs(rows) do
        local record = members[index]
        if record then
            local changedUnit = tile.unit ~= record.unit
            tile.unit, tile.memberGUID, tile.memberClass = record.unit, record.guid, record.class
            if changedUnit then tile:SetAttribute("unit", record.unit) end
            SetTileRangeState(tile, nil)
            ConfigureTileActions(tile, plan)
            if changedUnit then tile.auraContainer:SetUnit(record.unit) end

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
        elseif tile.unit then
            tile.unit, tile.memberGUID, tile.memberClass = nil, nil, nil
            tile:SetAttribute("unit", nil)
            ConfigureTileActions(tile, plan)
            SetTileRangeState(tile, nil)
            tile:Hide()
        end
    end
    UpdateTileLayout(#members)
    RefreshTileRanges()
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
        GameTooltip:AddLine("Drag to move. /dcf lock to lock.", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, MAX_UNITS do
        rows[i] = CreateTile(i)
        rows[i]:Hide()
    end
    grip:SetPoint("RIGHT", rows[1], "LEFT", 0, 0)
    UpdateTileLayout()

    container:ClearAllPoints()
    container:SetPoint(DecursiveForeverDB.point, UIParent, DecursiveForeverDB.point, DecursiveForeverDB.x, DecursiveForeverDB.y)
    container:SetMovable(true)
    container:SetAlpha(DecursiveForeverDB.alpha or 1)
    container:SetShown(DecursiveForeverDB.shown)
    container:SetScript("OnShow", RefreshTileRanges)
    container:SetScript("OnHide", ClearRangeTracking)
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
    if optionsPanel.tileSizeSlider:GetValue() ~= size then
        optionsPanel.settingSize = true
        optionsPanel.tileSizeSlider:SetValue(size)
        optionsPanel.settingSize = false
    end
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
    for _, binding in ipairs(GetTypeBindings()) do
        if binding.cureType ~= cureType and binding.choiceID == choiceID then
            Print("That click is already assigned to " .. binding.cureType .. ".")
            RefreshKeyDropdowns()
            return
        end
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
    panelContent:SetSize(610, 1340)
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
        if optionsPanel.settingSize then return end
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

    local priority = AddRuleField("Priority", "Prioritize first (comma-separated)", pets, "priority")
    local skip = AddRuleField("Skip", "Skip these units (comma-separated)", priority, "skip")
    local rulesHelp = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rulesHelp:SetPoint("TOPLEFT", skip, "BOTTOMLEFT", 0, -6)
    rulesHelp:SetWidth(460)
    rulesHelp:SetJustifyH("LEFT")
    rulesHelp:SetText("Example: role:TANK, role:HEALER. Hover over List help for all filters.")

    local applyRules = CreateFrame("Button", nil, panelContent, "UIPanelButtonTemplate")
    applyRules:SetSize(130, 24)
    applyRules:SetPoint("TOPLEFT", rulesHelp, "BOTTOMLEFT", 0, -10)
    applyRules:SetText("Apply unit lists")
    applyRules:SetScript("OnClick", ApplyUnitRules)

    local unitNote = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitNote:SetPoint("LEFT", applyRules, "RIGHT", 12, 0)
    unitNote:SetText("Unit changes apply out of combat.")

    local help = CreateFrame("Button", nil, panelContent, "UIPanelButtonTemplate")
    help:SetSize(90, 24)
    help:SetPoint("LEFT", unitNote, "RIGHT", 10, 0)
    help:SetText("List help")
    help:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Priority and Skip")
        for _, line in ipairs({
            "Separate entries with commas. Capitalisation does not matter.",
            "Priority uses the first matching entry. Skip removes a match.",
            "Names: Alex, Alex Smith or Alex-Realm if available.",
            "Class: class:PRIEST or class:PALADIN (use class tokens).",
            "Group: group:2 selects raid group 2. Parties use group:1.",
            "Role: role:TANK, role:HEALER, role:DAMAGER or role:NONE.",
            "Role filters depend on the roles reported by the game.",
            "For exact order, list names and set Player to Normal.",
        }) do GameTooltip:AddLine(line, 1, 1, 1) end
        GameTooltip:Show()
    end)
    help:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local heading = panelContent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", applyRules, "BOTTOMLEFT", 0, -22)
    heading:SetText("Layout & Sorting")
    local refreshers = {}
    local function Choice(key, label, values, x, y, labels)
        local button = CreateFrame("Button", nil, panelContent, "UIPanelButtonTemplate")
        button:SetSize(215, 26)
        button:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", x, y)
        local function index()
            for i, value in ipairs(values) do
                if value == DecursiveForeverDB[key] then return i end
            end
            return 1
        end
        local function Refresh()
            button:SetText(label .. ": " .. (labels or values)[index()])
        end
        refreshers[#refreshers + 1] = Refresh
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetScript("OnClick", function(_, mouse)
            if InCombatLockdown() then Print("Change layout outside combat.") return end
            local step = mouse == "RightButton" and -1 or 1
            DecursiveForeverDB[key] = values[(index() - 1 + step) % #values + 1]
            if key == "syncDanders" or (key == "perRow" and syncedGrid) or key == "sortMode" or key == "playerPosition" or key == "reverseOrder" then
                UpdateUnits()
            else
                UpdateTileLayout()
            end
            Refresh()
        end)
    end
    local counts, gaps = {}, {0}
    for i = 1, 20 do counts[i], gaps[i + 1] = i, i end
    Choice("sortMode", "Sort", {"Roster", "Role", "Name", "Raid group"}, 0, -12)
    Choice("playerPosition", "Player", {"First", "Normal", "Last"}, 225, -12)
    Choice("vertical", "Fill", {false, true}, 0, -44, {"Across", "Down / up"})
    Choice("growUp", "Grow", {false, true}, 225, -44, {"Down", "Up"})
    Choice("perRow", "Tiles per row / column", counts, 0, -76)
    Choice("spacing", "Gap (px)", gaps, 225, -76)
    Choice("reverseOrder", "Reverse order", {false, true}, 0, -108, {"Off", "On"})
    Choice("syncDanders", "Danders Frames sync", {false, true}, 225, -108, {"Off", "Auto"})
    local tip = panelContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    tip:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -144)
    tip:SetWidth(455)
    tip:SetJustifyH("LEFT")
    tip:SetText("Left-click for next, right-click for previous. Changes apply outside combat. Auto follows visible Danders Frames positions when all included players are shown. Skip and spacing still apply. Turn sync off to use manual sorting and layout.")

    optionsPanel:SetScript("OnShow", function()
        for _, refresh in ipairs(refreshers) do refresh() end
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
                if InCombatLockdown() then Print("Change visibility outside combat."); return end
                DecursiveForeverDB.shown = not DecursiveForeverDB.shown
                container:SetShown(DecursiveForeverDB.shown)
                grip:SetShown(DecursiveForeverDB.shown and activeUnitCount > 0)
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
    if not initialized then Print("Dispel tiles will load after combat."); return end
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
        spell = Trim(spell)
        if spell:lower() == "reset" then
            DecursiveForeverDB.spellOverrides[cureType] = nil
            ConfigureAllTileActions()
            Print("Restored automatic selection for " .. cureType .. ".")
            return
        end
        if not ValidOverride(cureType, spell) then
            Print("No verified " .. cureType .. " cure named " .. spell .. " in your spellbook.")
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
    if InCombatLockdown() and (command == "" or command == "hide" or command == "show" or command == "toggle"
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
        grip:SetShown(activeUnitCount > 0)
    elseif command == "toggle" or command == "" then
        DecursiveForeverDB.shown = not DecursiveForeverDB.shown
        container:SetShown(DecursiveForeverDB.shown)
        grip:SetShown(DecursiveForeverDB.shown and activeUnitCount > 0)
    elseif command == "lock" then
        DecursiveForeverDB.locked = true
        Print("Micro-frame group locked.")
    elseif command == "unlock" then
        DecursiveForeverDB.locked = false
        Print("Micro-frame group unlocked. Drag the small grip to move it.")
    elseif command == "rescan" then
        if InCombatLockdown() then
            pendingSpellScanAnnouncement = true
            Print("Spell rescan queued for the end of combat.")
            return
        end
        RescanAndApplySpells(true, true)
    elseif command == "spells" then
        local plan = (rows[1] and rows[1].unit and rows[1].rangeActions) or BuildTileActionPlan()
        for _, choice in ipairs(ACTION_CHOICES) do
            local action = plan[choice.modifier .. "type" .. choice.button]
            if action then
                Print(action.cureType .. " → " .. action.spell.name .. " (" .. choice.label .. ").")
            end
        end
    elseif command:match("^rows%s+") then
        local perRow = tonumber(command:match("^rows%s+(%d+)$"))
        if perRow and perRow >= 1 and perRow <= 20 then
            DecursiveForeverDB.perRow = perRow
            if syncedGrid then UpdateUnits() else UpdateTileLayout() end
        else
            Print("Usage: /dcf rows 1-20")
        end
    elseif command:match("^spacing%s+") then
        local spacing = tonumber(command:match("^spacing%s+(%d+)$"))
        if spacing and spacing >= 0 and spacing <= 20 then
            DecursiveForeverDB.spacing = spacing
            UpdateTileLayout()
        else
            Print("Usage: /dcf spacing 0-20")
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
            Print("Usage: /dcf alpha 0.1-1.0")
        end
    elseif command:match("^scale%s+") then
        local scale = tonumber(command:match("^scale%s+([%d%.]+)$"))
        if scale and scale >= 0.6 and scale <= 1.5 then
            DecursiveForeverDB.scale = scale
            container:SetScale(scale)
        else
            Print("Usage: /dcf scale 0.6 to 1.5")
        end
    else
        Print("Commands: /dcf toggle, /dcf options, /dcf spells, /dcf rescan, /dcf spell <type> <name>, /dcf rows, /dcf spacing, /dcf grow up|down, /dcf alpha, /dcf scale, /dcf lock, /dcf unlock")
    end
end

SLASH_DECURSIVEFOREVER1 = "/dcf"
SLASH_DECURSIVEFOREVER2 = "/decursiveforever"
SlashCmdList.DECURSIVEFOREVER = HandleSlashCommand

-- Merge events in the same frame, applying secure changes only after lockdown.
local updateQueued, needsScan, needsUnits = false, false, false
local function ScheduleUpdate(scan, units)
    if not initialized then return end
    needsScan = needsScan or scan
    needsUnits = needsUnits or units
    if updateQueued or InCombatLockdown() then return end
    updateQueued = true
    C_Timer.After(0, function()
        updateQueued = false
        if InCombatLockdown() then return end
        local rescan, rebuild = needsScan, needsUnits
        needsScan, needsUnits = false, false
        if rescan then RescanAndApplySpells(false, true, rebuild) end
        if rebuild then UpdateUnits(rescan) end
    end)
end

-- Headers can settle after the roster event. Coalesce a single delayed read.
local syncPending
local function QueueDandersSync()
    if syncPending or not initialized or not DecursiveForeverDB.syncDanders
        or not DandersFrames_GetAllFrames or InCombatLockdown() then return end
    syncPending = true
    C_Timer.After(0.25, function()
        syncPending = false
        if DecursiveForeverDB.syncDanders then ScheduleUpdate(false, true) end
    end)
end

local startAfterCombat = false
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("PLAYER_ROLES_ASSIGNED") then
    eventFrame:RegisterEvent("PLAYER_ROLES_ASSIGNED")
end
eventFrame:RegisterEvent("PLAYER_FOCUS_CHANGED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("SPELLS_CHANGED")
eventFrame:RegisterEvent("PLAYER_TALENT_UPDATE")
eventFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
eventFrame:RegisterEvent("UNIT_PET")
eventFrame:RegisterEvent("UNIT_AURA")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("ADDON_RESTRICTION_STATE_CHANGED") then
    eventFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
end
eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if (event == "ADDON_LOADED" and arg1 == ADDON_NAME)
        or (event == "PLAYER_REGEN_ENABLED" and startAfterCombat) then
        if InCombatLockdown() then startAfterCombat = true; return end
        startAfterCombat = false
        local _, class = UnitClass("player")
        if class == "WARLOCK" then eventFrame:RegisterUnitEvent("UNIT_HEALTH", "pet") end
        DecursiveForeverDB = DecursiveForeverDB or {}
        -- Preserve the saved anchor. The defaults below fill missing coordinates.
        DecursiveForeverDB.layoutVersion = DEFAULTS.layoutVersion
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
        if type(DecursiveForeverDB.spellOverrides) ~= "table" then DecursiveForeverDB.spellOverrides = {} end
        if type(DecursiveForeverDB.dispelKeys) ~= "table" then DecursiveForeverDB.dispelKeys = {} end
        NormalizeKeys()
        initialized = true
        RescanAndApplySpells(true, false, true)
        local framesOK, framesError = pcall(CreateFrames)
        if not framesOK then
            Print("The dispel tiles could not be created: " .. tostring(framesError))
        end
        if framesOK and type(DandersFrames) == "table" then
            -- Unit callbacks alone miss orientation and visibility changes.
            if type(hooksecurefunc) == "function" then
                for _, method in ipairs({"SetPartyOrientation", "SetRaidOrientation",
                    "UpdatePartyHeaderLayout", "UpdateRaidHeaderLayout", "UpdateRaidLayout_Now",
                    "UpdateHeaderVisibility", "UpdateRaidHeaderVisibility"}) do
                    if type(DandersFrames[method]) == "function" then
                        pcall(hooksecurefunc, DandersFrames, method, QueueDandersSync)
                    end
                end
            end
            if type(DandersFrames.RegisterCallback) == "function" then
                for _, name in ipairs({"OnFramesSorted", "OnProfileChanged", "OnTestModeChanged"}) do
                    pcall(DandersFrames.RegisterCallback, eventFrame, name, QueueDandersSync)
                end
            end
            QueueDandersSync()
        end
        local optionsOK, optionsError = pcall(CreateOptionsPanel)
        if not optionsOK then
            Print("The options panel could not be created: " .. tostring(optionsError))
        end
        local minimapOK, minimapError = pcall(CreateMinimapButton)
        if not minimapOK then
            Print("The minimap button could not be created: " .. tostring(minimapError))
        end
    elseif event == "UNIT_AURA" then
        HandleRangeAuraEvent(arg1) -- never inspect the potentially secret payload
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" or event == "PLAYER_REGEN_DISABLED" then
        if initialized then QueueRangeRestrictionRefresh() end
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
        ScheduleUpdate(true, true)
        QueueDandersSync()
    elseif event == "PLAYER_ROLES_ASSIGNED" or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_FOCUS_CHANGED" then
        ScheduleUpdate(false, true)
        QueueDandersSync()
    elseif event == "UNIT_HEALTH" and arg1 == "pet" then
        if not InCombatLockdown() and (UnitExists("pet") and UnitIsDead("pet") or false) ~= lastPetDead then
            ScheduleUpdate(true, false)
        end
    elseif event == "UNIT_PET" then
        ScheduleUpdate(arg1 == "player", true)
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or (event == "PLAYER_SPECIALIZATION_CHANGED" and (not arg1 or arg1 == "player")) then
        ScheduleUpdate(true, false)
    end
end)
