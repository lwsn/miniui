local addonName, ns = ...

-- Objective tracker, replacing Blizzard's (Blizzard_ObjectiveTracker). Same
-- structure as Blizzard's, rebuilt on our own frames:
--
--   tracker   top left of the screen; its header collapses everything
--   module    one section (Quests, World Quests, Scenario...): a header that
--             collapses it, then blocks
--   block     one tracked thing (a quest): title plus lines
--   line      one objective, optionally followed by a progress or timer bar
--
-- Modules live in their own files and fill themselves in LayoutContents the
-- way Blizzard's do: GetBlock, SetHeader, AddObjective, LayoutBlock.
-- LayoutBlock returns false once a block doesn't fit in the height left
-- (the tracker stops above the chat's edit box), and the module stops there, so what
-- sorts first is what's shown. Modules with `priority` (scenario, bonus
-- objectives) take their room first, as in Blizzard's.
--
-- Text sits on the game world, so it's outlined, like the chat tabs.
--
-- Blizzard's tracker stays loaded but parented to a hidden frame: its
-- modules keep running, and its quest module is what adds auto quest
-- pop-ups, which we read back. Quest items are on their own bar above the
-- tracker (tracker/itembar.lua), since secure buttons can't follow blocks
-- that move in combat.

local WIDTH = 260 -- UI units
local BOTTOM_GAP = 10 -- kept free above the chat's edit box
local HEADER_HEIGHT = 18 -- tracker and module header rows
local TOP_PADDING = 8 -- tracker header to the first module
local MODULE_SPACING = 12
local INDENT = 20 -- block text from the module's left edge; POI markers sit in it
local BAR_HEIGHT = 14 -- progress and timer bars, border included
local POI_SIZE = 14
local ITEM_TAG_SIZE = 14 -- quest item icon at a block's top right

local FONTS = {
	header = { 'semibold', 14 }, -- tracker and module headers
	title = { 'semibold', 13 }, -- block titles (quest names)
	line = { 'regular', 13 }, -- objectives
	group = { 'semibold', 12 }, -- zone headers inside a module
	small = { 'semibold', 11 }, -- bar text, POI glyphs
}

-- Text colours. Blizzard's tracker colours (OBJECTIVE_TRACKER_COLOR) are
-- too dim on the world, so their hover colours are the defaults here; hovering
-- a block lifts its title a little further. `reverse` is the hover colour.
local COLORS = {
	Module = { 1, 0.82, 0 },
	Group = { 0.85, 0.85, 0.85 },
	GroupHighlight = { 1, 1, 1 },
	Normal = { 1, 1, 1 },
	Header = { 1, 0.82, 0 },
	HeaderHighlight = { 1, 0.93, 0.6 },
	Complete = { 0.7, 0.7, 0.7 },
	Failed = { 1, 0.1, 0.1 },
	TimeLeft = { 1, 0.1, 0.1 },
}
COLORS.Group.reverse = COLORS.GroupHighlight
COLORS.GroupHighlight.reverse = COLORS.Group
COLORS.Header.reverse = COLORS.HeaderHighlight
COLORS.HeaderHighlight.reverse = COLORS.Header

local PROGRESS_COLOR = { 0.22, 0.36, 0.62 } -- Blizzard's bright blue, muted
local TIMER_COLOR = { 0.55, 0.38, 0.14 }
local POI_COLORS = {
	progress = { 0.15, 0.15, 0.15 },
	complete = { 0.55, 0.42, 0.05 },
	world = { 0.16, 0.30, 0.50 },
}
local POI_GLYPHS = { progress = '•', complete = '?', world = '!' }
local SELECTED_EDGE = { 1, 0.82, 0 }

local T = {
	WIDTH = WIDTH,
	COLORS = COLORS,
	DASH_SHOW = 1,
	DASH_HIDE = 2, -- keeps the dash's room
	DASH_COLLAPSE = 3, -- text starts where the dash would be
	modules = {},
	collapsed = false,
	collapsedGroups = {}, -- zone headers, by name (tracker/quests.lua)
}

-- Collapsed state, saved per character (miniuiTrackerDB): the whole tracker,
-- modules by key, and zone groups by name; plus module settings
-- (T.GetSetting / T.SetSetting). Loaded on ADDON_LOADED.
local db
ns.tracker = T

local hidden = CreateFrame('Frame')
hidden:Hide()

-- Fonts -------------------------------------------------------------------------

local fonts = {}
for key, def in pairs(FONTS) do
	local font = CreateFont('miniuiTracker' .. key .. 'Font')
	font:SetFont(ns.media.font[def[1]], def[2], 'OUTLINE')
	font:SetShadowOffset(0, 0)
	font:SetShadowColor(0, 0, 0, 0)
	font:SetJustifyH('LEFT')
	font:SetJustifyV('TOP')
	fonts[key] = font
