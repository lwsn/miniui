local _, ns = ...
local oUF = ns.oUF

local Pixels, Snap, CreateText = ns.Pixels, ns.Snap, ns.CreateText

local TEXTURE = ns.media.texture
local HEALTH_HEIGHT = ns.layout.healthHeight
local PADDING = 1 -- physical pixels between the backdrop edge and the bars, and between bars
local PARTY_WIDTH = 140
local PARTY_POWER_HEIGHT = 4

-- Units that keep the normal left-to-right layout. Every other unit is
-- mirrored horizontally: bars fill right-to-left and every anchor and
-- justification is flipped across the vertical axis. Matched on the unit's
-- base name, so 'party3' and 'raidpet12' resolve to 'party' and 'raidpet'.
local NORMAL = {
	player = true,
	pet = true,
	vehicle = true,
	party = true,
	partypet = true,
	raid = true,
	raidpet = true,
}

local function IsMirrored(unit)
	local base = unit and unit:match('^(%a+)')
	return not NORMAL[base]
end

local FLIP = {
	LEFT = 'RIGHT', RIGHT = 'LEFT',
	TOPLEFT = 'TOPRIGHT', TOPRIGHT = 'TOPLEFT',
	BOTTOMLEFT = 'BOTTOMRIGHT', BOTTOMRIGHT = 'BOTTOMLEFT',
}

-- Author layouts as if for the left-hand (unmirrored) frame and route anchors
-- and justification through these helpers; they flip when the frame is mirrored.
local function Point(frame, region, point, ...)
	if not frame.mirrored then
		return region:SetPoint(point, ...)
	end

	point = FLIP[point] or point
	local n = select('#', ...)
	if n == 0 then
		return region:SetPoint(point)
	end

	local a, b, c, d = ...
	if type(a) == 'number' then
		-- (point, x, y)
		return region:SetPoint(point, -a, b)
	elseif n <= 2 then
		-- (point, relativeTo[, relativePoint])
		return region:SetPoint(point, a, FLIP[b] or b)
	else
		-- (point, relativeTo, relativePoint, x, y)
		return region:SetPoint(point, a, FLIP[b] or b, -c, d)
	end
end

local function Justify(frame, fontString, justify)
	fontString:SetJustifyH(frame.mirrored and FLIP[justify] or justify)
end

local function CreateBar(parent)
	local bar = CreateFrame('StatusBar', nil, parent)
	bar:SetStatusBarTexture(TEXTURE)
	bar:SetReverseFill(parent.mirrored == true)

	local bg = bar:CreateTexture(nil, 'BACKGROUND')
	bg:SetAllPoints()
	bg:SetTexture(TEXTURE)
	bg:SetVertexColor(0.15, 0.15, 0.15)
	bar.bg = bg

	return bar
end

local function ApplyHealthColors(element, bar, bg, text)
	element:SetStatusBarColor(bar:GetRGB())
	element.bg:SetVertexColor(bg:GetRGB())
	if element.Text then
		element.Text:SetTextColor(text:GetRGB())
	end
end

-- Power background and text: the bar's colour, darkened and lightened the
-- same way as health's.
local function ApplyPowerColors(element, r, g, b)
	local shade, tint = ns.colors.BG_SHADE, ns.colors.TEXT_TINT
	element.bg:SetVertexColor(r * shade, g * shade, b * shade)
	-- Cost of the spell being cast: the part of the fill about to be spent,
	-- halfway between fill and background.
	if element.CostPrediction then
		local spent = (1 + shade) / 2
		element.CostPrediction:SetStatusBarColor(r * spent, g * spent, b * spent)
	end
	local tr, tg, tb = r + (1 - r) * tint, g + (1 - g) * tint, b + (1 - b) * tint
	if element.Text then
		element.Text:SetTextColor(tr, tg, tb)
	end
	-- Level text's base colour; its tag overrides it except for even-level units.
	if element.Level then
		element.Level:SetTextColor(tr, tg, tb)
	end
end

