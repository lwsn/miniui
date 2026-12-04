local _, ns = ...
local T = ns.tracker

-- Quest items on a bar of their own (SylingTracker's item bar), closest
-- quest first, so the first button is always the item you most likely want
-- (Kaliel's Tracker's "active button"). It has a key binding: "Closest quest
-- item" in the key bindings, in a miniui section of its own (Bindings.xml).
--
-- A row at the top left of the screen, in the stance bar's wide buttons
-- (actionbars/stance.lua), ns.layout.edge from each edge of the corner,
-- buttons sharing their 1px border. The tracker starts below it while it
-- shows (tracker/core.lua). Using a quest item is protected,
-- so these are secure buttons: the bar is fixed in place, and its contents
-- (which items, in what order) only change out of combat. Cooldowns, counts
-- and range still update in combat.
--
-- Items come from watched quests, bonus objectives in the area, and watched
-- world quests. A completed quest keeps its item only if the item is still
-- meant to show (showItemWhenComplete).

local MAX_BUTTONS = 6
local GAP = 6 -- UI units between the bar and the tracker below it
local RANGE_INTERVAL = 0.2
local OUT_OF_RANGE = { 1, 0.3, 0.3 } -- as the action bars

_G['BINDING_NAME_CLICK miniuiQuestItem1:LeftButton'] = 'Closest quest item'

local holder = CreateFrame('Frame', 'miniuiQuestItems', UIParent)
holder:SetFrameStrata('LOW')
holder:Hide()
T.itemBar = holder
holder.gap = GAP

local buttons = {}
local pending = false

-- Buttons ----------------------------------------------------------------------------

local function LogIndex(button)
	return button.questID and C_QuestLog.GetLogIndexForQuestID(button.questID)
end

local function UpdateCooldown(button)
	local index = LogIndex(button)
	if not index then
		return
	end
	-- A duration object carries hidden values straight to the widgets.
	local start, duration, enable = GetQuestLogSpecialItemCooldown(index)
	if not (issecretvalue and issecretvalue(enable)) and (not enable or enable == 0) then
		start, duration = 0, 0
	end
	button.duration = button.duration or C_DurationUtil.CreateDuration()
	button.duration:SetTimeFromStart(start or 0, duration or 0)
	button.cooldown:SetCooldownFromDurationObject(button.duration)
	ns.SetButtonTimer(button, button.duration)
end

local function UpdateRange(button)
	local index = LogIndex(button)
	local inRange = index and IsQuestLogSpecialItemInRange(index)
	if inRange == 0 then
		button.icon:SetVertexColor(unpack(OUT_OF_RANGE))
	else
		button.icon:SetVertexColor(1, 1, 1)
	end
end

local function OnUpdate(button, elapsed)
	button.rangeTimer = (button.rangeTimer or 0) - elapsed
	if button.rangeTimer <= 0 then
		button.rangeTimer = RANGE_INTERVAL
		UpdateRange(button)
	end
end

local function OnEnter(button)
	local index = LogIndex(button)
	if index then
		GameTooltip_SetDefaultAnchor(GameTooltip, button)
		GameTooltip:SetQuestLogSpecialItem(index)
	end
end

local function OnLeave()
	GameTooltip:Hide()
end

local function CreateButton(i)
	local button = CreateFrame('Button', 'miniuiQuestItem' .. i, holder, 'SecureActionButtonTemplate')
	button:RegisterForClicks('AnyUp', 'AnyDown') -- the template honours the cast-on-key-down setting
	button:SetAttribute('type', 'item')
	ns.SkinButton(button, true)
	button.binding = 'CLICK miniuiQuestItem' .. i .. ':LeftButton'
	button:SetScript('OnEnter', OnEnter)
	button:SetScript('OnLeave', OnLeave)
	button:SetScript('OnUpdate', OnUpdate)
	buttons[i] = button
	return button
end

-- Data ------------------------------------------------------------------------------

local function AddQuest(items, seen, questID)
	if seen[questID] then
		return
	end
	seen[questID] = true
	local index = C_QuestLog.GetLogIndexForQuestID(questID)
	if not index then
		return
	end
	local link, texture, charges, showWhenComplete = GetQuestLogSpecialItemInfo(index)
	if not link then
		return
	end
	if C_QuestLog.IsComplete(questID) and not showWhenComplete then
		return
	end
	tinsert(items, {
		questID = questID,
		link = link,
		texture = texture,
		charges = charges,
		distance = T.QuestDistance(questID),
	})
end

local function Collect()
	local items, seen = {}, {}
	for i = 1, C_QuestLog.GetNumQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
		if questID then
			AddQuest(items, seen, questID)
		end
	end
	for _, questID in ipairs(GetTasksTable()) do
		local isInArea = GetTaskInfo(questID)
		if isInArea then
			AddQuest(items, seen, questID)
		end
	end
	for i = 1, C_QuestLog.GetNumWorldQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForWorldQuestWatchIndex(i)
		if questID then
			AddQuest(items, seen, questID)
		end
	end
	table.sort(items, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.questID < b.questID
	end)
	return items
end

-- Layout ------------------------------------------------------------------------------

local function Refresh()
	if InCombatLockdown() then
		pending = true
		return
	end
	pending = false

	local items = Collect()
	local count = math.min(#items, MAX_BUTTONS)
	local px = ns.Pixels(holder, 1)
	local size = ns.layout.ButtonPixels(holder)
	local tall = ns.layout.WideButtonPixels(holder)
	local step = size + ns.layout.buttonSpacing

	holder:ClearAllPoints()
	holder:SetPoint('TOPLEFT', UIParent, 'TOPLEFT',
		ns.layout.EdgePixels(holder) * px, -ns.layout.EdgePixels(holder) * px)
	holder:SetSize(math.max(1, ns.layout.GridPixels(holder, math.max(count, 1))) * px, tall * px)

	for i = 1, count do
		local item = items[i]
		local button = buttons[i] or CreateButton(i)
		button:SetSize(size * px, tall * px)
		ns.CropWideIcon(button, size, tall)
		button:ClearAllPoints()
		button:SetPoint('TOPLEFT', holder, 'TOPLEFT', (i - 1) * step * px, 0)
		button:SetAttribute('item', item.link)
		button.questID = item.questID
		button.icon:SetTexture(item.texture)
		button.icon:Show()
		button.Count:SetText((item.charges and item.charges > 1) and item.charges or '')
		ns.UpdateHotkey(button)
		UpdateCooldown(button)
		UpdateRange(button)
		button:Show()
	end
	for i = count + 1, #buttons do
		buttons[i]:Hide()
		buttons[i]:SetAttribute('item', nil)
		buttons[i].questID = nil
	end
	if holder:IsShown() ~= (count > 0) then
		holder:SetShown(count > 0)
		T:MarkDirty() -- the tracker moves below the bar, or back up
	end
end

-- Re-sort as you move, with the tracker.
tinsert(T.onMove, Refresh)

local throttled = false
local function Schedule()
	if throttled then
		return
	end
	throttled = true
	C_Timer.After(0.2, function()
		throttled = false
		Refresh()
	end)
end

holder:RegisterEvent('PLAYER_ENTERING_WORLD')
holder:RegisterEvent('QUEST_LOG_UPDATE')
holder:RegisterEvent('QUEST_WATCH_LIST_CHANGED')
holder:RegisterEvent('ZONE_CHANGED_NEW_AREA')
holder:RegisterEvent('PLAYER_REGEN_ENABLED')
holder:RegisterEvent('BAG_UPDATE_COOLDOWN')
holder:RegisterEvent('UPDATE_BINDINGS')
holder:RegisterEvent('UI_SCALE_CHANGED')
holder:RegisterEvent('DISPLAY_SIZE_CHANGED')
holder:SetScript('OnEvent', function(_, event)
	if event == 'BAG_UPDATE_COOLDOWN' then
		for _, button in ipairs(buttons) do
			if button:IsShown() then
				UpdateCooldown(button)
			end
		end
	elseif event == 'UPDATE_BINDINGS' then
		for _, button in ipairs(buttons) do
			ns.UpdateHotkey(button)
		end
	elseif event == 'PLAYER_REGEN_ENABLED' then
		if pending then
			Refresh()
		end
	else
		Schedule()
	end
end)