end
T.fonts = fonts

-- Frame and pixel helpers ---------------------------------------------------------

local frame = CreateFrame('Frame', 'miniuiTracker', UIParent)
frame:SetFrameStrata('LOW')
frame:Hide()
T.frame = frame

local function Px()
	return ns.Pixels(frame, 1)
end

-- Rounds a UI-unit length to whole pixels; zero stays zero.
local function Snap(v)
	local px = Px()
	return math.floor(v / px + 0.5) * px
end
T.Snap = Snap

function T.IsSecret(...)
	if not issecretvalue then
		return false
	end
	for i = 1, select('#', ...) do
		if issecretvalue((select(i, ...))) then
			return true
		end
	end
	return false
end

local function Text(parent, font, layer)
	local fs = parent:CreateFontString(nil, layer or 'ARTWORK')
	fs:SetFontObject(fonts[font])
	return fs
end

-- Sets a font string's text and colour, returns its height in whole pixels.
local function SetText(fs, text, colorStyle, highlighted)
	fs:SetHeight(0) -- clears a stale height so GetHeight measures the new text
	fs:SetText(text)
	if highlighted and colorStyle.reverse then
		colorStyle = colorStyle.reverse
	end
	fs:SetTextColor(colorStyle[1], colorStyle[2], colorStyle[3])
	fs.colorStyle = colorStyle
	return Snap(fs:GetHeight())
end

local dashWidth
local function DashWidth()
	if not dashWidth then
		local fs = Text(hidden, 'line')
		fs:SetText(QUEST_DASH)
		local width = math.ceil(fs:GetUnboundedStringWidth() / Px()) * Px()
		if width <= 0 then
			return Snap(8) -- font not ready yet; measure again next time
		end
		dashWidth = width
	end
	return dashWidth
end

-- Headers --------------------------------------------------------------------------

-- A clickable header row: label on the left, +/- on the right.
local function CreateHeader(parent, text)
	local button = CreateFrame('Button', nil, parent)
	button:RegisterForClicks('LeftButtonUp')
	button.Text = Text(button, 'header')
	button.Text:SetPoint('LEFT')
	button.Text:SetWordWrap(false)
	button.Text:SetText(text or '')
	button.Text:SetTextColor(unpack(COLORS.Module))
	button.Toggle = Text(button, 'header')
	button.Toggle:SetPoint('RIGHT')
	button.Toggle:SetTextColor(unpack(COLORS.Group))
	button.Text:SetPoint('RIGHT', button.Toggle, 'LEFT', -4, 0)
	button:SetScript('OnEnter', function(self)
		self.Toggle:SetTextColor(1, 1, 1)
	end)
	button:SetScript('OnLeave', function(self)
		self.Toggle:SetTextColor(unpack(COLORS.Group))
	end)
	function button:SetCollapsed(collapsed)
		self.Toggle:SetText(collapsed and '+' or '–')
	end
	button:SetCollapsed(false)
	return button
end

-- Bars ------------------------------------------------------------------------------

local function CreateBar(parent)
	local bar = CreateFrame('Frame', nil, parent)
	local border = bar:CreateTexture(nil, 'BACKGROUND')
	border:SetAllPoints()
	border:SetColorTexture(0, 0, 0, 1)

	local status = CreateFrame('StatusBar', nil, bar)
	status:SetStatusBarTexture(ns.media.texture)
	bar.Bar = status

	local bg = status:CreateTexture(nil, 'BACKGROUND')
	bg:SetAllPoints()
	bg:SetTexture(ns.media.texture)
	bar.bg = bg

	-- On the dark fill, so no outline (outline is only for text on the world).
	local label = ns.CreateText(status, FONTS.small[2], FONTS.small[1])
	label:SetPoint('CENTER')
	bar.Label = label

	function bar:SetColor(color)
		local shade, tint = ns.colors.BG_SHADE, ns.colors.TEXT_TINT
		status:SetStatusBarColor(color[1], color[2], color[3])
		bg:SetVertexColor(color[1] * shade, color[2] * shade, color[3] * shade)
		label:SetTextColor(color[1] + (1 - color[1]) * tint, color[2] + (1 - color[2]) * tint, color[3] + (1 - color[3]) * tint)
	end

	function bar:SetPercent(percent)
		status:SetMinMaxValues(0, 100)
		status:SetValue(percent)
		label:SetFormattedText(PERCENTAGE_STRING, percent)
	end
	return bar
end

