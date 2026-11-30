local _, ns = ...

-- Text around the minimap: a row above it like the chat's tabs, with the
-- zone name on the left and player coordinates on the right; over the map,
-- the clock (HH:MM, local time) bottom left and durability bottom right.
-- Clicking the clock opens the calendar.
-- Outlined, since it's drawn over the map and the world. Same size as the
-- tracking bar text. A small envelope icon in the top right corner shows while there's
-- unread mail.
--
-- Durability is the most worn equipped item's, in %: white when fine,
-- through yellow to orange at 20%, red once anything is broken. Hovering it
-- lists every slot.

local TEXT_SIZE = 12 -- matches the XP bar
local INSET = 4 -- UI units from the map's edges
local ROW_HEIGHT = 20 -- UI units: the zone row above the map, like the chat's tab row
local MAIL_PIXELS = 18 -- mail icon size, 1px border included
local MAIL_ICON = [[Interface\Icons\INV_Letter_15]]
local COORDS_INTERVAL = 0.2 -- seconds between coordinate updates
local CLOCK_INTERVAL = 1

-- Zone name colours by PvP type, like Blizzard's minimap zone text.
local ZONE_COLORS = {
	sanctuary = { 0.41, 0.8, 0.94 },
	arena = { 1, 0.1, 0.1 },
	combat = { 1, 0.1, 0.1 },
	friendly = { 0.1, 1, 0.1 },
	hostile = { 1, 0.1, 0.1 },
	contested = { 1, 0.7, 0 },
}
local ZONE_DEFAULT = { 1, 0.9, 0.7 }

-- Durability colour stops, highest % first; between two, the colour blends.
local DURABILITY_STOPS = {
	{ 100, { 1, 1, 1 } },
	{ 50, { 1, 0.85, 0.2 } },
	{ 20, { 1, 0.5, 0.1 } },
}
local DURABILITY_BROKEN = { 1, 0.15, 0.15 }

-- Slots that can have durability, in paper doll order, with their names.
local DURABILITY_SLOTS = {
	{ INVSLOT_HEAD, HEADSLOT }, { INVSLOT_SHOULDER, SHOULDERSLOT },
	{ INVSLOT_CHEST, CHESTSLOT }, { INVSLOT_WRIST, WRISTSLOT },
	{ INVSLOT_HAND, HANDSSLOT }, { INVSLOT_WAIST, WAISTSLOT },
	{ INVSLOT_LEGS, LEGSSLOT }, { INVSLOT_FEET, FEETSLOT },
	{ INVSLOT_MAINHAND, MAINHANDSLOT }, { INVSLOT_OFFHAND, SECONDARYHANDSLOT },
	{ INVSLOT_RANGED, RANGEDSLOT },
}

-- Above the map, inside the holder.
local overlay = CreateFrame('Frame', nil, ns.minimap)
overlay:SetAllPoints(Minimap)

local function Text()
	local fs = ns.CreateText(overlay, TEXT_SIZE, 'semibold', 'OUTLINE')
	fs:SetWordWrap(false)
	return fs
end

-- The row sits on the holder's top edge (the border's), like the damage
-- meter's title row beside it (meters/damagemeter.lua); its height is
-- snapped in PlaceMail.
local coords = Text()
coords:SetPoint('BOTTOMRIGHT', ns.minimap, 'TOPRIGHT', -INSET, 0)

local zone = Text()
zone:SetPoint('BOTTOMLEFT', ns.minimap, 'TOPLEFT', INSET, 0)
zone:SetPoint('RIGHT', coords, 'LEFT', -INSET, 0)
zone:SetJustifyH('LEFT')

local clock = Text()
clock:SetPoint('BOTTOMLEFT', INSET, INSET)

-- Takes the mouse over the text only, like the durability below.
local clockButton = CreateFrame('Button', nil, overlay)
clockButton:SetAllPoints(clock)
clockButton:SetScript('OnClick', function()
	if ToggleCalendar then
		ToggleCalendar()
	else
		C_AddOns.LoadAddOn('Blizzard_Calendar')
		if Calendar_Toggle then Calendar_Toggle() end
	end
end)

local durability = Text()
durability:SetPoint('BOTTOMRIGHT', -INSET, INSET)

-- Takes the mouse over the text only, so the map around it stays clickable.
local durabilityHover = CreateFrame('Frame', nil, overlay)
durabilityHover:SetAllPoints(durability)
durabilityHover:EnableMouse(true)

-- Mail: icon in a 1px black border, 1px in from the map's top right corner.
-- Hover lists the latest senders, like Blizzard's mail icon.
local mail = CreateFrame('Frame', nil, overlay)
mail:Hide()
mail:EnableMouse(true)

local mailBorder = mail:CreateTexture(nil, 'BACKGROUND')
mailBorder:SetAllPoints()
mailBorder:SetColorTexture(0, 0, 0, 1)

local mailIcon = mail:CreateTexture(nil, 'ARTWORK')
mailIcon:SetTexture(MAIL_ICON)
mailIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

local function PlaceMail()
	local rowHeight = ns.Snap(overlay, ROW_HEIGHT)
	zone:SetHeight(rowHeight)
	coords:SetHeight(rowHeight)

	local px = ns.Pixels(mail, 1)
	mail:SetSize(MAIL_PIXELS * px, MAIL_PIXELS * px)
	mail:ClearAllPoints()
	mail:SetPoint('TOPRIGHT', overlay, 'TOPRIGHT', -px, -px)
	mailIcon:ClearAllPoints()
	mailIcon:SetPoint('TOPLEFT', px, -px)
	mailIcon:SetPoint('BOTTOMRIGHT', -px, px)
