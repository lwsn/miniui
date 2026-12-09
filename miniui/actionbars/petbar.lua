local _, ns = ...

-- Pet bar and leave-vehicle button, at the bottom of the stack under action
-- bar 1: below the cooldown timeline (actionbars/cooldowns.lua), the
-- target frame and its cast bar's room (unitframes/spawn.lua, style.lua),
-- 1px gaps, shown only
-- when needed. Vehicle, possess and override abilities don't need a bar of
-- their own: bar 1 pages to them (actionbars/actionbars.lua).
--
-- The pet bar's 10 buttons are sized to span bar 1's width exactly: button
-- size is rounded down and the leftover pixels go one each to the first
-- buttons, so borders stay on whole pixels. Same bare-secure-button approach
-- as the action bars; keys bound to Blizzard's pet buttons
-- (BONUSACTIONBUTTON1-10) click these.

local NUM = NUM_PET_ACTION_SLOTS or 10
local AUTOCAST = { 0.85, 0.7, 0.25 } -- border colour while autocast is on
local UNUSABLE = ns.colors.icon.UNUSABLE -- with desaturation, as on the action bars

local EXIT_ICON = [[Interface\Vehicles\UI-Vehicles-Button-Exit-Up]]

local BLIZZARD = { 'PetActionBar', 'PetActionBarFrame', 'MainMenuBarVehicleLeaveButton' }

local bar1 = ns.actionbar

local petbar = CreateFrame('Frame', 'miniuiPetBar', UIParent, 'SecureHandlerStateTemplate')
local buttons = {}

-- Display -------------------------------------------------------------------------

local function UpdateButton(button)
	local name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled = GetPetActionInfo(button.index)
	if not name and not texture then
		button.icon:Hide()
		button:SetChecked(false)
		button.cooldown:Clear()
		button.plate:SetColorTexture(0, 0, 0, 1)
		return
	end
	button.icon:SetTexture(isToken and _G[texture] or texture)
	button.icon:Show()
	button:SetChecked(isActive and true or false)

	local usable = GetPetActionSlotUsable and GetPetActionSlotUsable(button.index)
	button.icon:SetDesaturated(usable == false)
	if usable == false then
		button.icon:SetVertexColor(UNUSABLE[1], UNUSABLE[2], UNUSABLE[3])
	else
		button.icon:SetVertexColor(1, 1, 1)
	end

	if autoCastAllowed and autoCastEnabled then
		button.plate:SetColorTexture(AUTOCAST[1], AUTOCAST[2], AUTOCAST[3], 1)
	else
		button.plate:SetColorTexture(0, 0, 0, 1)
	end

	local start, duration, enabled = GetPetActionCooldown(button.index)
	if ns.IsSecret(start, duration) then
		button.cooldown:SetCooldown(start, duration)
	elseif enabled and enabled ~= 0 and start and duration and duration > 0 then
		button.cooldown:SetCooldown(start, duration)
	else
		button.cooldown:Clear()
	end
end

local function UpdateAll()
	for _, button in ipairs(buttons) do
		UpdateButton(button)
	end
end

-- Buttons -----------------------------------------------------------------------

local function OnEnter(button)
	GameTooltip_SetDefaultAnchor(GameTooltip, button)
	GameTooltip:SetPetAction(button.index)
end

-- Right-click toggles autocast, like Blizzard's pet buttons. Not a secure
-- click: only left clicks cast.
local function OnMouseUp(button, mouseButton)
	if mouseButton == 'RightButton' and button:IsMouseOver() then
		TogglePetAutocast(button.index)
	end
end

for i = 1, NUM do
	local button = CreateFrame('CheckButton', 'miniuiPetButton' .. i, petbar, 'SecureActionButtonTemplate')
	button.index = i
	button.binding = 'BONUSACTIONBUTTON' .. i
	button:SetAttribute('type', 'pet')
	button:SetAttribute('action', i)
	button:RegisterForClicks('LeftButtonUp', 'LeftButtonDown')
	button:SetScript('OnEnter', OnEnter)
	button:SetScript('OnLeave', GameTooltip_Hide)
	button:SetScript('OnMouseUp', OnMouseUp)
	button:HookScript('PostClick', UpdateButton)
	ns.SkinButton(button)
	buttons[i] = button
end