local function TimerOnUpdate(bar)
	local left = bar.duration - (GetTime() - bar.startTime)
	if left < 0 then
		left = 0
		if not bar.expired then
			bar.expired = true
			T:MarkDirty()
		end
	end
	bar.Bar:SetValue(left)
	bar.Label:SetText(SecondsToClock(left))
end

-- POI markers ------------------------------------------------------------------------

-- A small square in the block's left margin: Blizzard's map pin button,
-- flattened. Click to supertrack the quest, again to stop.
local function POIOnClick(self)
	PlaySound(SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON)
	if C_SuperTrack.GetSuperTrackedQuestID() == self.questID then
		C_SuperTrack.SetSuperTrackedQuestID(0)
	else
		C_SuperTrack.SetSuperTrackedQuestID(self.questID)
	end
end

local function CreatePOI(block)
	local button = CreateFrame('Button', nil, block)
	button:RegisterForClicks('LeftButtonUp')
	button.edge = button:CreateTexture(nil, 'BACKGROUND')
	button.edge:SetAllPoints()
	button.fill = button:CreateTexture(nil, 'BORDER')
	button.glyph = Text(button, 'small', 'OVERLAY')
	button.glyph:SetPoint('CENTER')
	button:SetScript('OnClick', POIOnClick)
	return button
end

-- Lines -----------------------------------------------------------------------------

local function CreateLine(block)
	local line = CreateFrame('Frame', nil, block)
	line.Dash = Text(line, 'line')
	line.Dash:SetPoint('TOPLEFT')
	line.Dash:SetText(QUEST_DASH)
	line.Text = Text(line, 'line')
	line.Icon = line:CreateTexture(nil, 'ARTWORK')
	line.Icon:SetSize(12, 12)
	line.Icon:SetPoint('TOPRIGHT', line.Text, 'TOPLEFT', -1, 0)
	line.Icon:Hide()
	return line
end

-- Blocks ----------------------------------------------------------------------------

local Block = {}

function Block:Reset()
	self.used = false
	self.height = 0
	self.rightEdgeOffset = 0
	self.spacingBelow = nil
	self.poiQuestID = nil
	self.itemTexture = nil
	self.width = WIDTH - (self.offsetX or self.module.blockOffsetX)
	for _, line in pairs(self.lines) do
		line.used = false
	end
	if self.ItemTag then
		self.ItemTag:Hide()
		self.ItemTag.edge:Hide()
	end
	if self.Toggle then
		self.Toggle:Hide()
	end
end

-- A +/- at the block's top right, lined up with the module headers' toggles
-- (group headers that collapse). Call before SetHeader.
function Block:SetToggle(collapsed)
	if not self.Toggle then
		self.Toggle = Text(self, 'group')
		self.Toggle:SetPoint('TOPRIGHT')
	end
	self.Toggle:SetText(collapsed and '+' or '–')
	self.Toggle:SetTextColor(unpack(COLORS.Group))
	self.Toggle:Show()
	self.rightEdgeOffset = self.rightEdgeOffset - Snap(14)
end

-- Reserves room at the block's top right for a small quest item icon, which
-- shows the quest has an item on the item bar. Call before SetHeader.
function Block:SetItemTag(texture)
	if not self.ItemTag then
		local tag = self:CreateTexture(nil, 'ARTWORK')
		tag:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		self.ItemTag = tag
		local edge = self:CreateTexture(nil, 'BORDER')
		edge:SetColorTexture(0, 0, 0, 1)
		edge:SetPoint('TOPLEFT', tag, 'TOPLEFT', -Px(), Px())
		edge:SetPoint('BOTTOMRIGHT', tag, 'BOTTOMRIGHT', Px(), -Px())
		tag.edge = edge
	end
	local size = Snap(ITEM_TAG_SIZE)
	self.ItemTag:SetSize(size, size)
	self.ItemTag:ClearAllPoints()
	self.ItemTag:SetPoint('TOPRIGHT', -Px(), -Px())
	self.ItemTag:SetTexture(texture)
	self.ItemTag:Show()
	self.ItemTag.edge:Show()
	self.rightEdgeOffset = self.rightEdgeOffset - size - Snap(6)
	self.minHeight = size + 2 * Px()
end

function Block:SetHeader(text, colorStyle, font)
	local fs = self.HeaderText
	if not text or text == '' then
		fs:SetText('')
		fs:Hide()
		self.HeaderButton:Hide()
		self.height = 0
		return
	end
	fs:SetFontObject(fonts[font or 'title'])
	fs:SetWidth(self.width + self.rightEdgeOffset)
	fs:SetMaxLines(2)
	fs:Show()
	self.HeaderButton:Show()
	self.headerColor = colorStyle or COLORS.Header
	self.height = SetText(fs, text, self.headerColor, self.isHighlighted)