end

local function UpdateMail()
	mail:SetShown(HasNewMail())
end

mail:SetScript('OnEnter', function(self)
	GameTooltip:SetOwner(self, 'ANCHOR_BOTTOMLEFT')
	local senders = { GetLatestThreeSenders() }
	if #senders > 0 then
		GameTooltip:SetText(HAVE_MAIL_FROM or 'Unread mail from:')
		for _, sender in ipairs(senders) do
			GameTooltip:AddLine(sender, 1, 1, 1)
		end
	else
		GameTooltip:SetText(HAVE_MAIL or 'You have unread mail')
	end
	GameTooltip:Show()
end)
mail:SetScript('OnLeave', GameTooltip_Hide)

local function UpdateZone()
	zone:SetText(GetMinimapZoneText() or '')
	local pvpType = GetZonePVPInfo and GetZonePVPInfo()
	zone:SetTextColor(unpack(ZONE_COLORS[pvpType] or ZONE_DEFAULT))
end

local function UpdateClock()
	clock:SetText(date('%H:%M'))
end

-- Blank where the map has no position for you (most instances).
local function UpdateCoords()
	local mapID = C_Map.GetBestMapForUnit('player')
	local position = mapID and C_Map.GetPlayerMapPosition(mapID, 'player')
	if position then
		local x, y = position:GetXY()
		if x and y and not (issecretvalue and (issecretvalue(x) or issecretvalue(y))) and (x > 0 or y > 0) then
			coords:SetFormattedText('%.1f, %.1f', x * 100, y * 100)
			return
		end
	end
	coords:SetText('')
end

local function DurabilityColor(percent)
	for i = 1, #DURABILITY_STOPS - 1 do
		local high, low = DURABILITY_STOPS[i], DURABILITY_STOPS[i + 1]
		if percent >= low[1] then
			local t = (percent - low[1]) / (high[1] - low[1])
			local a, b = low[2], high[2]
			return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
		end
	end
	return unpack(DURABILITY_STOPS[#DURABILITY_STOPS][2])
end

local function SlotColor(current, maximum)
	if current == 0 then
		return unpack(DURABILITY_BROKEN)
	end
	return DurabilityColor(math.floor(current / maximum * 100))
end

durabilityHover:SetScript('OnEnter', function(self)
	GameTooltip:SetOwner(self, 'ANCHOR_TOP')
	GameTooltip:SetText(DURABILITY or 'Durability')
	for _, slot in ipairs(DURABILITY_SLOTS) do
		local current, maximum
		if slot[1] then -- the ranged slot constant may be missing
			current, maximum = GetInventoryItemDurability(slot[1])
		end
		if current and maximum and maximum > 0 then
			local r, g, b = SlotColor(current, maximum)
			GameTooltip:AddDoubleLine(slot[2], string.format('%d%%', math.floor(current / maximum * 100)), 1, 1, 1, r, g, b)
		end
	end
	GameTooltip:Show()
end)
durabilityHover:SetScript('OnLeave', GameTooltip_Hide)

-- Blank when nothing equipped has durability.
local function UpdateDurability()
	local lowest, broken
	for slot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
		local current, maximum = GetInventoryItemDurability(slot)
		if current and maximum and maximum > 0 then
			lowest = math.min(lowest or 1, current / maximum)
			broken = broken or current == 0
		end
	end
	if not lowest then
		durability:SetText('')
		return
	end
	local percent = math.floor(lowest * 100)
	durability:SetFormattedText('%d%%', percent)
	if GameTooltip:IsOwned(durabilityHover) then
		durabilityHover:GetScript('OnEnter')(durabilityHover)
	end
	if broken then
		durability:SetTextColor(unpack(DURABILITY_BROKEN))
	else
		durability:SetTextColor(DurabilityColor(percent))
	end
end

local sinceCoords, sinceClock = COORDS_INTERVAL, CLOCK_INTERVAL
overlay:SetScript('OnUpdate', function(_, elapsed)
	sinceCoords = sinceCoords + elapsed
	sinceClock = sinceClock + elapsed
	if sinceCoords >= COORDS_INTERVAL then
		sinceCoords = 0
		UpdateCoords()
	end
	if sinceClock >= CLOCK_INTERVAL then
		sinceClock = 0
		UpdateClock()
	end
end)

overlay:RegisterEvent('PLAYER_LOGIN')
overlay:RegisterEvent('PLAYER_ENTERING_WORLD')
overlay:RegisterEvent('ZONE_CHANGED')
overlay:RegisterEvent('ZONE_CHANGED_INDOORS')
overlay:RegisterEvent('ZONE_CHANGED_NEW_AREA')
overlay:RegisterEvent('UPDATE_PENDING_MAIL')
overlay:RegisterEvent('UPDATE_INVENTORY_DURABILITY')
overlay:RegisterEvent('PLAYER_EQUIPMENT_CHANGED')
overlay:RegisterEvent('UI_SCALE_CHANGED')
overlay:RegisterEvent('DISPLAY_SIZE_CHANGED')
overlay:SetScript('OnEvent', function(_, event)
	if event == 'UPDATE_PENDING_MAIL' then
		UpdateMail()
		return
	elseif event == 'UPDATE_INVENTORY_DURABILITY' or event == 'PLAYER_EQUIPMENT_CHANGED' then
		UpdateDurability()
		return
	end
	-- The map is re-parented into the holder at login; stay above it.
	overlay:SetFrameLevel(Minimap:GetFrameLevel() + 5)
	PlaceMail()
	UpdateMail()
	UpdateZone()
	UpdateDurability()
end)
