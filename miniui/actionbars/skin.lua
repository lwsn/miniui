local _, ns = ...

-- Shared look for action-style buttons (action bars, bags): black plate,
-- cropped icon inset by 1px, Blizzard's empty bag slot art for empty slots,
-- flat state overlays, and outlined text on the icon. The plate's 1px edge is the
-- border; neighbouring buttons overlap it (ns.layout.buttonSpacing).
--
-- Sets button.icon, .cooldown, .HotKey, .Count and .Name. Works on Button
-- and CheckButton; the checked overlay is only used by CheckButtons.
--
-- `wide` makes an aura-style strip (auras/button.lua) for short, wide
-- buttons: no cooldown swirl, but a translucent dark bar over the icon for
-- the time left (button.timer, driven by ns.SetButtonTimer), shrinking
-- toward the right edge; the cooldown's countdown centred, formatted like
-- aura timers; count on the left, hotkey on the right, shown on the
-- whole bar (in place of the countdowns) while one of its buttons is
-- hovered (or always, with `showText`: bags, which have no cooldowns or
-- keys); no macro name. The
-- icon's crop depends on the button's shape, so ns.CropWideIcon is called
-- after sizing.

local EMPTY = [[Interface\PaperDoll\UI-Backpack-EmptySlot]]

-- Wide buttons: crop the icon's baked-in border, then a centred band
-- matching the button's shape, so the art isn't squashed. Sizes in pixels.
function ns.CropWideIcon(button, width, height)
	local band = 0.84 * (height - 2) / (width - 2) / 2
	button.icon:SetTexCoord(0.08, 0.92, 0.5 - band, 0.5 + band)
	button.empty:SetTexCoord(0.08, 0.92, 0.5 - band, 0.5 + band)
end

-- Wide buttons' time-left bar, from a duration object (nil: no cooldown).
-- The client runs it; an expired or zero duration hides it.
local REMAINING = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
local IMMEDIATE = Enum.StatusBarInterpolation
	and (Enum.StatusBarInterpolation.Immediate or Enum.StatusBarInterpolation.None)

function ns.SetButtonTimer(button, duration)
	local timer = button.timer
	if not timer then
		return
	end
	if duration and timer.SetTimerDuration then
		timer:SetTimerDuration(duration, IMMEDIATE, REMAINING)
		timer:SetAlphaFromBoolean(duration:IsZero(), 0, 1)
	else
		timer:SetAlpha(0)
	end
end

-- A button's cooldown from start/duration/enable values (which may be
-- secret): a duration object carries them straight to the cooldown and the
-- wide buttons' time-left bar. Disabled cooldowns clear both.
function ns.SetButtonCooldown(button, start, duration, enable)
	if ns.IsKnown(enable) and (not enable or enable == 0) then
		start, duration = 0, 0
	end
	button.duration = button.duration or C_DurationUtil.CreateDuration()
	button.duration:SetTimeFromStart(start or 0, duration or 0)
	button.cooldown:SetCooldownFromDurationObject(button.duration)
	ns.SetButtonTimer(button, button.duration)
end

-- Keys bound to each button's Blizzard binding (button.binding) click the
-- button instead, through override bindings owned by `owner`; the hotkey
-- text follows. Out of combat only.
function ns.BindButtons(owner, buttons)
	ClearOverrideBindings(owner)
	for _, button in ipairs(buttons) do
		for _, key in ipairs({ GetBindingKey(button.binding) }) do
			SetOverrideBindingClick(owner, false, key, button:GetName(), 'LeftButton')
		end
		ns.UpdateHotkey(button)
	end
end

-- Wide buttons, by parent bar: { overlay = hotkey and count, cooldown }.
local wideGroups = {}

-- Hovered: hotkeys and counts in place of the countdowns.
local function SetGroupHovered(group, hovered)
	for _, entry in ipairs(group) do
		entry.overlay:SetAlpha(hovered and 1 or 0)
		entry.cooldown:SetAlpha(hovered and 0 or 1)
	end
end