-- Shown with a pet, except while a vehicle or pet battle takes over.
RegisterStateDriver(petbar, 'visibility', '[petbattle][vehicleui][overridebar][possessbar] hide; [@pet,exists] show; hide')

-- Leave vehicle -------------------------------------------------------------------

local leave = CreateFrame('Button', 'miniuiLeaveVehicle', UIParent, 'SecureActionButtonTemplate')
leave:SetAttribute('type', 'macro')
leave:SetAttribute('macrotext', '/leavevehicle')
leave:RegisterForClicks('AnyUp')
ns.SkinButton(leave)
leave.icon:SetTexture(EXIT_ICON)
leave.icon:SetTexCoord(0.18, 0.82, 0.18, 0.82) -- round button art: keep the inside of its ring
leave:SetScript('OnEnter', function(self)
	GameTooltip_SetDefaultAnchor(GameTooltip, self)
	GameTooltip:SetText(LEAVE_VEHICLE or 'Leave Vehicle', 1, 1, 1)
	GameTooltip:Show()
end)
leave:SetScript('OnLeave', GameTooltip_Hide)
RegisterStateDriver(leave, 'visibility', '[canexitvehicle] show; hide')

-- Layout (out of combat only: everything here is protected) -----------------------

local function Layout()
	local px = ns.Pixels(petbar, 1)
	-- Clear of the cooldown timeline, the target frame and its cast bar,
	-- skipped by offset rather than anchored to (the timeline isn't
	-- protected, and the cast bar comes and goes).
	local gap = ns.layout.gap
	local top = -(ns.layout.buttonSpacing + ns.layout.CooldownPixels(petbar) + gap + ns.layout.TargetPixels(petbar)
		+ gap + ns.layout.CastPixels(petbar) + gap) * px
	local width = ns.layout.MainPixels(petbar)
	local spacing = ns.layout.buttonSpacing

	-- NUM buttons plus (NUM - 1) spacings fill `width`; the remainder pixels
	-- widen the first buttons by one each.
	local size, extra = ns.SplitPixels(width, NUM, spacing)

	petbar:SetSize(width * px, size * px)
	petbar:ClearAllPoints()
	petbar:SetPoint('TOPLEFT', bar1, 'BOTTOMLEFT', 0, top)

	local x = 0
	for i, button in ipairs(buttons) do
		local w = size + (i <= extra and 1 or 0)
		button:SetSize(w * px, size * px)
		button:ClearAllPoints()
		button:SetPoint('TOPLEFT', petbar, 'TOPLEFT', x * px, 0)
		x = x + w + spacing
	end

	-- Leave button: full action button size, at the pet bar's left end.
	local buttonSize = ns.layout.ButtonPixels(leave)
	leave:SetSize(buttonSize * px, buttonSize * px)
	leave:ClearAllPoints()
	leave:SetPoint('TOPLEFT', bar1, 'BOTTOMLEFT', 0, top)
end

local function Bind()
	ns.BindButtons(petbar, buttons)
end

-- Events --------------------------------------------------------------------------

local EVENTS = {
	PET_BAR_UPDATE = UpdateAll,
	PET_BAR_UPDATE_COOLDOWN = UpdateAll,
	PET_BAR_UPDATE_USABLE = UpdateAll,
	PET_UI_UPDATE = UpdateAll,
	PET_SPECIALIZATION_CHANGED = UpdateAll,
	PLAYER_CONTROL_LOST = UpdateAll,
	PLAYER_CONTROL_GAINED = UpdateAll,
	PLAYER_TARGET_CHANGED = UpdateAll,
	UNIT_PET = UpdateAll,
	PLAYER_ENTERING_WORLD = UpdateAll,
	UPDATE_BINDINGS = function() ns.RunOutOfCombat(Bind) end,
	UI_SCALE_CHANGED = function() ns.RunOutOfCombat(Layout) end,
	DISPLAY_SIZE_CHANGED = function() ns.RunOutOfCombat(Layout) end,
	PLAYER_LOGIN = function()
		ns.HideBlizzard(BLIZZARD)
		Layout()
		Bind()
		UpdateAll()
	end,
}

ns.RegisterEvents(petbar, EVENTS)
petbar:SetScript('OnEvent', function(_, event)
	EVENTS[event]()
end)