end

function Block:GetLine(key)
	local line = self.lines[key]
	if not line then
		line = tremove(self.freeLines) or CreateLine(self)
		self.lines[key] = line
	end
	line.used = true
	line:Show()
	return line
end

function Block:GetExistingLine(key)
	return self.lines[key]
end

function Block:FreeUnusedLines()
	for key, line in pairs(self.lines) do
		if not line.used then
			self.lines[key] = nil
			line:Hide()
			tinsert(self.freeLines, line)
		end
	end
end

-- Next region's top, below everything added so far.
function Block:NextOffset(spacing)
	if self.height > 0 then
		return self.height + (spacing or self.module.lineSpacing)
	end
	return 0
end

function Block:AddObjective(key, text, useFullHeight, dashStyle, colorStyle)
	local line = self:GetLine(key)
	dashStyle = dashStyle or T.DASH_SHOW
	line.Dash:SetShown(dashStyle == T.DASH_SHOW)
	line.Icon:Hide()

	local top = self:NextOffset()
	local textX = dashStyle == T.DASH_COLLAPSE and 0 or DashWidth()
	local width = self.width + self.rightEdgeOffset
	line:ClearAllPoints()
	line:SetPoint('TOPLEFT', self, 'TOPLEFT', 0, -top)
	line.Text:ClearAllPoints()
	line.Text:SetPoint('TOPLEFT', textX, 0)
	line.Text:SetWidth(width - textX)
	line.Text:SetMaxLines(useFullHeight and 0 or 2)
	local height = SetText(line.Text, text, colorStyle or COLORS.Normal, self.isHighlighted)
	line:SetSize(width, height)
	line.Dash:SetTextColor(unpack(self.isHighlighted and COLORS.Normal or COLORS.Normal))
	self.height = top + height
	return line
end

function Block:AddBar(key, spacing)
	local module = self.module
	local bar = module.bars[key]
	if not bar then
		bar = tremove(module.freeBars) or CreateBar(module.Contents)
		module.bars[key] = bar
	end
	bar.used = true
	bar:SetScript('OnUpdate', nil)
	bar:SetParent(self)
	local top = self:NextOffset(spacing)
	local x = DashWidth()
	local width = self.width + self.rightEdgeOffset - x
	local height = Snap(BAR_HEIGHT)
	bar:ClearAllPoints()
	bar:SetPoint('TOPLEFT', self, 'TOPLEFT', x, -top)
	bar:SetSize(width, height)
	bar.Bar:ClearAllPoints()
	bar.Bar:SetPoint('TOPLEFT', Px(), -Px())
	bar.Bar:SetPoint('BOTTOMRIGHT', -Px(), Px())
	bar:Show()
	self.height = top + height
	return bar
end

-- Progress bar; `key` should be unique within the module.
function Block:AddProgressBar(key, percent, spacing)
	local bar = self:AddBar(key, spacing)
	bar:SetColor(PROGRESS_COLOR)
	bar:SetPercent(percent or 0)
	return bar
end

-- Countdown from `startTime` (GetTime) over `duration` seconds.
function Block:AddTimerBar(key, duration, startTime)
	local bar = self:AddBar(key)
	bar:SetColor(TIMER_COLOR)
	bar.duration, bar.startTime, bar.expired = duration, startTime, false
	bar.Bar:SetMinMaxValues(0, duration)
	bar:SetScript('OnUpdate', TimerOnUpdate)
	TimerOnUpdate(bar)
	return bar
end

-- POI marker for a quest: style is 'progress', 'complete' or 'world'.
function Block:SetPOI(questID, style, selected)
	if not GetCVarBool('questPOI') then
		return
	end
	local poi = self.POI or CreatePOI(self)
	self.POI = poi
	local size = Snap(POI_SIZE)
	local px = Px()
	poi:SetSize(size, size)
	poi:ClearAllPoints()
	poi:SetPoint('TOPRIGHT', self, 'TOPLEFT', -Snap(4), 0)
	poi.fill:ClearAllPoints()
	poi.fill:SetPoint('TOPLEFT', px, -px)
	poi.fill:SetPoint('BOTTOMRIGHT', -px, px)
	poi.fill:SetColorTexture(unpack(POI_COLORS[style]))
	if selected then
		poi.edge:SetColorTexture(unpack(SELECTED_EDGE))
	else
		poi.edge:SetColorTexture(0, 0, 0, 1)
	end
	poi.glyph:SetText(POI_GLYPHS[style])
	poi.questID = questID
	self.poiQuestID = questID
	poi:Show()
end