function ns.SkinButton(button, wide, showText)
	local px = ns.Pixels(button, 1)

	local plate = button:CreateTexture(nil, 'BACKGROUND', nil, -8)
	plate:SetAllPoints()
	plate:SetColorTexture(0, 0, 0, 1)
	button.plate = plate -- the 1px border; recoloured for states like autocast

	local empty = button:CreateTexture(nil, 'BACKGROUND', nil, -7)
	empty:SetPoint('TOPLEFT', px, -px)
	empty:SetPoint('BOTTOMRIGHT', -px, px)
	empty:SetTexture(EMPTY)
	empty:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- cropped like icons
	button.empty = empty

	local icon = button:CreateTexture(nil, 'BORDER')
	icon:SetPoint('TOPLEFT', px, -px)
	icon:SetPoint('BOTTOMRIGHT', -px, px)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon = icon

	local cooldown = CreateFrame('Cooldown', nil, button, 'CooldownFrameTemplate')
	cooldown:SetAllPoints(icon)
	cooldown:SetDrawEdge(false)
	button.cooldown = cooldown

	if wide then
		-- Under the cooldown, whose only job left is the countdown text.
		local timer = CreateFrame('StatusBar', nil, button)
		timer:SetAllPoints(icon)
		timer:SetMinMaxValues(0, 1)
		timer:SetReverseFill(true)
		timer:SetStatusBarTexture(ns.media.texture)
		timer:SetStatusBarColor(unpack(ns.colors.ELAPSED)) -- wide buttons: the cooldown time left, over the icon
		timer:SetAlpha(0)
		cooldown:SetFrameLevel(timer:GetFrameLevel() + 1)
		button.timer = timer

		cooldown:SetDrawSwipe(false)
		cooldown:SetDrawBling(false)
		cooldown:SetHideCountdownNumbers(false)
		if cooldown.SetCountdownFormatter and ns.auras.durationFormatter then
			cooldown:SetCountdownFormatter(ns.auras.durationFormatter)
		end
		local countdown = cooldown:GetCountdownFontString()
		if countdown then
			countdown:SetFont(ns.media.font.semibold, 14, 'OUTLINE')
			countdown:SetShadowOffset(0, 0)
			countdown:SetTextColor(1, 1, 1)
			countdown:ClearAllPoints()
			countdown:SetPoint('CENTER', icon, 'CENTER', 0, 0)
			countdown:SetJustifyH('CENTER')
		end
	end

	-- States, drawn over the icon.
	local function Overlay(r, g, b, a)
		local texture = button:CreateTexture()
		texture:SetTexture(ns.media.texture)
		texture:SetVertexColor(r, g, b, a)
		texture:SetAllPoints(icon)
		return texture
	end
	button:SetHighlightTexture(Overlay(unpack(ns.colors.HOVER)))
	button:SetPushedTexture(Overlay(1, 1, 1, 0.25))
	if button.SetCheckedTexture then
		button:SetCheckedTexture(Overlay(1, 0.85, 0.4, 0.25))
	end

	-- Text above the cooldown spiral, outlined like aura text.
	local overlay = CreateFrame('Frame', nil, button)
	overlay:SetAllPoints()
	overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)

	if wide then
		-- Both reach 1px past the icon, as on auras, offsetting the font's
		-- side bearing.
		local hotkey = ns.CreateText(overlay, 10, 'semibold', 'OUTLINE')
		hotkey:SetPoint('RIGHT', icon, 'RIGHT', px, 0)
		hotkey:SetJustifyH('RIGHT')
		button.HotKey = hotkey

		local count = ns.CreateText(overlay, 10, 'semibold', 'OUTLINE')
		count:SetPoint('LEFT', icon, 'LEFT', -px, 0)
		count:SetJustifyH('LEFT')
		button.Count = count

		local name = ns.CreateText(overlay, 10, 'regular', 'OUTLINE')
		name:Hide()
		button.Name = name

		-- The countdown draws over the hotkey and count.
		cooldown:SetFrameLevel(overlay:GetFrameLevel() + 1)
		if showText then
			return
		end

		-- Hotkeys and counts only while the mouse is over the bar: hovering
		-- any button shows them on all its siblings, and hides the
		-- countdowns (the cooldown frame draws nothing else) so they don't
		-- overlap. Alpha isn't protected, so this works in combat.
		local parent = button:GetParent()
		local group = wideGroups[parent] or {}
		wideGroups[parent] = group
		group[#group + 1] = { overlay = overlay, cooldown = cooldown }
		overlay:SetAlpha(0)
		button:HookScript('OnEnter', function() SetGroupHovered(group, true) end)
		button:HookScript('OnLeave', function() SetGroupHovered(group, false) end)
		return
	end

	local hotkey = ns.CreateText(overlay, 11, 'semibold', 'OUTLINE')
	hotkey:SetPoint('TOPRIGHT', icon, 'TOPRIGHT', -1, -1)
	hotkey:SetJustifyH('RIGHT')
	button.HotKey = hotkey

	local count = ns.CreateText(overlay, 12, 'semibold', 'OUTLINE')
	count:SetPoint('BOTTOMRIGHT', icon, 'BOTTOMRIGHT', -1, 1)
	button.Count = count

	local name = ns.CreateText(overlay, 10, 'regular', 'OUTLINE')
	name:SetPoint('BOTTOMLEFT', icon, 'BOTTOMLEFT', 1, 1)
	name:SetPoint('BOTTOMRIGHT', icon, 'BOTTOMRIGHT', -1, 1)
	name:SetWordWrap(false)
	button.Name = name
end

-- Short keybind labels: 'SHIFT-MOUSEWHEELUP' -> 'SWU'.
local KEY_ABBREVIATIONS = {
	{ 'ALT%-', 'A' }, { 'CTRL%-', 'C' }, { 'SHIFT%-', 'S' }, { 'META%-', 'M' },
	{ 'MOUSEWHEELUP', 'WU' }, { 'MOUSEWHEELDOWN', 'WD' },
	{ 'MIDDLEMOUSE', 'M3' }, { 'BUTTON(%d+)', 'M%1' },
	{ 'NUMPAD', 'N' }, { 'SPACE', 'Sp' },
}

-- Sets the hotkey text from the first key bound to button.binding.
function ns.UpdateHotkey(button)
	local key = GetBindingKey(button.binding)
	if key then
		for _, rule in ipairs(KEY_ABBREVIATIONS) do
			key = key:gsub(rule[1], rule[2])
		end
	end
	button.HotKey:SetText(key or '')
end