-- Cast bar: fill, background and text from colors.cast, the uninterruptible
-- tint drawn over the fill.
local function ApplyCastColors(element)
	local shade, tint = ns.colors.BG_SHADE, ns.colors.TEXT_TINT
	local r, g, b = ns.colors.cast.normal:GetRGB()
	element:SetStatusBarColor(r, g, b)
	element.bg:SetVertexColor(r * shade, g * shade, b * shade)
	local tr, tg, tb = r + (1 - r) * tint, g + (1 - g) * tint, b + (1 - b) * tint
	element.Text:SetTextColor(tr, tg, tb)
	element.Time:SetTextColor(tr, tg, tb)
	element.Shield:SetVertexColor(ns.colors.cast.locked:GetRGB())
end

-- oUF callback: passes either a ColorMixin or raw r, g, b for non-standard powers.
local function PostUpdatePowerColor(element, unit, color, r, g, b)
	if b then
		ApplyPowerColors(element, r, g, b)
	elseif color then
		ApplyPowerColors(element, color:GetRGB())
	end
end

-- Flat colours for hostile (1-3) and neutral (4) reactions; nil for friendly
-- or unknown, which keep the health curve. A secret reaction counts as unknown.
local function ReactionColors(unit)
	local reaction = UnitReaction(unit, 'player')
	if reaction == nil or ns.IsSecret(reaction) then
		return
	elseif reaction <= 3 then
		return ns.colors.hostile
	elseif reaction == 4 then
		return ns.colors.neutral
	end
end

-- Replaces oUF's health colouring: the bar, its background and the health text
-- all follow the unit's health percentage (see colors.lua). Runs after every
-- health update, so the heal-prediction values it evaluates are current.
-- Elements with colorReaction set (target, nameplates) use a flat colour for
-- hostile and neutral units instead; oUF then also refreshes on UNIT_FACTION.
local function UpdateHealthColor(self, event, unit)
	if not unit or self.__unit ~= unit then return end
	local element = self.Health
	local flat = element.colorReaction and ReactionColors(unit)

	if not UnitIsConnected(unit) or (not UnitPlayerControlled(unit) and UnitIsTapDenied(unit)) then
		local inactive = ns.colors.inactive
		ApplyHealthColors(element, inactive.bar, inactive.bg, inactive.text)
	elseif flat then
		ApplyHealthColors(element, flat.bar, flat.bg, flat.text)
	else
		local curves, values = ns.colors.health, element.values
		ApplyHealthColors(element,
			values:EvaluateCurrentHealthPercent(curves.bar),
			values:EvaluateCurrentHealthPercent(curves.bg),
			values:EvaluateCurrentHealthPercent(curves.text))
	end
end

