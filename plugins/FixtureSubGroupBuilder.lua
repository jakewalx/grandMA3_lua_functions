local pluginName, componentName, signalTable, my_handle = select(1,...), select(2,...), select(3,...), select(4,...)

-- ===========================================================================
-- FixtureSubGroupBuilder
--
-- Asks which fixture type you're working with (from a short numbered list),
-- then for a first and last fixture ID. For every fixture ID in that range it
-- selects ALL of that fixture's addressable pixel/sub-instances (across every
-- named pixel group the type has -- e.g. Beams + Auras) and stores them as a
-- single Group (next free slot), named "<Fixture type> <FixtureID>".
--
-- Addressing used: Fixture <id>.<pixelGroupIndex>.<subIndex>, e.g.
-- Fixture 5.1.1 Thru .1.7 selects Beam Pixel 1..7 of fixture 5 (the Thru
-- side drops the repeated fixture id, keeping the leading dot).
--
-- Fixture type table below is built from the DMXChannels editor layouts for:
--   MAC Aura XIP   (FixtureType 93, Mode 4 'Ludicrous')
--   MAC One        (FixtureType 17, Mode 3 'Ludicrous')
--   JDC2 IP V2     (FixtureType 55, Mode 5 'M5 Pixel (85ch)')
--   PIXEL LINE IP (STROBE 3 IP) (FixtureType 56, Mode 9 '68DMX')
--   GLP JDC1       (FixtureType 99, Mode 3 'SPix (68CH)')
--   Color Strike M (FixtureType 98, Mode 2 '74Ch Mode')
--   COLORado PXL Bar 16    (FixtureType 73, Mode 3 'Single Control: Standard Mode 84ch')
--   Impression X4 Bar 20   (FixtureType 44, Mode 7 'Single Pixel')
-- Add more entries to FIXTURE_TYPES to support additional fixture types.
-- ===========================================================================

local MAX_FIXTURE_RANGE = 200

local FIXTURE_TYPES = {
    {
        key = "mac_aura_xip",
        menuLabel = "MAC Aura XIP (FixtureType 93, Mode 4 'Ludicrous')",
        nameLabel = "MAC Aura XIP",
        pixelGroups = {
            { name = "Beams", groupIndex = 1, count = 7 },
            { name = "Auras", groupIndex = 2, count = 12 },
        },
    },
    {
        key = "mac_one",
        menuLabel = "MAC One (FixtureType 17, Mode 3 'Ludicrous')",
        nameLabel = "MAC One",
        pixelGroups = {
            { name = "Backlights", groupIndex = 2, count = 24 },
        },
    },
    {
        key = "jdc2_ip_v2",
        menuLabel = "JDC2 IP V2 (FixtureType 55, Mode 5 'M5 Pixel (85ch)')",
        nameLabel = "JDC2 IP V2",
        pixelGroups = {
            { name = "Base", groupIndex = 1, count = 36 },
        },
    },
    {
        key = "pixel_line_ip",
        menuLabel = "PIXEL LINE IP (STROBE 3 IP) (FixtureType 56, Mode 9 '68DMX')",
        nameLabel = "PIXEL LINE IP",
        pixelGroups = {
            { name = "Body", groupIndex = 1, count = 32 },
        },
    },
    {
        key = "glp_jdc1",
        menuLabel = "GLP JDC1 (FixtureType 99, Mode 3 'SPix (68CH)')",
        nameLabel = "GLP JDC1",
        pixelGroups = {
            { name = "Main Plate", groupIndex = 1, count = 12 },
            { name = "Main Beam", groupIndex = 2, count = 12 },
        },
    },
    {
        key = "color_strike_m",
        menuLabel = "Color Strike M (FixtureType 98, Mode 2 '74Ch Mode')",
        nameLabel = "Color Strike M",
        pixelGroups = {
            { name = "Plate", groupIndex = 1, count = 14 },
            { name = "Beam", groupIndex = 2, count = 28 },
        },
    },
    {
        key = "pxl_bar_16",
        menuLabel = "COLORado PXL Bar 16 (FixtureType 73, Mode 3 'Single Control: Standard Mode 84ch')",
        nameLabel = "PXL Bar 16",
        pixelGroups = {
            { name = "Zoom 1 Beams", groupIndex = 1, count = 8 },
            { name = "Zoom 2 Beams", groupIndex = 2, count = 8 },
        },
    },
    {
        key = "impression_x4_bar_20",
        menuLabel = "Impression X4 Bar 20 (FixtureType 44, Mode 7 'Single Pixel')",
        nameLabel = "Impression X4 Bar 20",
        pixelGroups = {
            { name = "Body Single Pixel", groupIndex = 1, count = 20 },
        },
    },
}

