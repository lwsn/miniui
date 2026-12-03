local _, ns = ...

-- Blizzard windows can be dragged by their body or title bar. Positions
-- aren't kept: a moved window goes back to Blizzard's place when it closes,
-- and SetUserPlaced(false) keeps the client from saving it in its layout
-- cache.
--
-- Blizzard lines up its panels again whenever one opens
-- (UpdateUIPanelPositions) and the bags whenever they change
-- (UpdateContainerFrameAnchors); a moved window is put back where it was
-- dragged after either.
--
-- Protected windows can't move in combat; dragging one then does nothing.
-- Windows that load on demand are set up when their addon loads.

local WINDOWS = {
	'CharacterFrame', 'FriendsFrame', 'GossipFrame', 'QuestFrame', 'MerchantFrame',
	'MailFrame', 'OpenMailFrame', 'BankFrame', 'TradeFrame', 'TaxiFrame', 'PetStableFrame',
	'DressUpFrame', 'ItemTextFrame', 'TabardFrame', 'GuildRegistrarFrame', 'PetitionFrame',
	'LootFrame', 'ContainerFrameCombinedBags', 'WorldMapFrame', 'QuestLogPopupDetailFrame',
	'GameMenuFrame', 'SettingsPanel', 'AddonList', 'HelpFrame', 'LFGParentFrame', 'PVEFrame',
	'SocialUIFrame', 'LegacySystemFrame', 'ChatConfigFrame', 'ChannelFrame', 'FlightMapFrame',
	'StableFrame', 'ModelPreviewFrame', 'PVPMatchScoreboard', 'WorldStateScoreFrame',
	-- load on demand
	'ClassTrainerFrame', 'ProfessionsFrame', 'ProfessionsBookFrame', 'PlayerSpellsFrame',
	'InspectFrame', 'AuctionHouseFrame', 'MacroFrame', 'CommunitiesFrame', 'CollectionsJournal',
	'EncounterJournal', 'AchievementFrame', 'ItemSocketingFrame', 'GuildBankFrame',
	'CalendarFrame', 'CooldownViewerSettings', 'TimeManagerFrame', 'GuildControlUI',
	'WardrobeFrame', 'TransmogFrame', 'QuickKeybindFrame', 'ClickBindingFrame',
}

-- Windows whose tabs are full-size frames of their own, covering the window
-- and taking the mouse, each with its own title bar. They drag the window.
local PANES = {
	LFGParentFrame = { 'LFGListingFrame', 'LFGBrowseFrame', 'LFGWhoListFrame' },
}

local moved = {} -- frame -> { left, top } while moved and shown
local pending = false -- set up skipped in combat

local function Locked(frame)
	return InCombatLockdown() and frame:IsProtected()
end

local function Place(frame)
	local pos = moved[frame]
	if not pos or frame.miniuiDragging or Locked(frame) then return end
	frame:ClearAllPoints()
	frame:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', pos[1], pos[2])
end

local function SavePoints(frame)
	local points = {}
	for i = 1, frame:GetNumPoints() do
		points[i] = { frame:GetPoint(i) }
	end
	frame.miniuiOrigin = points
end

local function RestorePoints(frame)
	local points = frame.miniuiOrigin
	frame.miniuiOrigin = nil
	if not points or Locked(frame) then return end
	frame:ClearAllPoints()
	for _, point in ipairs(points) do
		frame:SetPoint(unpack(point))
	end
end

local function StartDrag(frame, button)
	if button ~= 'LeftButton' or Locked(frame) then return end
	if frame.IsMaximized and frame:IsMaximized() then return end -- full-screen map
	if not moved[frame] then
		SavePoints(frame)
	end
	frame.miniuiClamped = frame:IsClampedToScreen()
	frame:SetClampedToScreen(true)
	frame.miniuiDragging = true
	frame:StartMoving()
end

local function StopDrag(frame)
	if not frame.miniuiDragging then return end
	frame.miniuiDragging = nil
	frame:StopMovingOrSizing()
	frame:SetUserPlaced(false)
	if not Locked(frame) then
		frame:SetClampedToScreen(frame.miniuiClamped)
	end
	local left, top = frame:GetLeft(), frame:GetTop()
	if left and top then
		moved[frame] = { left, top }
	end
end

local function OnHide(frame)
	if frame.miniuiDragging then
		StopDrag(frame)
	end
	if moved[frame] then
		moved[frame] = nil
		RestorePoints(frame)
	end
end

local function Setup(name)
	local frame = _G[name]
	if type(frame) ~= 'table' or frame.miniuiMovable then return end
	if frame.IsForbidden and frame:IsForbidden() then return end
	if Locked(frame) then
		pending = true
		return
	end
	frame.miniuiMovable = true
	frame:SetMovable(true)

	local down = function(_, button) StartDrag(frame, button) end
	local up = function() StopDrag(frame) end
	local function Hook(handle)
		if not (handle and handle.HookScript) then return end
		if handle ~= frame then
			handle:EnableMouse(true)
		end
		handle:HookScript('OnMouseDown', down)
		handle:HookScript('OnMouseUp', up)
	end
	-- Newer windows have a title bar (or header) on top that takes the mouse.
	-- Only the title bar: the world map's BorderFrame covers the whole map.
	local border = frame.BorderFrame
	Hook(frame)
	Hook(frame.TitleContainer)
	Hook(border and border.TitleContainer)
	Hook(frame.Header)
	local titles = { frame.TitleContainer }
	for _, paneName in ipairs(PANES[name] or {}) do
		local pane = _G[paneName]
		if type(pane) == 'table' then
			Hook(pane)
			Hook(pane.TitleContainer)
			titles[#titles + 1] = pane.TitleContainer
		end
	end
	frame:HookScript('OnHide', OnHide)

	-- A title bar that now takes the mouse may cover the close button.
	local close = frame.CloseButton or frame.ClosePanelButton or _G[name .. 'CloseButton']
	if close and not close:IsProtected() then
		for _, title in ipairs(titles) do
			if close:GetFrameLevel() <= title:GetFrameLevel() then
				close:SetFrameLevel(title:GetFrameLevel() + 2)
			end
		end
	end
end

local function SetupAll()
	pending = false
	for _, name in ipairs(WINDOWS) do
		Setup(name)
	end
end

local function PlaceAll()
	for frame in pairs(moved) do
		if frame:IsShown() then
			Place(frame)
		end
	end
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:RegisterEvent('ADDON_LOADED')
events:RegisterEvent('PLAYER_REGEN_ENABLED')
events:SetScript('OnEvent', function(_, event)
	if event == 'PLAYER_REGEN_ENABLED' then
		if pending then
			SetupAll()
		end
		return
	end
	if event == 'PLAYER_LOGIN' then
		if UpdateUIPanelPositions then
			hooksecurefunc('UpdateUIPanelPositions', PlaceAll)
		end
		if UpdateContainerFrameAnchors then
			hooksecurefunc('UpdateContainerFrameAnchors', PlaceAll)
		end
	end
	SetupAll()
end)