-- Builds the frame's regions without any oUF wiring, so dev tools can render
-- the exact same layout on plain frames. Sets self.Health and self.Power (each
-- with .Text) and self.NameText.
local function Layout(self)
	local pad = Pixels(self, PADDING)
	-- Bar heights are snapped on their own and the frame is built from them,
	-- so the health bar is exactly as tall as an action button.
	local healthHeight = Snap(self, HEALTH_HEIGHT)
	local powerHeight = Snap(self, ns.layout.barHeight)
	-- As wide as action bar 1, or the player's aura columns if wider.
	self:SetSize(Pixels(self, ns.layout.UnitFramePixels(self)), healthHeight + powerHeight + 3 * pad)

	-- Backdrop fills the frame exactly; the bars sit inside it, padded by a
	-- pixel, so the backdrop shows as a 1px outline and a 1px divider.
	local backdrop = self:CreateTexture(nil, 'BACKGROUND')
	backdrop:SetAllPoints()
	backdrop:SetColorTexture(unpack(ns.colors.BACKDROP))

	-- Power
	local Power = CreateBar(self)
	Point(self, Power, 'BOTTOMLEFT', pad, pad)
	Point(self, Power, 'BOTTOMRIGHT', -pad, pad)
	Power:SetHeight(powerHeight)
	self.Power = Power

	-- Health
	local Health = CreateBar(self)
	Point(self, Health, 'TOPLEFT', pad, -pad)
	Point(self, Health, 'TOPRIGHT', -pad, -pad)
	Point(self, Health, 'BOTTOMLEFT', Power, 'TOPLEFT', 0, pad)
	Point(self, Health, 'BOTTOMRIGHT', Power, 'TOPRIGHT', 0, pad)
	self.Health = Health

	-- Cast bar: a strip hung below the frame, its top divider being the
	-- frame's bottom border. Power, divider and cast bar together are as tall
	-- as the health bar, so the frame bottom lines up with the action bar's.
	-- The spell icon fills that height at the outer edge, over the power bar,
	-- and the cast bar starts 1px inside it.
	local Castbar = CreateBar(self)
	Castbar:SetFrameLevel(Power:GetFrameLevel() + 5) -- icon draws over the power bar
	Point(self, Castbar, 'TOPLEFT', self, 'BOTTOMLEFT', healthHeight + 2 * pad, 0)
	Point(self, Castbar, 'TOPRIGHT', self, 'BOTTOMRIGHT', -pad, 0)
	Castbar:SetHeight(math.max(pad, healthHeight - powerHeight - pad))
	self.Castbar = Castbar

	-- Black edges, all BACKDROP like the frame's and never overlapping, so every
	-- border pixel is the same shade. The frame's own backdrop supplies the
	-- cast bar's top edge and the icon's edges beside the power bar.
	local function Edge(point1, rel1, relPoint1, x1, y1, point2, rel2, relPoint2, x2, y2)
		local edge = Castbar:CreateTexture(nil, 'BACKGROUND', nil, -8)
		Point(self, edge, point1, rel1, relPoint1, x1, y1)
		Point(self, edge, point2, rel2, relPoint2, x2, y2)
		edge:SetColorTexture(unpack(ns.colors.BACKDROP))
	end

	-- Cast bar: inner side and bottom (the icon's edge is its outer side).
	Edge('TOPLEFT', Castbar, 'TOPLEFT', 0, 0, 'BOTTOMRIGHT', Castbar, 'BOTTOMRIGHT', pad, -pad)

	local icon = Castbar:CreateTexture(nil, 'ARTWORK')
	Point(self, icon, 'TOPLEFT', Power, 'TOPLEFT', 0, 0)
	icon:SetSize(healthHeight, healthHeight)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	Castbar.Icon = icon

	-- Icon: divider toward the bars, bottom, and outer side below the frame.
	Edge('TOPLEFT', icon, 'TOPRIGHT', 0, 0, 'BOTTOMRIGHT', icon, 'BOTTOMRIGHT', pad, 0)
	Edge('TOPLEFT', icon, 'BOTTOMLEFT', -pad, 0, 'BOTTOMRIGHT', icon, 'BOTTOMRIGHT', pad, -pad)
	Edge('TOPLEFT', self, 'BOTTOMLEFT', 0, 0, 'BOTTOMRIGHT', icon, 'BOTTOMLEFT', 0, 0)

	-- Uninterruptible tint: covers only the fill, faded in by oUF.
	local shield = Castbar:CreateTexture(nil, 'ARTWORK', nil, 1)
	shield:SetAllPoints(Castbar:GetStatusBarTexture())
	shield:SetTexture(TEXTURE)
	Castbar.Shield = shield

	local spell = CreateText(Castbar, unpack(ns.text.bar))
	Point(self, spell, 'LEFT', 4, 0)
	Point(self, spell, 'RIGHT', Castbar, 'RIGHT', -40, 0)
	Justify(self, spell, 'LEFT')
	spell:SetWordWrap(false)
	Castbar.Text = spell

	local time = CreateText(Castbar, unpack(ns.text.bar))
	Point(self, time, 'RIGHT', Castbar, 'RIGHT', -4, 0)
	Justify(self, time, 'RIGHT')
	Castbar.Time = time

	ApplyCastColors(Castbar)

	-- Additional power (a druid's mana in cat and bear form): the top half of
	-- the cast bar's strip, the whole width, no text, below the cast bar so a
	-- cast covers it. oUF
	-- enables it on the player only, and shows it only while the main power
	-- isn't mana.
	local alt = CreateBar(self)
	alt:SetFrameLevel(Power:GetFrameLevel() + 1)
	Point(self, alt, 'TOPLEFT', self, 'BOTTOMLEFT', pad, 0)
	Point(self, alt, 'TOPRIGHT', self, 'BOTTOMRIGHT', -pad, 0)
	alt:SetHeight(math.max(1, math.floor(Castbar:GetHeight() / pad / 2)) * pad)
	alt:Hide()

	-- Outer sides and bottom; the frame's bottom border is the top edge.
	local function AltEdge(point1, rel1, relPoint1, x1, y1, point2, rel2, relPoint2, x2, y2)
		local edge = alt:CreateTexture(nil, 'BACKGROUND', nil, -8)
		Point(self, edge, point1, rel1, relPoint1, x1, y1)
		Point(self, edge, point2, rel2, relPoint2, x2, y2)
		edge:SetColorTexture(unpack(ns.colors.BACKDROP))
	end
	AltEdge('TOPLEFT', self, 'BOTTOMLEFT', 0, 0, 'BOTTOMRIGHT', alt, 'BOTTOMLEFT', 0, -pad)
	AltEdge('TOPLEFT', alt, 'BOTTOMLEFT', 0, 0, 'BOTTOMRIGHT', alt, 'BOTTOMRIGHT', pad, -pad)
	AltEdge('TOPLEFT', alt, 'TOPRIGHT', 0, 0, 'BOTTOMRIGHT', alt, 'BOTTOMRIGHT', pad, 0)

	local mana = oUF.colors.power.MANA
	alt:SetStatusBarColor(mana:GetRGB())
	ApplyPowerColors(alt, mana:GetRGB())
	alt.frequentUpdates = true
	-- Classes and main powers that show it. oUF's default comes from
	-- Blizzard's table; only druids have it in this game.
	alt.displayPairs = {
		DRUID = { [Enum.PowerType.Rage] = true, [Enum.PowerType.Energy] = true },
	}
	self.AdditionalPower = alt

	-- Text
	local name = CreateText(Health, 13, 'semibold')
	Point(self, name, 'LEFT', 4, 0)
	Justify(self, name, 'LEFT')
	name:SetWordWrap(false)
	self.NameText = name

	local hp = CreateText(Health, 20, 'semibold')
	Point(self, hp, 'RIGHT', -4, 0)
	Justify(self, hp, 'RIGHT')
	Health.Text = hp -- coloured by ApplyHealthColors
	-- The name takes whatever the health text leaves free.
	Point(self, name, 'RIGHT', hp, 'LEFT', -8, 0)

	local pp = CreateText(Power, unpack(ns.text.bar))
	Point(self, pp, 'RIGHT', -4, 0)
	Justify(self, pp, 'RIGHT')
	Power.Text = pp -- coloured by ApplyPowerColors

	-- Level opposite the power text; coloured by its tag.
	local level = CreateText(Power, unpack(ns.text.bar))
	Point(self, level, 'LEFT', 4, 0)
	Justify(self, level, 'LEFT')
	self.LevelText = level
	Power.Level = level -- coloured by ApplyPowerColors, unless the tag colours it

end

-- Party frames: the whole frame is as tall as the player's health bar, with a
-- thin text-less power strip at the bottom and no cast bar. Width and height
-- are set by the header's secure config (spawn.lua), since members can join
-- in combat; the bars only anchor to the frame's edges. Boss frames use the
-- same layout, mirrored, and size themselves.
local function PartySize(frame)
	return Snap(frame, PARTY_WIDTH), Snap(frame, HEALTH_HEIGHT)
end

-- Raid frames, by raid size (spawn.lua; the header's name says which,
-- e.g. miniuiRaidLarge5):
--   small (up to 10): party frames, the party column continued
--   medium (11-20): party layout in two columns that together are as wide
--     as the player frame, odd groups left, even right
--   large (21-40): the same columns, each frame as tall as the player's
--     power bar, health and name only
local RAID_KINDS = { Small = 'small', Medium = 'medium', Large = 'large' }
local NAME_LENGTH = { party = 16, boss = 16, small = 16, medium = 8, large = 12 }

local function RaidSize(frame, kind)
	if kind == 'small' then
		return PartySize(frame)
	end
	local width = Pixels(frame, math.floor((ns.layout.UnitFramePixels(frame) - 1) / 2))
	if kind == 'medium' then
		return width, Snap(frame, HEALTH_HEIGHT)
	end
	return width, Snap(frame, ns.layout.barHeight)
end

-- bare: health and name only (large raids).
local function LayoutParty(self, bare)
	local pad = Pixels(self, PADDING)

	local backdrop = self:CreateTexture(nil, 'BACKGROUND')
	backdrop:SetAllPoints()
	backdrop:SetColorTexture(unpack(ns.colors.BACKDROP))

	if bare then
		local Health = CreateBar(self)
		Point(self, Health, 'TOPLEFT', pad, -pad)
		Point(self, Health, 'BOTTOMRIGHT', -pad, pad)
		self.Health = Health

		local name = CreateText(Health, 11, 'semibold')
		Point(self, name, 'LEFT', 4, 0)
		Point(self, name, 'RIGHT', -4, 0)
		Justify(self, name, 'LEFT')
		name:SetWordWrap(false)
		self.NameText = name
		return
	end

	local Power = CreateBar(self)
	Point(self, Power, 'BOTTOMLEFT', pad, pad)
	Point(self, Power, 'BOTTOMRIGHT', -pad, pad)
	Power:SetHeight(Snap(self, PARTY_POWER_HEIGHT))
	self.Power = Power

	local Health = CreateBar(self)
	Point(self, Health, 'TOPLEFT', pad, -pad)
	Point(self, Health, 'TOPRIGHT', -pad, -pad)
	Point(self, Health, 'BOTTOMLEFT', Power, 'TOPLEFT', 0, pad)
	Point(self, Health, 'BOTTOMRIGHT', Power, 'TOPRIGHT', 0, pad)
	self.Health = Health

	local name = CreateText(Health, unpack(ns.text.bar)) -- as the player's power text
	Point(self, name, 'LEFT', 4, 0)
	Justify(self, name, 'LEFT')
	name:SetWordWrap(false)
	self.NameText = name

	local hp = CreateText(Health, 16, 'semibold')
	Point(self, hp, 'RIGHT', -4, 0)
	Justify(self, hp, 'RIGHT')
	Health.Text = hp
	Point(self, name, 'RIGHT', hp, 'LEFT', -6, 0) -- up to the health text

end

-- Target of target and pet: a vertical health bar as wide as the power bar
-- is tall and as tall as the health bar, inside a 1px border, no text.
-- Top-aligned with the target and player frames, so the health bars line up.
-- Party pets: as wide as the party power bar is tall, as tall as the party
-- frame.
local function LayoutSmall(self, partyPet)
	local pad = Pixels(self, PADDING)
	if partyPet then
		local _, height = PartySize(self)
		self:SetSize(Snap(self, PARTY_POWER_HEIGHT) + 2 * pad, height)
	else
		self:SetSize(Snap(self, ns.layout.barHeight) + 2 * pad, Snap(self, HEALTH_HEIGHT) + 2 * pad)
	end

	local backdrop = self:CreateTexture(nil, 'BACKGROUND')
	backdrop:SetAllPoints()
	backdrop:SetColorTexture(unpack(ns.colors.BACKDROP))

	local Health = CreateBar(self)
	Health:SetPoint('TOPLEFT', pad, -pad)
	Health:SetPoint('BOTTOMRIGHT', -pad, pad)
	Health:SetOrientation('VERTICAL') -- fills bottom to top
	Health:SetReverseFill(false)
	self.Health = Health
end

-- Party and raid roles: a folded-up corner, a right triangle in the frame's
-- bottom-left corner, its legs as long as the party power bar is tall. The
-- frame's border edges its outer sides; a black copy 1px larger edges the
-- fold with one diagonal row of pixels, both ends included. Tank, healer
-- and damage each have a colour; no role shows nothing. Same place and
-- size on every party and raid frame: it covers the power bar's start, or
-- the health bar's in large raids, which have no power bar. Target of target (mirrored) has it in the
-- bottom-right corner, over its health bar.
-- oUF's GroupRoleIndicator with our own update: oUF brings the events and
-- refreshes when the header hands the frame a new unit.
local function UpdateRole(self)
	local corner = self.GroupRoleIndicator
	local role = self.__unit and UnitGroupRolesAssigned(self.__unit)
	local color = ns.IsKnown(role) and ns.colors.role[role]
	if color then
		corner.fill:SetVertexColor(color:GetRGB())
		corner:Show()
	else
		corner:Hide()
	end
end

-- A right triangle with its right angle in the frame's bottom-left corner
-- (bottom-right when mirrored): a square with the opposite top vertex moved
-- down onto the bottom one. `side` is in whole pixels.
local function Triangle(self, corner, sublevel, side)
	local tri = corner:CreateTexture(nil, 'ARTWORK', nil, sublevel)
	side = Pixels(self, side)
	Point(self, tri, 'BOTTOMLEFT')
	tri:SetSize(side, side)
	tri:SetColorTexture(1, 1, 1)
	if self.mirrored then
		tri:SetVertexOffset(UPPER_LEFT_VERTEX or 1, 0, -side)
	else
		tri:SetVertexOffset(UPPER_RIGHT_VERTEX or 3, 0, -side)
	end
	return tri
end

local function AddRoleCorner(self)
	local pad = Pixels(self, PADDING)
	local side = math.max(1, ns.PixelCount(self, PARTY_POWER_HEIGHT)) -- pixels
	local corner = CreateFrame('Frame', nil, self)
	Point(self, corner, 'BOTTOMLEFT', pad, pad)
	corner:SetSize(Pixels(self, side + 1), Pixels(self, side + 1))
	-- Over the bars, their prediction bars and lifted text.
	corner:SetFrameLevel(self:GetFrameLevel() + 10)
	corner:Hide()

	local edge = Triangle(self, corner, 0, side + 1)
	edge:SetVertexColor(unpack(ns.colors.BACKDROP))
	corner.fill = Triangle(self, corner, 1, side)

	corner.Override = UpdateRole
	self.GroupRoleIndicator = corner
	-- oUF listens for PLAYER_ROLES_ASSIGNED only; roles also change with the roster.
	self:RegisterEvent('GROUP_ROSTER_UPDATE', UpdateRole, true)
end

-- Predictions, both oUF sub-widgets resolved by the client (secret-safe):
-- incoming heals extend the health fill, and the power cost of the spell
-- being cast is marked at the end of the power fill. Both are child frames
-- that would draw over the bar text, so the text moves to a frame above.
local HEAL_COLOR = { 0.30, 0.48, 0.15 } -- a lighter take on full health's green
local ABSORB_COLOR = { 0.45, 0.52, 0.60 } -- muted steel blue
local OVER_ABSORB_COLOR = { 0.75, 0.82, 0.90 } -- end marker: the shield, lightened

-- Two frames deep: when the client re-levels a nameplate's frames (each to
-- its parent's + 1), depth decides the order, and the prediction bars are
-- one deep.
local function LiftText(bar)
	local holder = CreateFrame('Frame', nil, bar)
	holder:SetAllPoints()
	holder:SetFrameLevel(bar:GetFrameLevel() + 2)
	local layer = CreateFrame('Frame', nil, holder)
	layer:SetAllPoints()
	layer:SetFrameLevel(bar:GetFrameLevel() + 3)
	for _, region in ipairs({ bar:GetRegions() }) do
		if region:IsObjectType('FontString') then
			region:SetParent(layer)
		end
	end
	return layer
end

local function AddPredictions(self)
	local Health, Power = self.Health, self.Power

	-- Grows from the end of the health fill toward the missing health.
	local heal = CreateFrame('StatusBar', nil, Health)
	heal:SetStatusBarTexture(TEXTURE)
	heal:SetStatusBarColor(unpack(HEAL_COLOR))
	heal:SetReverseFill(self.mirrored == true)
	Point(self, heal, 'TOP', Health, 'TOP')
	Point(self, heal, 'BOTTOM', Health, 'BOTTOM')
	Point(self, heal, 'LEFT', Health:GetStatusBarTexture(), 'RIGHT')
	Health.HealingAll = heal
	Health.incomingHealOverflow = 1 -- stop at the bar's end, not over the border

	-- Absorb shields after the incoming heals. The client clamps them to the
	-- bar; when there's more shield than fits, a 1px line marks the bar's end.
	local absorb = CreateFrame('StatusBar', nil, Health)
	absorb:SetStatusBarTexture(TEXTURE)
	absorb:SetStatusBarColor(unpack(ABSORB_COLOR))
	absorb:SetReverseFill(self.mirrored == true)
	Point(self, absorb, 'TOP', Health, 'TOP')
	Point(self, absorb, 'BOTTOM', Health, 'BOTTOM')
	Point(self, absorb, 'LEFT', heal:GetStatusBarTexture(), 'RIGHT')
	Health.DamageAbsorb = absorb
	-- Only the room left after health and incoming heals, so the shield
	-- never runs past the bar's end.
	local clamp = Enum.UnitDamageAbsorbClampMode
	Health.damageAbsorbClampMode = clamp and clamp.MissingHealthWithoutIncomingHeals

	local over = absorb:CreateTexture(nil, 'OVERLAY')
	over:SetColorTexture(unpack(OVER_ABSORB_COLOR))
	Point(self, over, 'TOPRIGHT', Health, 'TOPRIGHT')
	Point(self, over, 'BOTTOMRIGHT', Health, 'BOTTOMRIGHT')
	over:SetWidth(Pixels(self, 1))
	Health.OverDamageAbsorbIndicator = over

	LiftText(Health)
	if not Power then return end -- large raid frames

	-- Grows back from the end of the power fill, over what will be spent.
	local cost = CreateFrame('StatusBar', nil, Power)
	cost:SetStatusBarTexture(TEXTURE)
	cost:SetReverseFill(self.mirrored ~= true)
	Point(self, cost, 'TOP', Power, 'TOP')
	Point(self, cost, 'BOTTOM', Power, 'BOTTOM')
	Point(self, cost, 'RIGHT', Power:GetStatusBarTexture(), 'RIGHT')
	Power.CostPrediction = cost

	LiftText(Power)
end

-- Tooltips. Blizzard's UnitFrame_OnEnter reads frame.unit, which oUF no longer
-- sets; oUF keeps the active unit (vehicle swaps included) in frame.__unit.
-- GameTooltip calls owner.UpdateTooltip periodically while shown.
local function UpdateTooltip(self)
	GameTooltip:SetUnit(self.__unit)
end

local function OnEnter(self)
	if not self.__unit then return end
	GameTooltip_SetDefaultAnchor(GameTooltip, self)
	UpdateTooltip(self)
	self.UpdateTooltip = UpdateTooltip
end

local function OnLeave(self)
	self.UpdateTooltip = nil
	GameTooltip:FadeOut()
end

-- Group headers can spawn frames mid-fight, when registering clicks is
-- protected; those wait for the fight to end (left click works meanwhile).
local pendingClicks = {}

local function FlushClicks()
	for frame in pairs(pendingClicks) do
		frame:RegisterForClicks('AnyUp')
	end
	wipe(pendingClicks)
end

local function RegisterClicks(frame)
	pendingClicks[frame] = true
	ns.RunOutOfCombat(FlushClicks)
end

local function Style(self, unit)
	self.mirrored = IsMirrored(unit)

	RegisterClicks(self)
	self:SetScript('OnEnter', OnEnter)
	self:SetScript('OnLeave', OnLeave)

	local party = unit == 'party'
	local boss = unit and unit:match('^boss%d') ~= nil
	local parent = self:GetParent()
	local parentName = parent and parent:GetName()
	local raid = unit == 'raid' and parentName and RAID_KINDS[parentName:match('^miniuiRaid(%a+)') or '']
	local partyPet = unit and unit:match('^partypet%d') ~= nil
	local small = unit == 'targettarget' or unit == 'pet' or partyPet
	if party or raid then
		LayoutParty(self, raid == 'large')
		-- Out of range members fade.
		self.Range = { insideAlpha = 1, outsideAlpha = 0.5 }
	elseif boss then
		self:SetSize(PartySize(self))
		LayoutParty(self)
	elseif small then
		LayoutSmall(self, partyPet)
	else
		Layout(self)
	end

	self.Health.UpdateColor = UpdateHealthColor
	-- Flat hostile/neutral colours.
	self.Health.colorReaction = unit == 'target' or unit == 'targettarget' or boss

	-- Roles; on target of target, to see who has aggro while off-tanking.
	if party or raid or unit == 'targettarget' then
		AddRoleCorner(self)
	end

	if small then
		return
	end

	-- Your DoTs' remaining damage (dotprediction.lua), before the bar's text
	-- is lifted above the prediction bars.
	if unit == 'target' then
		ns.unitframes.AddDoTPrediction(self)
	end
	AddPredictions(self)

	if self.Power then
		self.Power.frequentUpdates = true
		self.Power.colorDisconnected = true
		self.Power.colorTapping = true
		self.Power.colorPower = true
		self.Power.PostUpdateColor = PostUpdatePowerColor
	end

	local compact = party or boss or raid
	local length = NAME_LENGTH[raid or (boss and 'boss') or (party and 'party')] or 22
	self:Tag(self.NameText, ('[miniui:namecolor][miniui:name(%d)]'):format(length))
	if self.Health.Text then
		self:Tag(self.Health.Text, '[miniui:health]')
	end
	if not compact then
		self:Tag(self.Power.Text, '[perpp]')
		self:Tag(self.LevelText, '[miniui:level]')
	end

	if party or raid == 'small' then
		ns.auras.AttachParty(self, self.Health)
	end

	if unit == 'target' then
		ns.auras.AttachTarget(self)
	elseif unit == 'player' then
		ns.auras.AttachPlayer(self)
	end
end

-- Health text: 'Dead', 'Ghost' or 'Offline' in place of the percentage, not
-- before it (oUF joins separate tags, giving 'Dead0'). Status checks that
-- come back hidden are skipped and the percentage shows.
oUF.Tags.Methods['miniui:health'] = function(unit)
	local connected = UnitIsConnected(unit)
	if ns.IsKnown(connected) and not connected then
		return 'Offline'
	end
	local dead, ghost = UnitIsDead(unit), UnitIsGhost(unit)
	if ns.IsKnown(dead) and dead then
		return 'Dead'
	elseif ns.IsKnown(ghost) and ghost then
		return 'Ghost'
	end
	return string.format('%d', UnitHealthPercent(unit, true, CurveConstants.ScaleTo100))
end
oUF.Tags.Events['miniui:health'] = 'UNIT_HEALTH UNIT_MAXHEALTH UNIT_CONNECTION PARTY_MEMBER_ENABLE PARTY_MEMBER_DISABLE'

-- [miniui:name(n)]: the name, abbreviated to n characters (ns.AbbreviateName),
-- players as "Firstname L.", creatures as "S. F. Scavenger". Without an
-- argument it's the full name. A hidden player check counts as a creature.
-- The name comes from oUF's own [name] tag: on this client UnitName returns
-- only a player's first name, and oUF knows to ask NameUtil for the full one.
oUF.Tags.Methods['miniui:name'] = function(unit, realUnit, max)
	local isPlayer = UnitIsPlayer(unit)
	local person = ns.IsKnown(isPlayer) and isPlayer
	return ns.AbbreviateName(oUF.Tags.Methods.name(unit, realUnit), tonumber(max), person)
end
oUF.Tags.Events['miniui:name'] = 'UNIT_NAME_UPDATE'

-- Power text follows the fast power event, like the bar (frequentUpdates),
-- instead of the throttled UNIT_POWER_UPDATE.
oUF.Tags.Events.perpp = 'UNIT_MAXPOWER UNIT_POWER_FREQUENT'

oUF:RegisterStyle('miniui', Style)

-- Shared with dev tools.
ns.unitframes = {
	Layout = Layout,
	PartySize = PartySize,
	RaidSize = RaidSize,
	CreateBar = CreateBar, -- nameplates
	UpdateHealthColor = UpdateHealthColor,
	ApplyCastColors = ApplyCastColors,
	ApplyHealthColors = ApplyHealthColors,
	ApplyPowerColors = ApplyPowerColors,
	LiftText = LiftText, -- nameplates
}