function Block:SetHighlighted(highlighted)
	self.isHighlighted = highlighted
	if self.HeaderText:IsShown() and self.headerColor then
		local c = highlighted and self.headerColor.reverse or self.headerColor
		self.HeaderText:SetTextColor(c[1], c[2], c[3])
		if self.Toggle and self.Toggle:IsShown() then
			self.Toggle:SetTextColor(c[1], c[2], c[3])
		end
	end
	local dash = highlighted and COLORS.Normal or COLORS.Normal
	for _, line in pairs(self.lines) do
		local style = line.Text.colorStyle
		if style and style.reverse then
			line.Text:SetTextColor(unpack(style.reverse))
			line.Text.colorStyle = style.reverse
		end
		line.Dash:SetTextColor(unpack(dash))
	end
end

local function HeaderOnClick(button, mouseButton)
	local block = button:GetParent()
	block.module:OnBlockHeaderClick(block, mouseButton)
end

local function HeaderOnEnter(button)
	local block = button:GetParent()
	block:SetHighlighted(true)
	block.module:OnBlockHeaderEnter(block)
end

local function HeaderOnLeave(button)
	local block = button:GetParent()
	block:SetHighlighted(false)
	block.module:OnBlockHeaderLeave(block)
end

-- Blocks without a header (scenario bonus steps) take the mouse themselves.
local function BlockOnEnter(block)
	block:SetHighlighted(true)
	block.module:OnBlockHeaderEnter(block)
end

local function BlockOnLeave(block)
	block:SetHighlighted(false)
	block.module:OnBlockHeaderLeave(block)
end

local function BlockOnMouseUp(block, mouseButton)
	block.module:OnBlockHeaderClick(block, mouseButton)
end

local function CreateBlock(module)
	local block = CreateFrame('Frame', nil, module.Contents)
	Mixin(block, Block)
	block.module = module
	block.lines = {}
	block.freeLines = {}
	block.HeaderText = Text(block, 'title')
	block.HeaderText:SetPoint('TOPLEFT')
	local button = CreateFrame('Button', nil, block)
	button:SetPoint('TOPLEFT', block.HeaderText, 'TOPLEFT')
	button:SetPoint('BOTTOMRIGHT', block.HeaderText, 'BOTTOMRIGHT')
	button:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
	button:SetScript('OnClick', HeaderOnClick)
	button:SetScript('OnEnter', HeaderOnEnter)
	button:SetScript('OnLeave', HeaderOnLeave)
	block.HeaderButton = button
	block:SetScript('OnEnter', BlockOnEnter)
	block:SetScript('OnLeave', BlockOnLeave)
	block:SetScript('OnMouseUp', BlockOnMouseUp)
	block:EnableMouse(false)
	return block
end

-- Modules ---------------------------------------------------------------------------

local Module = {
	blockOffsetX = INDENT,
	fromHeaderOffsetY = 6, -- header to first block
	fromBlockOffsetY = 10, -- between blocks
	lineSpacing = 3, -- between lines in a block
	priority = false,
}

function Module:OnEvent()
	self:MarkDirty()
end

function Module:MarkDirty()
	T:MarkDirty()
end

function Module:SetHeader(text)
	self.Header.Text:SetText(text)
end

function Module:OnBlockHeaderClick() end

-- The module's own header: collapses it. Modules can override (and call
-- this for the plain click).
function Module:OnHeaderClick()
	self:ToggleCollapsed()
end
function Module:OnBlockHeaderEnter() end
function Module:OnBlockHeaderLeave() end
function Module:LayoutContents() end

function Module:ToggleCollapsed()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	self:SetCollapsed(not self.collapsed)
	if db and self.key then
		db.modules[self.key] = self.collapsed or nil
	end
end

function Module:SetCollapsed(collapsed)
	self.collapsed = collapsed
	self.Contents:SetShown(not collapsed)
	self.Header:SetCollapsed(collapsed)
	T:MarkDirty()
end

-- `id` is any key unique within the module. `offsetX` overrides the indent
-- (group headers sit further left).
function Module:GetBlock(id, offsetX)
	local block = self.blocks[id]
	if not block then
		block = tremove(self.freeBlocks) or CreateBlock(self)
		self.blocks[id] = block
		block.id = id
	end
	block.offsetX = offsetX
	block.isGroup = nil
	block.minHeight = nil
	block:EnableMouse(false)
	block:Reset()
	return block
end

function Module:GetExistingBlock(id)
	return self.blocks[id]
end

