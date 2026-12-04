local _, ns = ...
local oUF = ns.oUF

-- oUF element: DoTPrediction. The damage your DoTs still have to deal on the
-- unit, marked over the end of the health fill: the part of the fill they're
-- going to take. Reaching the bar's start means they'll kill it. The damage
-- side of oUF's heal prediction.
--
-- The numbers come from DoesItDie's public API (an optional dependency):
-- working out DoT damage on this client means tracking casts, spell
-- descriptions and tick sizes, which DoesItDie does. Without it the element
-- stays hidden.
--
-- Health is secret in combat, so the bar's scale is the unit's max health
-- passed straight to SetMinMaxValues, and the overflow past the bar's start
-- is clipped instead of compared.
--
-- Sub-widget: self.DoTPrediction, a StatusBar laid over the health bar,
-- which clips it. ns.unitframes.AddDoTPrediction builds it.
--
-- Options:
--   .above       frames to keep drawn above the bar (edges outside the
--                health bar). Their levels are set when it shows.
--   .PostUpdate(element, unit, damage)

local frames = {} -- frames with the element enabled
local registered = false

local function Update(self, event, unit)
	if unit and unit ~= self.__unit then return end
	unit = self.__unit
	local element = self.DoTPrediction

	local damage = 0
	local api = DoesItDie
	if api and unit and UnitExists(unit) then
		damage = api.GetRemainingDamage(unit) or 0
	end

	if damage > 0 then
		element:SetWidth(element.__health:GetWidth())
		element:SetMinMaxValues(0, UnitHealthMax(unit))
		element:SetValue(damage)
		element:Show()
		if element.above then
			local level = element:GetFrameLevel()
			for i, frame in ipairs(element.above) do
				frame:SetFrameLevel(level + i)
			end
		end
	else
		element:Hide()
	end

	if element.PostUpdate then
		element:PostUpdate(unit, damage)
	end
end

local function ForceUpdate(element)
	return Update(element.__owner, 'ForceUpdate')
end

-- One DoesItDie callback for all frames; it names the unit that changed.
local function OnDotsChanged(_, unit)
	for frame in pairs(frames) do
		if frame.__unit == unit then
			Update(frame, 'DOTS_CHANGED', unit)
		end
	end
end

local function Enable(self)
	local element = self.DoTPrediction
	if not element then return end
	element.__owner = self
	element.ForceUpdate = ForceUpdate
	frames[self] = true
	self:RegisterEvent('UNIT_MAXHEALTH', Update)
	if not registered and DoesItDie and DoesItDie.RegisterCallback then
		registered = true
		DoesItDie.RegisterCallback('miniui', OnDotsChanged)
	end
	element:Hide()
	return true
end

local function Disable(self)
	local element = self.DoTPrediction
	if not element then return end
	frames[self] = nil
	self:UnregisterEvent('UNIT_MAXHEALTH', Update)
	element:Hide()
end

oUF:AddElement('DoTPrediction', Update, Enable, Disable)

-- Widget -----------------------------------------------------------------------------

local TEXTURE = [[Interface\Buttons\WHITE8x8]]
local COLOR = { 0, 0, 0, 0.45 } -- darkens whatever the fill's colour is, like the power cost

-- Builds self.DoTPrediction over self.Health. Mirrored frames fill right to
-- left, so their fill ends at its left edge and the marker grows rightward.
-- A direct child of the health bar, which clips it: one frame deep, so text
-- lifted with LiftText (two deep) stays above it even after the client
-- re-levels a nameplate's frames.
function ns.unitframes.AddDoTPrediction(self)
	local Health = self.Health
	local fill = Health:GetStatusBarTexture()
	Health:SetClipsChildren(true)

	local bar = CreateFrame('StatusBar', nil, Health)
	bar:SetStatusBarTexture(TEXTURE)
	bar:SetStatusBarColor(unpack(COLOR))
	bar:SetPoint('TOP', Health, 'TOP')
	bar:SetPoint('BOTTOM', Health, 'BOTTOM')
	if self.mirrored then
		bar:SetPoint('LEFT', fill, 'LEFT')
		bar:SetReverseFill(false)
	else
		bar:SetPoint('RIGHT', fill, 'RIGHT')
		bar:SetReverseFill(true)
	end
	bar.__health = Health
	self.DoTPrediction = bar
end