-- ===== Helpers =====

local function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function SafeTextInput(title, value)
    local attempts = {
        function() return TextInput(title, value, 0, 0) end,
        function() return TextInput(title, value) end,
        function() return TextInput(title) end,
    }
    for _, attempt in ipairs(attempts) do
        local ok, result = pcall(attempt)
        if ok then
            return result
        end
    end
    return nil
end

local function SafeConfirm(message)
    local attempts = {
        function() return Confirm(message, "Yes", "No") end,
        function() return Confirm(message) end,
    }
    for _, attempt in ipairs(attempts) do
        local ok, result = pcall(attempt)
        if ok then
            return result
        end
    end
    return true -- fall through and proceed if Confirm() isn't available
end

local function PrintFixtureTypeMenu()
    Printf(tostring(pluginName) .. ": choose a fixture type by number:")
    for i, ft in ipairs(FIXTURE_TYPES) do
        Printf(string.format("  %d) %s", i, ft.menuLabel))
    end
end

local function AskFixtureTypeIndex()
    PrintFixtureTypeMenu()
    local value = SafeTextInput("Fixture type number (see list above)", "1")
    if value == nil then
        return nil
    end
    local n = tonumber(value)
    if n == nil then
        return nil
    end
    n = math.floor(n)
    if FIXTURE_TYPES[n] == nil then
        return nil
    end
    return n
end

local function AskFixtureID(title, default)
    local value = SafeTextInput(title, default or "")
    if value == nil or Trim(tostring(value)) == "" then
        return nil
    end
    local n = tonumber(value)
    if n == nil then
        return nil
    end
    n = math.floor(n)
    if n < 1 then
        return nil
    end
    return n
end

-- Builds the full "Fixture ..." command line selecting every pixel/sub
-- instance of a single fixture, across all of the type's pixel groups.
local function BuildFixtureSelection(fixtureID, fixtureType)
    local parts = {}
    for _, pg in ipairs(fixtureType.pixelGroups) do
        if pg.count <= 1 then
            parts[#parts + 1] = string.format("Fixture %d.%d.1", fixtureID, pg.groupIndex)
        else
            parts[#parts + 1] = string.format(
                "Fixture %d.%d.1 Thru .%d.%d",
                fixtureID, pg.groupIndex, pg.groupIndex, pg.count
            )
        end
    end
    return table.concat(parts, " + ")
end

-- ===== Entry points =====

function Main(display_handle, args)
    local typeIndex = AskFixtureTypeIndex()
    if typeIndex == nil then
        Printf(tostring(pluginName) .. ": cancelled -- no valid fixture type chosen")
        return
    end
    local fixtureType = FIXTURE_TYPES[typeIndex]

    local firstID = AskFixtureID(fixtureType.menuLabel .. " -- first fixture ID", "1")
    if firstID == nil then
        Printf(tostring(pluginName) .. ": cancelled -- no first fixture ID given")
        return
    end

    local lastID = AskFixtureID(fixtureType.menuLabel .. " -- last fixture ID", tostring(firstID))
    if lastID == nil then
        Printf(tostring(pluginName) .. ": cancelled -- no last fixture ID given")
        return
    end

    if lastID < firstID then
        firstID, lastID = lastID, firstID
    end

    local count = lastID - firstID + 1
    if count > MAX_FIXTURE_RANGE then
        ErrPrintf(string.format(
            "%s: range of %d fixtures exceeds the safety limit of %d -- aborting",
            tostring(pluginName), count, MAX_FIXTURE_RANGE
        ))
        return
    end

    local proceed = SafeConfirm(string.format(
        "Store %d group(s) -- one per fixture, all %s sub-instances -- for fixtures %d thru %d?",
        count, fixtureType.nameLabel, firstID, lastID
    ))
    if proceed == false then
        Printf(tostring(pluginName) .. ": cancelled by user")
        return
    end

    Cmd("ClearAll")

    for id = firstID, lastID do
        local selection = BuildFixtureSelection(id, fixtureType)
        local name = fixtureType.nameLabel .. " " .. id

        Cmd(selection)
        Cmd(string.format('Store Group "%s" /nc', name))

        Printf(string.format('%s: stored group "%s" (fixture %d)', tostring(pluginName), name, id))
    end

    Cmd("ClearAll")
    Printf(string.format("%s: done -- stored %d group(s).", tostring(pluginName), count))
end

function Cleanup()
end

function Execute(type, ...)
end

return Main, Cleanup, Execute