function Module:FreeBlock(block)
	self.blocks[block.id] = nil
	for _, line in pairs(block.lines) do
		line.used = false
	end
	block:FreeUnusedLines()
	if block.POI then
		block.POI:Hide()
	end
	block:Hide()
	block:ClearAllPoints()
	block.isHighlighted = false
	if self.OnFreeBlock then
		self:OnFreeBlock(block)
	end
	tinsert(self.freeBlocks, block)
end

-- Places the block below the previous one if it fits. False means no room
-- (or the module is collapsed): stop adding blocks.
function Module:LayoutBlock(block)
	self.hasTriedBlocks = true
	local spacing = self.lastBlock and (self.lastBlock.spacingBelow or self.fromBlockOffsetY) or self.fromHeaderOffsetY
	spacing = Snap(spacing)
	local height = math.max(block.height, block.minHeight or 0)
	if self.contentsHeight + spacing + height > self.availableHeight then
		self.hasSkippedBlocks = true
		return false
	end
	self.hasContents = true
	if self.collapsed then
		self.hasSkippedBlocks = true
		return false
	end

	block:ClearAllPoints()
	block:SetPoint('TOPLEFT', self, 'TOPLEFT', block.offsetX or self.blockOffsetX, -(self.contentsHeight + spacing))
	block:SetSize(block.width, height)
	block.used = true
	block:Show()
	if block.POI and block.poiQuestID == nil then
		block.POI:Hide()
	end
	block:FreeUnusedLines()
	self.contentsHeight = self.contentsHeight + spacing + height
	self.lastBlock = block
	return true
end

function Module:BeginLayout(available)
	self.availableHeight = available
	self.contentsHeight = Snap(HEADER_HEIGHT)
	self.lastBlock = nil
	self.hasContents = false
	self.hasTriedBlocks = false
	self.hasSkippedBlocks = false
	for _, block in pairs(self.blocks) do
		block.used = false
	end
	for _, bar in pairs(self.bars) do
		bar.used = false
	end
end

function Module:EndLayout()
	for _, block in pairs(self.blocks) do
		if not block.used then
			self:FreeBlock(block)
		end
	end
	for key, bar in pairs(self.bars) do
		if not bar.used then
			self.bars[key] = nil
			bar:SetScript('OnUpdate', nil)
			bar:Hide()
			tinsert(self.freeBars, bar)
		end
	end
	if self.hasContents and not T.collapsed then
		self:SetHeight(self.contentsHeight)
		self:Show()
	else
		self:Hide()
	end
end

function Module:Update(available)
	self:BeginLayout(available)
	if available > 0 then
		xpcall(self.LayoutContents, CallErrorHandler, self)
	end
	self:EndLayout()
	return self:GetContentsHeight(), self:IsTruncated()
end

function Module:GetContentsHeight()
	return self.hasContents and self.contentsHeight or 0
end

function Module:IsTruncated()
	if self.hasTriedBlocks and not self.hasContents then
		return true
	end
	return self.hasSkippedBlocks and not self.collapsed
end

local function IsEventValid(event)
	if C_EventUtils and C_EventUtils.IsEventValid then
		return C_EventUtils.IsEventValid(event)
	end
	return true
end

-- def: key (for the saved collapsed state), order (Blizzard's module
-- order), headerText, events, and any Module
-- field or method to override.
function T:NewModule(def)
	local module = CreateFrame('Frame', nil, frame)
	Mixin(module, Module, def)
	module:Hide()
	module.blocks, module.freeBlocks = {}, {}
	module.bars, module.freeBars = {}, {}

	module.Header = CreateHeader(module, def.headerText)
	module.Header:SetPoint('TOPLEFT')
	module.Header:SetPoint('TOPRIGHT')
	module.Header:SetScript('OnClick', function(_, mouseButton)
		module:OnHeaderClick(mouseButton)
	end)
	module.Contents = CreateFrame('Frame', nil, module)
	module.Contents:SetAllPoints()

	-- Through a closure, so modules can override OnEvent after creation.
	module:SetScript('OnEvent', function(self, ...)
		self:OnEvent(...)
	end)
	for _, event in ipairs(def.events or {}) do
		if IsEventValid(event) then
			module:RegisterEvent(event)
		end
	end

	tinsert(self.modules, module)
	table.sort(self.modules, function(a, b)
		return a.order < b.order
	end)
	return module
end

-- Saved per character with the collapsed state; nil until it's loaded.
function T.GetSetting(key)
	return db and db.settings[key]
end

function T.SetSetting(key, value)
	if db then
		db.settings[key] = value
	end
end

-- Tracker header and layout ----------------------------------------------------------

local header = CreateHeader(frame, TRACKER_ALL_OBJECTIVES)
header:SetPoint('TOPLEFT')
header:SetPoint('TOPRIGHT')
header:SetScript('OnClick', function()
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	T.collapsed = not T.collapsed
	header:SetCollapsed(T.collapsed)
	if db then
		db.collapsed = T.collapsed or nil
	end
	T:MarkDirty()
end)

