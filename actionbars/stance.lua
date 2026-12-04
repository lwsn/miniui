local _, ns = ...

-- Stance / form bar: one button per form, in a row on top of action bar 2,
-- its bottom-left corner 1px above bar 2's top-left, mirroring the bags on
-- bar 3. Worked out in screen coordinates from bar 2's edges rather than
-- anchored to it: bar 2 is protected. Wide buttons, like action
-- bars 2 and 3 (ns.SkinButton's wide mode): their size, and the cooldown as a
-- time-left bar. Bare secure buttons that cast the form's spell (Blizzard's stance
-- template would taint its shared updates, like the action bar one did).
-- Keys bound to Blizzard's stance buttons (SHAPESHIFTBUTTON1-10) click these.
--
-- Which forms exist only changes out of combat in practice; if it does change
-- in combat, the buttons catch up when combat ends.
local MAX = 10

local UNUSABLE = ns.colors.icon.UNUSABLE -- with desaturation, as on the action bars

local BLIZZARD = { 'StanceBar', 'StanceBarFrame', 'ShapeshiftBarFrame' }

local holder = CreateFrame('Frame', 'miniuiStanceBar', UIParent)
ns.stancebar = holder
holder.count = 0 -- forms shown; 0 leaves the bar empty (but still sized)
-- Functions run after every setup, for frames placed around the bar (see
-- chat/chat.lua).
holder.onLayout = {}

local buttons = {}
local count = 0 -- forms laid out

-- Display -----------------------------------------------------------------------

local function UpdateButton(button)
	local icon, active, castable = GetShapeshiftFormInfo(button.index)
	if not icon then return end
	button.icon:SetTexture(icon)
	button:SetChecked(active and true or false)
	button.icon:SetDesaturated(not castable)
	if castable then
		button.icon:SetVertexColor(1, 1, 1)
	else
		button.icon:SetVertexColor(unpack(UNUSABLE))
	end
	ns.SetButtonCooldown(button, GetShapeshiftFormCooldown(button.index))
end

local function UpdateAll()
	for i = 1, count do
		UpdateButton(buttons[i])
	end
end

-- Buttons ------------------------------------------------------------------------

local function OnEnter(button)
	GameTooltip_SetDefaultAnchor(GameTooltip, button)
	GameTooltip:SetShapeshift(button.index)
end

for i = 1, MAX do
	local button = CreateFrame('CheckButton', 'miniuiStanceButton' .. i, holder, 'SecureActionButtonTemplate')
	button.index = i
	button.binding = 'SHAPESHIFTBUTTON' .. i
	button:SetAttribute('type', 'spell')
	button:RegisterForClicks('AnyUp', 'AnyDown') -- the template honours the cast-on-key-down setting
	button:SetScript('OnEnter', OnEnter)
	button:SetScript('OnLeave', GameTooltip_Hide)
	-- The secure click casts; the checked state is ours to set.
	button:HookScript('PostClick', UpdateButton)
	ns.SkinButton(button, true)
	button:Hide()
	buttons[i] = button
end

-- Layout (out of combat only: the buttons are protected) --------------------------

local function Setup()
	count = math.min(MAX, GetNumShapeshiftForms() or 0)

	local px = ns.Pixels(holder, 1)
	local size = ns.layout.ButtonPixels(holder)
	local tall = ns.layout.WideButtonPixels(holder)
	local step = size + ns.layout.buttonSpacing

	holder:SetSize(math.max(1, ns.layout.GridPixels(holder, math.max(1, count))) * px, tall * px)
	local bar2 = ns.actionbar.bar2
	if bar2:GetLeft() then
		holder:ClearAllPoints()
		holder:SetPoint('BOTTOMLEFT', UIParent, 'BOTTOMLEFT', bar2:GetLeft(), bar2:GetTop() + ns.layout.gap * px)
	end

	for i, button in ipairs(buttons) do
		if i <= count then
			local _, _, _, spellID = GetShapeshiftFormInfo(i)
			button:SetAttribute('spell', spellID)
			button:SetSize(size * px, tall * px)
			ns.CropWideIcon(button, size, tall)
			button:ClearAllPoints()
			button:SetPoint('TOPLEFT', holder, 'TOPLEFT', (i - 1) * step * px, 0)
			button:Show()
		else
			button:SetAttribute('spell', nil)
			button:Hide()
		end
	end

	ns.BindButtons(holder, { unpack(buttons, 1, count) })

	UpdateAll()

	holder.count = count
	for _, fn in ipairs(holder.onLayout) do
		fn()
	end
end

local function RequestSetup()
	ns.RunOutOfCombat(Setup)
end

-- Events ---------------------------------------------------------------------------

-- Bar 2 moves with the action bar layout.
table.insert(ns.actionbar.onLayout, RequestSetup)

local EVENTS = {
	UPDATE_SHAPESHIFT_FORMS = RequestSetup,
	UPDATE_BINDINGS = RequestSetup,
	UI_SCALE_CHANGED = RequestSetup,
	DISPLAY_SIZE_CHANGED = RequestSetup,
	PLAYER_ENTERING_WORLD = RequestSetup,
	UPDATE_SHAPESHIFT_FORM = UpdateAll,
	UPDATE_SHAPESHIFT_USABLE = UpdateAll,
	UPDATE_SHAPESHIFT_COOLDOWN = UpdateAll,
	ACTIONBAR_UPDATE_COOLDOWN = UpdateAll,
	SPELL_UPDATE_COOLDOWN = UpdateAll,
}

holder:RegisterEvent('PLAYER_LOGIN')
holder:SetScript('OnEvent', function(_, event)
	if event == 'PLAYER_LOGIN' then
		ns.HideBlizzard(BLIZZARD)
		ns.RegisterEvents(holder, EVENTS)
		Setup()
	else
		EVENTS[event]()
	end
end)
