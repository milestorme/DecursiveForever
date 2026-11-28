local ADDON_NAME = ...

-- Decursive's original micro-unit frames are 20px squares, spaced 3px apart,
-- normally arranged ten across near the upper-right area of the screen.
local DEFAULTS = {
    shown = true,
    scale = 1,
    point = "TOPRIGHT",
    x = -260,
    y = -150,
    locked = false,
    perRow = 10,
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
}

local DEFAULT_MINIMAP_POSITION = 220
local MAX_UNITS = 81 -- 40 players + up to 40 pets + one focus unit.
local TILE_SIZE = 20
local GAP = 3
local rows = {}
local activeUnitCount = 0
local container
local grip
local initialized = false
local knownSpellsByType = {}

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
    return true, class, GetCurrentSpec(), found, book.count, book.relevant
end

local function GetSpellForType(cureType)
    local override = DecursiveForeverDB.spellOverrides and DecursiveForeverDB.spellOverrides[cureType]
    if override and override ~= "" then return { name = override } end
    return knownSpellsByType[cureType]
end

local function GetDefaultLeftSpell()
    for _, cureType in ipairs(DEFAULT_LEFT_PRIORITY) do
        local spell = GetSpellForType(cureType)
        if spell and spell.name then return spell, cureType end
    end
end

local function ConfigureTileActions(tile)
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

local function RescanAndApplySpells(announce)
    local success, class, spec, found, scannedCount, relevantSpells = DetectCureSpells()
    if not success then return false end
    ConfigureAllTileActions()

    if announce then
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
    end
    return true
end

local function CreateAuraButton(button)
    button:SetSize(16, 16)
    button:EnableMouse(false)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(button)
    button:SetIcon(icon)

    local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cooldown:SetAllPoints(button)
    button:SetDurationCooldown(cooldown)

    local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
    button:SetApplicationCount(count, {})

    local dispelType = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dispelType:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    button:SetDispelTypeText(dispelType, {
        showWhenHarmful = true,
        showWhenHelpful = false,
    })
end

local function CreateTile(index)
    local tile = CreateFrame("Button", nil, container, "SecureActionButtonTemplate,BackdropTemplate")
    tile:SetSize(TILE_SIZE, TILE_SIZE)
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
    aura:AddAuraGroup("playerDispellable", "HARMFUL|RAID_PLAYER_DISPELLABLE", {
        maxFrameCount = 1,
        initializeFrame = CreateAuraButton,
    })

    tile.auraContainer = aura
    tile.index = index
    tile:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetUnit(self.unit or "player")
        GameTooltip:AddLine("Decursive cure clicks", 0.3, 0.8, 1)
        local primarySpell, primaryType = GetDefaultLeftSpell()
        if primarySpell then
            GameTooltip:AddLine("Left click — primary " .. primaryType .. " cure: " .. primarySpell.name, 1, 0.85, 0.2)
        end
        for _, binding in ipairs(GetTypeBindings()) do
            local spell = GetSpellForType(binding.cureType)
            if spell then
                local click = binding.label or (({ ["1"] = "Left", ["2"] = "Right", ["3"] = "Middle" })[binding.button] .. " click")
                GameTooltip:AddLine(click .. " — " .. binding.cureType .. ": " .. spell.name, 1, 0.85, 0.2)
            end
        end
        GameTooltip:Show()
    end)
    tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
    tile:SetScript("OnShow", function(self)
        if self.unit then
            self.auraContainer:SetUnit(self.unit)
        end
    end)

    return tile
end

local function UpdateTileLayout(activeCount)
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
            tile:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", col * (TILE_SIZE + spacing), row * (TILE_SIZE + spacing))
        else
            tile:SetPoint("TOPLEFT", container, "TOPLEFT", col * (TILE_SIZE + spacing), -row * (TILE_SIZE + spacing))
        end
        end
    end

    local gridWidth = math.min(perRow, tileCount) * TILE_SIZE + math.max(0, math.min(perRow, tileCount) - 1) * spacing
    local gridHeight = math.ceil(tileCount / perRow) * TILE_SIZE + math.max(0, math.ceil(tileCount / perRow) - 1) * spacing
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
                tile:SetBackdropBorderColor(color.r, color.g, color.b, 1)
                tile.fill:SetColorTexture(color.r * 0.24, color.g * 0.24, color.b * 0.24, 0.95)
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
end

local function CreateFrames()
    container = CreateFrame("Frame", "DecursiveForeverMUFs", UIParent)
    container:SetSize(1, 1)
    container:SetScale(DecursiveForeverDB.scale)
    container:SetFrameStrata("MEDIUM")
    container:SetClampedToScreen(true)

    -- The small grip stays separate from the 20px secure unit buttons.
    grip = CreateFrame("Button", nil, container, "BackdropTemplate")
    grip:SetSize(8, 20)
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