-- Top left, ns.layout.edge from both edges; below the
-- quest item bar while it shows (tracker/itembar.lua).
local function Place()
	local px = Px()
	local edge = ns.layout.EdgePixels(frame) * px
	local top = edge
	local items = T.itemBar
	if items and items:IsShown() and items:GetBottom() then
		top = math.floor((UIParent:GetTop() - items:GetBottom()) / px + 0.5) * px
			+ math.floor(items.gap / px + 0.5) * px
	end
	frame:SetSize(Snap(WIDTH), frame:GetHeight() > 0 and frame:GetHeight() or Snap(HEADER_HEIGHT))
	frame:ClearAllPoints()
	frame:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', edge, -top)
	header:SetHeight(Snap(HEADER_HEIGHT))
	for _, module in ipairs(T.modules) do
		module:SetWidth(Snap(WIDTH))
		module.Header:SetHeight(Snap(HEADER_HEIGHT))
	end
end

-- Height from the tracker's top down to just above the chat's edit box
-- (chat/chat.lua puts it above the tab row; it's there even while hidden).
local function MaxHeight()
	local top = frame:GetTop()
	if not top then
		return 0
	end
	local bottom = 0
	local editBox = _G.ChatFrame1EditBox
	if editBox and editBox:GetTop() then
		bottom = editBox:GetTop()
	end
	return top - bottom - BOTTOM_GAP
end

local function Disabled()
	return C_GameRules and Enum.GameRule and Enum.GameRule.ObjectiveTrackerDisabled
		and C_GameRules.IsGameRuleActive(Enum.GameRule.ObjectiveTrackerDisabled)
end

local function Update()
	if Disabled() then
		frame:Hide()
		return
	end
	Place()

	local available = MaxHeight() - Snap(HEADER_HEIGHT) - Snap(TOP_PADDING)
	local spacing = Snap(MODULE_SPACING)

	-- Modules with priority take their room first.
	for _, module in ipairs(T.modules) do
		if module.priority then
			local used, truncated = module:Update(available)
			if truncated then
				available = 0
			elseif used > 0 then
				available = available - used - spacing
			end
		end
	end

	local previous
	local height = Snap(HEADER_HEIGHT)
	for _, module in ipairs(T.modules) do
		if not module.priority then
			module:Update(available)
		end
		local used = module:GetContentsHeight()
		if used > 0 then
			if not module.priority then
				available = available - used - spacing
			end
			module:ClearAllPoints()
			if previous then
				module:SetPoint('TOPLEFT', previous, 'BOTTOMLEFT', 0, -spacing)
				height = height + spacing + used
			else
				module:SetPoint('TOPLEFT', frame, 'TOPLEFT', 0, -(Snap(HEADER_HEIGHT) + Snap(TOP_PADDING)))
				height = height + Snap(TOP_PADDING) + used
			end
			previous = module
		end
		if module:IsTruncated() then
			available = 0
		end
	end

	if previous then
		frame:SetHeight(T.collapsed and Snap(HEADER_HEIGHT) or height)
		frame:Show()
	else
		frame:Hide()
	end
end

local driver = CreateFrame('Frame')
driver:Hide()
driver:SetScript('OnUpdate', function(self)
	self:Hide()
	Update()
end)

-- Re-lays out the tracker on the next frame (many events arrive together).
function T:MarkDirty()
	driver:Show()
end

-- Shared helpers for modules -----------------------------------------------------------

-- Objective counts in progress ("3/8") in a soft yellow, as Kaliel's Tracker does.
local PARTIAL = '|cffd0b84c%s|r'
function T.ColorCounts(text)
	if not text or T.IsSecret(text) then
		return text
	end
	return (text:gsub('(%d+)%s*/%s*(%d+)', function(have, need)
		local h, n = tonumber(have), tonumber(need)
		if h and n and h > 0 and h < n then
			return PARTIAL:format(have .. '/' .. need)
		end
	end))
end

-- Opens a quest on the world map. Selecting it and opening the map directly
-- (SylingTracker's approach) keeps our taint out of Blizzard's quest map code.
-- Opening the map is protected in combat, so it's refused there.
function T.OpenQuest(questID)
	if InCombatLockdown() then
		UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, 1, 0.1, 0.1)
		return
	end
	if C_Map.OpenWorldMap then
		local mapID = GetQuestUiMapID and GetQuestUiMapID(questID)
		if not mapID or mapID == 0 then
			mapID = C_Map.GetBestMapForUnit('player')
		end
		C_QuestLog.SetSelectedQuest(questID)
		C_Map.OpenWorldMap(mapID)
	elseif QuestMapFrame_OpenToQuestDetails then
		QuestMapFrame_OpenToQuestDetails(questID)
	end
end

-- Shift-click: link into chat. True if handled.
function T.TryInsertQuestLink(questID)
	if ChatFrameUtil and ChatFrameUtil.TryInsertQuestLinkForQuestID then
		return ChatFrameUtil.TryInsertQuestLinkForQuestID(questID)
	elseif ChatEdit_TryInsertQuestLinkForQuestID then
		return ChatEdit_TryInsertQuestLinkForQuestID(questID)
	end
end

function T.InsertLink(link)
	if not link then
		return false
	end
	if ChatFrameUtil and ChatFrameUtil.InsertLink then
		return ChatFrameUtil.InsertLink(link)
	elseif ChatEdit_InsertLink then
		return ChatEdit_InsertLink(link)
	end
end

function T.ChatLinkClick()
	if not IsModifiedClick('CHATLINK') then
		return false
	end
	if ChatFrameUtil and ChatFrameUtil.GetActiveWindow then
		return ChatFrameUtil.GetActiveWindow() ~= nil
	end
	return ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() ~= nil
end

-- Squared distance to a quest, huge when it's not on this continent.
function T.QuestDistance(questID)
	local distance, onContinent = C_QuestLog.GetDistanceSqToQuest(questID)
	if distance and onContinent and not T.IsSecret(distance) then
		return distance
	end
	return math.huge
end

-- Tooltips for blocks open to the tracker's right, level with the block.
function T.AnchorTooltip(block)
	GameTooltip:SetOwner(block, 'ANCHOR_NONE')
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint('TOPLEFT', block, 'TOPRIGHT', Snap(24), 0)
end

function T.ContextMenu(generator)
	MenuUtil.CreateContextMenu(frame, generator)
end

-- Distance sorting: re-sort every second while the player moves.
T.onMove = {}
local ticker
local function Tick()
	T:MarkDirty()
	for _, fn in ipairs(T.onMove) do
		fn()
	end
end

-- Blizzard's tracker ----------------------------------------------------------------

local function HideBlizzard()
	local blizzard = _G.ObjectiveTrackerFrame
	if not blizzard then
		return
	end
	blizzard:SetParent(hidden)
	-- Its managed-frame container may reparent it on layout; send it back.
	hooksecurefunc(blizzard, 'SetParent', function(self, parent)
		if parent ~= hidden then
			self:SetParent(hidden)
		end
	end)
end

frame:RegisterEvent('PLAYER_ENTERING_WORLD')
frame:RegisterEvent('UI_SCALE_CHANGED')
frame:RegisterEvent('DISPLAY_SIZE_CHANGED')
frame:RegisterEvent('PLAYER_STARTED_MOVING')
frame:RegisterEvent('PLAYER_STOPPED_MOVING')
frame:RegisterEvent('ZONE_CHANGED')
frame:RegisterEvent('ZONE_CHANGED_NEW_AREA')
frame:RegisterEvent('QUEST_ACCEPTED')
frame:SetScript('OnEvent', function(_, event, arg)
	if event == 'PLAYER_STARTED_MOVING' then
		if not ticker then
			ticker = C_Timer.NewTicker(1, Tick)
		end
	elseif event == 'PLAYER_STOPPED_MOVING' then
		if ticker then
			ticker:Cancel()
			ticker = nil
		end
		Tick()
	elseif event == 'QUEST_ACCEPTED' then
		-- Blizzard's tracker watches new quests (autoQuestWatch); it's hidden
		-- but still loaded, so that keeps working. Nothing to do here.
		T:MarkDirty()
	else
		dashWidth = nil -- the scale may have changed
		T:MarkDirty()
	end
end)

EventUtil.ContinueOnAddOnLoaded('Blizzard_ObjectiveTracker', HideBlizzard)

EventUtil.ContinueOnAddOnLoaded(addonName, function()
	if type(miniuiTrackerDB) ~= 'table' then
		miniuiTrackerDB = {}
	end
	db = miniuiTrackerDB
	db.modules = type(db.modules) == 'table' and db.modules or {}
	db.groups = type(db.groups) == 'table' and db.groups or {}
	db.settings = type(db.settings) == 'table' and db.settings or {}
	T.collapsedGroups = db.groups
	T.collapsed = db.collapsed == true
	header:SetCollapsed(T.collapsed)
	for _, module in ipairs(T.modules) do
		if module.key and db.modules[module.key] then
			module:SetCollapsed(true)
		end
	end
	T:MarkDirty()
end)
