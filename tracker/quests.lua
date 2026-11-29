local _, ns = ...
local T = ns.tracker
local C = T.COLORS

-- Watched quests, campaign included, grouped under their quest log header
-- (usually the zone) and sorted by distance: the group holding the closest
-- quest first (the current zone's group before all), closest quest first
-- within each group. Shift-click the Quests header to drop the grouping: one
-- list, closest first (saved per character). Distance re-sorts while moving
-- (tracker/core.lua), and since the tracker cuts off at its max height,
-- what's far away drops off.
--
-- Titles get a short prefix in the style of Kaliel's Tracker: quest level
-- (only below max level) and tags, e.g. [62d!] for a daily dungeon quest,
-- [58+] for an elite (group) one. Prefix and title take the quest log's
-- difficulty colour, unsoftened: outlined text on the world doesn't need
-- the unit frames' contrast tuning. Zone headers count
-- the zone's quests: (complete/tracked/total).
-- Auto quest pop-ups ("Click to complete") come first.

local GROUP_SPACING = 3 -- zone header to its first quest
local GROUP_OFFSET = 0 -- zone headers sit at the module's left edge
local PREFIX = '[%s] '
local HOVER_LIGHTEN = 0.3 -- hovered titles mix toward white
local CHECK = CreateAtlasMarkup('ui-questtracker-tracker-check', 14, 14)

local TAGS = {
	[Enum.QuestTag.Group] = '+', -- elite
	[Enum.QuestTag.Dungeon] = 'd',
	[Enum.QuestTag.Heroic] = 'hc',
	[Enum.QuestTag.Raid] = 'r',
	[Enum.QuestTag.Raid10] = 'r10',
	[Enum.QuestTag.Raid25] = 'r25',
	[Enum.QuestTag.Scenario] = 's',
	[Enum.QuestTag.Account] = 'a',
	[Enum.QuestTag.PvP] = 'pvp',
	[Enum.QuestTag.Legendary] = 'leg',
}
if Enum.QuestTag.Delve then
	TAGS[Enum.QuestTag.Delve] = 'de'
end

local module = T:NewModule({
	key = 'quests',
	order = 3,
	headerText = TRACKER_HEADER_QUESTS,
	events = {
		'QUEST_LOG_UPDATE', 'QUEST_WATCH_LIST_CHANGED', 'QUEST_AUTOCOMPLETE', 'SUPER_TRACKING_CHANGED',
		'QUEST_TURNED_IN', 'QUEST_POI_UPDATE', 'SUPER_TRACKING_PATH_UPDATED', 'PLAYER_MONEY',
		'PLAYER_LEVEL_UP',
	},
})

-- Data --------------------------------------------------------------------------------

local function IsBelowMaxLevel()
	local max = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion()
	return max and UnitLevel('player') < max
end

local function QuestLevel(info)
	local level = (info.difficultyLevel and info.difficultyLevel > 0) and info.difficultyLevel or info.level
	return level and level > 0 and level or nil
end

-- Title colours by Blizzard's difficulty colour, each with a lighter hover
-- colour.
local titleColors = {}

local function TitleColor(info)
	local level = QuestLevel(info)
	local c = level and GetQuestDifficultyColor and GetQuestDifficultyColor(level)
	if not c then return end
	if not titleColors[c] then
		local r, g, b, t = c.r, c.g, c.b, HOVER_LIGHTEN
		titleColors[c] = { r, g, b, reverse = { r + (1 - r) * t, g + (1 - g) * t, b + (1 - b) * t } }
	end
	return titleColors[c]
end

local function Prefix(questID, info)
	local parts = ''
	if IsBelowMaxLevel() and QuestLevel(info) then
		parts = tostring(QuestLevel(info))
	end
	local tag = ''
	local tagInfo = C_QuestLog.GetQuestTagInfo(questID)
	if tagInfo and TAGS[tagInfo.tagID] then
		tag = TAGS[tagInfo.tagID]
	end
	if C_QuestLog.IsAccountQuest and C_QuestLog.IsAccountQuest(questID) and tag ~= 'a' then
		tag = '•' .. tag
	end
	if info.frequency == Enum.QuestFrequency.Daily then
		tag = tag .. '!'
	elseif info.frequency == Enum.QuestFrequency.Weekly
		or (Enum.QuestFrequency.ResetByScheduler and info.frequency == Enum.QuestFrequency.ResetByScheduler) then
		tag = tag .. '!!'
	end
	parts = parts .. tag
	return parts ~= '' and PREFIX:format(parts) or ''
end

local function ShouldDisplay(info)
	if info.isHidden or info.isTask or info.isBounty then
		return false
	end
	return not (C_QuestLog.IsQuestDisabledForSession and C_QuestLog.IsQuestDisabledForSession(info.questID))
end

local function CurrentZoneName()
	local mapID = C_Map.GetBestMapForUnit('player')
	local info = mapID and C_Map.GetMapInfo(mapID)
	return info and info.name
end

local function ByDistance(a, b)
	if a.distance ~= b.distance then
		return a.distance < b.distance
	end
	return a.questID < b.questID
end

-- Groups of { name, distance, quests = { { questID, info, distance } },
-- complete, total }, sorted. Only zones with a tracked quest; complete and
-- total count all the zone's quests, tracked or not.
local function Collect()
	local groups, counts = {}, {}
	local header = MISCELLANEOUS or ''
	local numEntries = C_QuestLog.GetNumQuestLogEntries()
	for i = 1, numEntries do
		local info = C_QuestLog.GetInfo(i)
		if info then
			if info.isHeader then
				header = info.title
			elseif ShouldDisplay(info) then
				local group = counts[header]
				if not group then
					group = { name = header, distance = math.huge, quests = {}, complete = 0, total = 0 }
					counts[header] = group
				end
				group.total = group.total + 1
				if C_QuestLog.IsComplete(info.questID) then
					group.complete = group.complete + 1
				end
				if C_QuestLog.GetQuestWatchType(info.questID) ~= nil then
					if #group.quests == 0 then
						tinsert(groups, group)
					end
					local distance = T.QuestDistance(info.questID)
					tinsert(group.quests, { questID = info.questID, info = info, logIndex = i, distance = distance })
					if distance < group.distance then
						group.distance = distance
					end
				end
			end
		end
	end

	local zone = CurrentZoneName()
	for _, group in ipairs(groups) do
		group.current = group.name == zone
		table.sort(group.quests, ByDistance)
	end
	table.sort(groups, function(a, b)
		if a.current ~= b.current then
			return a.current
		end
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.name < b.name
	end)
	return groups
end

-- Layout ------------------------------------------------------------------------------

local function AddObjectives(block, questID, logIndex, isComplete)
	local numObjectives = GetNumQuestLeaderBoards(logIndex)
	local sequenced = IsQuestSequenced(questID)
	for index = 1, numObjectives do
		local text, objectiveType, finished = GetQuestLogLeaderBoard(index, logIndex, true)
		if text then
			if finished then
				-- Done objectives stay, greyed and without a dash, unless the
				-- quest reveals objectives one at a time.
				if not sequenced and not isComplete then
					block:AddObjective(index, text, true, T.DASH_HIDE, C.Complete)
				end
			else
				block:AddObjective(index, T.ColorCounts(text), true)
				if objectiveType == 'progressbar' then
					block:AddProgressBar(questID, GetQuestProgressBarPercent(questID))
				end
			end
		end
	end
end

local function AddWaypoint(block, questID, format)
	local waypoint = C_QuestLog.GetNextWaypointText(questID)
	if waypoint then
		block:AddObjective('Waypoint', format and WAYPOINT_OBJECTIVE_FORMAT_OPTIONAL:format(waypoint) or waypoint, true)
		return true
	end
end

local function AddQuest(entry, playerMoney)
	local questID, info, logIndex = entry.questID, entry.info, entry.logIndex
	local isComplete = C_QuestLog.IsComplete(questID)
	local isSuperTracked = questID == C_SuperTrack.GetSuperTrackedQuestID()
	local focused = QuestMapFrame_GetFocusedQuestID and QuestMapFrame_GetFocusedQuestID() == questID
	local showWaypoint = isSuperTracked or focused

	local block = module:GetBlock(questID)
	block.questLogIndex = logIndex
	block.isAutoComplete = info.isAutoComplete

	local _, item, _, showWhenComplete = GetQuestLogSpecialItemInfo(logIndex)
	if item and (not isComplete or showWhenComplete) then
		block:SetItemTag(item)
	end

	-- Ready to turn in: a check after the title instead of a line saying so.
	local check = isComplete and (' ' .. CHECK) or ''
	block:SetHeader(Prefix(questID, info) .. (info.title or '') .. check, TitleColor(info))

	if isComplete then
		if info.isAutoComplete then
			block:AddObjective('ClickComplete', QUEST_WATCH_CLICK_TO_COMPLETE, true, T.DASH_HIDE)
		else
			local completion = GetQuestLogCompletionText(logIndex)
			if completion then
				if showWaypoint then
					AddWaypoint(block, questID, true)
				end
				block:AddObjective('QuestComplete', completion, true, T.DASH_HIDE)
			else
				AddWaypoint(block, questID)
			end
		end
	elseif C_QuestLog.IsFailed(questID) then
		block:AddObjective('Failed', FAILED, true, T.DASH_HIDE, C.Failed)
	else
		if showWaypoint then
			AddWaypoint(block, questID, true)
		end
		AddObjectives(block, questID, logIndex, isComplete)
		local requiredMoney = C_QuestLog.GetRequiredMoney(questID)
		if requiredMoney and requiredMoney > playerMoney then
			block:AddObjective('Money', GetMoneyString(playerMoney) .. ' / ' .. GetMoneyString(requiredMoney), true)
		end
		local total, elapsed = C_QuestLog.GetTimeAllowed(questID)
		if total and elapsed and elapsed < total then
			block:AddTimerBar(questID, total, GetTime() - elapsed)
		end
	end

	block:SetPOI(questID, isComplete and 'complete' or 'progress', isSuperTracked)
	return module:LayoutBlock(block)
end

-- Zone headers collapse their quests (click; ctrl-click opens that zone and
-- folds all others). Saved per character, by zone name (T.collapsedGroups,
-- tracker/core.lua).
local function AddGroup(group)
	local collapsed = T.collapsedGroups[group.name]
	local block = module:GetBlock('group:' .. group.name, GROUP_OFFSET)
	block.isGroup = true
	block.groupName = group.name
	block:SetToggle(collapsed)
	local text = ('%s (%d/%d/%d)'):format(group.name, group.complete, #group.quests, group.total)
	block:SetHeader(text, C.Group, 'group')
	block.spacingBelow = not collapsed and GROUP_SPACING or nil
	return module:LayoutBlock(block), collapsed
end

-- Auto quest pop-ups: added by Blizzard's (hidden) quest tracker, read here.
local function AddPopUps()
	for i = 1, GetNumAutoQuestPopUps() do
		local questID, popUpType = GetAutoQuestPopUp(i)
		local title = questID and C_QuestLog.GetTitleForQuestID(questID)
		if title and title ~= '' and not C_QuestLog.IsQuestBounty(questID) then
			local block = module:GetBlock('popup:' .. questID .. popUpType)
			block.popUpQuestID, block.popUpType = questID, popUpType
			block:SetHeader(title, C.HeaderHighlight)
			if popUpType == 'COMPLETE' then
				local text = C_QuestLog.IsQuestTask(questID) and QUEST_WATCH_POPUP_CLICK_TO_COMPLETE_TASK or QUEST_WATCH_POPUP_CLICK_TO_COMPLETE
				block:AddObjective('PopUp', text, true, T.DASH_HIDE)
			else
				block:AddObjective('PopUp', QUEST_WATCH_POPUP_QUEST_DISCOVERED, true, T.DASH_HIDE)
				block:AddObjective('PopUp2', QUEST_WATCH_POPUP_CLICK_TO_VIEW, true, T.DASH_HIDE)
			end
			if not module:LayoutBlock(block) then
				return false
			end
		end
	end
	return true
end

function module:LayoutContents()
	local _, instanceType = IsInInstance()
	if instanceType == 'arena' then
		return
	end

	local _, numQuests = C_QuestLog.GetNumQuestLogEntries()
	local max = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
	if numQuests and max then
		self:SetHeader(('%s (%d/%d)'):format(TRACKER_HEADER_QUESTS, numQuests, max))
	end

	if not AddPopUps() then
		return
	end
	local money = GetMoney()
	local groups = Collect()
	self.groupNames = {}
	for _, group in ipairs(groups) do
		tinsert(self.groupNames, group.name)
	end
	if T.GetSetting('ungrouped') then
		local all = {}
		for _, group in ipairs(groups) do
			for _, entry in ipairs(group.quests) do
				tinsert(all, entry)
			end
		end
		table.sort(all, ByDistance)
		for _, entry in ipairs(all) do
			if not AddQuest(entry, money) then
				return
			end
		end
		return
	end
	for _, group in ipairs(groups) do
		local added, collapsed = AddGroup(group)
		if not added then
			return
		end
		if not collapsed then
			for _, entry in ipairs(group.quests) do
				if not AddQuest(entry, money) then
					return
				end
			end
		end
	end
end

-- Interaction -------------------------------------------------------------------------

-- Shift-click: zone groups on or off.
function module:OnHeaderClick()
	if IsShiftKeyDown() then
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		T.SetSetting('ungrouped', not T.GetSetting('ungrouped') or nil)
		self:MarkDirty()
		return
	end
	self:ToggleCollapsed()
end

local function ClickPopUp(block)
	local questID = block.popUpQuestID
	if block.popUpType == 'OFFER' then
		ShowQuestOffer(questID)
	else
		ShowQuestComplete(questID)
	end
	RemoveAutoQuestPopUp(questID)
	module:MarkDirty()
end

function module:OnBlockHeaderClick(block, mouseButton)
	if block.isGroup then
		if mouseButton == 'LeftButton' then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if IsControlKeyDown() then
				-- Only this zone open: fold every other zone in the list.
				for _, name in ipairs(self.groupNames or {}) do
					T.collapsedGroups[name] = name ~= block.groupName or nil
				end
			else
				T.collapsedGroups[block.groupName] = not T.collapsedGroups[block.groupName] or nil
			end
			self:MarkDirty()
		end
		return
	end
	if block.popUpQuestID then
		if mouseButton == 'LeftButton' then
			ClickPopUp(block)
		end
		return
	end
	local questID = block.id
	if T.TryInsertQuestLink(questID) then
		return
	end
	if mouseButton ~= 'RightButton' then
		if IsModifiedClick('QUESTWATCHTOGGLE') then
			C_QuestLog.RemoveQuestWatch(questID)
		elseif block.isAutoComplete and C_QuestLog.IsComplete(questID) then
			RemoveAutoQuestPopUp(questID)
			ShowQuestComplete(questID)
		else
			T.OpenQuest(questID)
		end
		return
	end

	T.ContextMenu(function(_, root)
		root:CreateTitle(C_QuestLog.GetTitleForQuestID(questID))
		if C_SuperTrack.GetSuperTrackedQuestID() ~= questID then
			root:CreateButton(SUPER_TRACK_QUEST, function()
				C_SuperTrack.SetSuperTrackedQuestID(questID)
			end)
		else
			root:CreateButton(STOP_SUPER_TRACK_QUEST, function()
				C_SuperTrack.SetSuperTrackedQuestID(0)
			end)
		end
		root:CreateButton(OBJECTIVES_SHOW_QUEST_MAP, function()
			T.OpenQuest(questID)
		end)
		root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
			C_QuestLog.RemoveQuestWatch(questID)
		end)
		if C_QuestLog.IsPushableQuest(questID) and IsInGroup() then
			root:CreateButton(SHARE_QUEST, function()
				QuestLogPushQuest(C_QuestLog.GetLogIndexForQuestID(questID))
			end)
		end
		if QuestMapQuestOptions_AbandonQuest
			and (not C_QuestLog.CanAbandonQuest or C_QuestLog.CanAbandonQuest(questID)) then
			root:CreateButton(ABANDON_QUEST_ABBREV, function()
				QuestMapQuestOptions_AbandonQuest(questID)
			end)
		end
	end)
end

-- In a group: who else has the quest and how far they are.
function module:OnBlockHeaderEnter(block)
	if block.isGroup or block.popUpQuestID or not IsInGroup() then
		return
	end
	T.AnchorTooltip(block)
	GameTooltip:SetQuestPartyProgress(block.id)
end

function module:OnBlockHeaderLeave()
	GameTooltip:Hide()
end