local function SetUnitToggle(key, value, checkbox)
    if InCombatLockdown() then
        Print("Unit display settings can only be changed out of combat.")
        checkbox:SetChecked(DecursiveForeverDB[key])
        return
    end
    DecursiveForeverDB[key] = value and true or false
    UpdateUnits()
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
    optionsPanel:SetSize(640, 760)

    local title = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Decursive Forever")
    local subtitle = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    subtitle:SetText("Choose the click combination used for each dispel type. Changes apply immediately out of combat.")

    local header = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -22)
    header:SetText("Dispel type")
    local keyHeader = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    keyHeader:SetPoint("LEFT", header, "LEFT", 220, 0)
    keyHeader:SetText("Click combination")

    for index, cureType in ipairs(CURE_TYPES) do
        local label = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -10 - (index - 1) * 38)
        label:SetText(cureType)

        local menu = CreateFrame("Frame", "DecursiveForeverKeyMenu" .. cureType, optionsPanel, "UIDropDownMenuTemplate")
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

    local reset = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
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

    local note = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -12)
    note:SetText("Left click remains the primary known cure when no cure type is assigned to left click.")

    local unitsHeader = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    unitsHeader:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -24)
    unitsHeader:SetText("Unit controls")
    local unitsHelp = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitsHelp:SetPoint("TOPLEFT", unitsHeader, "BOTTOMLEFT", 0, -6)
    unitsHelp:SetText("Choose extra units and prioritize or skip by name, class, group, or role.")

    local pets = CreateFrame("CheckButton", "DecursiveForeverIncludePets", optionsPanel, "InterfaceOptionsCheckButtonTemplate")
    pets:SetPoint("TOPLEFT", unitsHelp, "BOTTOMLEFT", -4, -10)
    pets.Text:SetText("Include friendly pets")
    pets:SetScript("OnClick", function(self) SetUnitToggle("includePets", self:GetChecked(), self) end)
    optionsPanel.unitControls.pets = pets

    local focus = CreateFrame("CheckButton", "DecursiveForeverIncludeFocus", optionsPanel, "InterfaceOptionsCheckButtonTemplate")
    focus:SetPoint("LEFT", pets, "RIGHT", 180, 0)
    focus.Text:SetText("Include friendly focus")
    focus:SetScript("OnClick", function(self) SetUnitToggle("includeFocus", self:GetChecked(), self) end)
    optionsPanel.unitControls.focus = focus

    local function AddRuleField(name, labelText, anchor, controlKey)
        local label = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -12)
        label:SetText(labelText)
        local edit = CreateFrame("EditBox", "DecursiveForever" .. name .. "Rules", optionsPanel, "InputBoxTemplate")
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
    local rulesHelp = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rulesHelp:SetPoint("TOPLEFT", skip, "BOTTOMLEFT", 0, -6)
    rulesHelp:SetWidth(580)
    rulesHelp:SetJustifyH("LEFT")
    rulesHelp:SetText("Examples: Alex, Alex-Realm, class:PRIEST, group:2, role:TANK. Separate entries with commas.")

    local applyRules = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
    applyRules:SetSize(130, 24)
    applyRules:SetPoint("TOPLEFT", rulesHelp, "BOTTOMLEFT", 0, -10)
    applyRules:SetText("Apply unit lists")
    applyRules:SetScript("OnClick", ApplyUnitRules)

    local unitNote = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    unitNote:SetPoint("LEFT", applyRules, "RIGHT", 12, 0)
    unitNote:SetText("Unit changes apply out of combat.")

    optionsPanel:SetScript("OnShow", function()
        RefreshKeyDropdowns()
        RefreshUnitControls()
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(optionsPanel, optionsPanel.name)
        Settings.RegisterAddOnCategory(category)
        optionsPanel.category = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(optionsPanel)
    end
    RefreshKeyDropdowns()
    RefreshUnitControls()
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
        for key, value in pairs(DEFAULTS) do
            if DecursiveForeverDB[key] == nil then DecursiveForeverDB[key] = value end
        end
        DecursiveForeverDB.spellOverrides = DecursiveForeverDB.spellOverrides or {}
        DecursiveForeverDB.dispelKeys = DecursiveForeverDB.dispelKeys or {}
        initialized = true
        RescanAndApplySpells(true)
        CreateFrames()
        CreateOptionsPanel()
        CreateMinimapButton()
    elseif event == "PLAYER_REGEN_ENABLED" then
        RescanAndApplySpells(false)
        UpdateUnits()
    elseif event == "GROUP_ROSTER_UPDATE" then
        UpdateUnits()
    elseif event == "PLAYER_FOCUS_CHANGED" then
        UpdateUnits()
    elseif event == "UNIT_PET" then
        if arg1 == "player" then RescanAndApplySpells(false) end
        UpdateUnits()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or (event == "PLAYER_SPECIALIZATION_CHANGED" and (not arg1 or arg1 == "player")) then
        RescanAndApplySpells(false)
    end
end)
