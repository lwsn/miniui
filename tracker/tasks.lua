local _, ns = ...
local T = ns.tracker
local C = T.COLORS

-- Bonus objectives and world quests: area tasks you're standing in, scenario
-- bonus steps, and watched world quests. A port of Blizzard's
-- BonusObjectiveTracker and WorldQuestObjectiveTracker without the
-- animations, banners and reward toasts. Hovering a task shows its rewards.
-- Both are sorted by distance like the quests, nearest first.

-- Shared ----------------------------------------------------------------------------

local function HasRewards(questID)
	return GetQuestLogRewardXP(questID) > 0
		or (C_QuestInfoSystem.HasQuestRewardCurrencies and C_QuestInfoSystem.HasQuestRewardCurrencies(questID))
		or GetNumQuestLogRewards(questID) > 0
		or GetQuestLogRewardMoney(questID) > 0
end

local function ShowRewardsTooltip(block, isWorldQuest)
	local questID = block.id
	if type(questID) ~= 'number' then
		return
	end
	if questID < 0 then
		-- Scenario bonus step: its reward comes from a quest.
		questID = C_Scenario.GetBonusStepRewardQuestID(-questID)
		if not questID or questID == 0 then
			return
		end
	elseif C_QuestLog.IsQuestFlaggedCompleted(questID) then
		return
	end
	if HaveQuestRewardData(questID) and not HasRewards(questID) then
		return
	end

	T.AnchorTooltip(block)
	if not HaveQuestRewardData(questID) then
		GameTooltip:AddLine(RETRIEVING_DATA, RED_FONT_COLOR:GetRGB())
		GameTooltip_SetTooltipWaitingForData(GameTooltip, true)
	else
		if isWorldQuest then
			QuestUtils_AddQuestTypeToTooltip(GameTooltip, questID, NORMAL_FONT_COLOR)
			GameTooltip:AddLine(REWARDS, NORMAL_FONT_COLOR:GetRGB())
		else
			GameTooltip:SetText(REWARDS, NORMAL_FONT_COLOR:GetRGB())
		end
		GameTooltip:AddLine(isWorldQuest and WORLD_QUEST_TOOLTIP_DESCRIPTION or BONUS_OBJECTIVE_TOOLTIP_DESCRIPTION, 1, 1, 1, true)
		GameTooltip:AddLine(' ')
		GameTooltip_AddQuestRewardsToTooltip(GameTooltip, questID, TOOLTIP_QUEST_REWARDS_STYLE_NONE)
		GameTooltip_SetTooltipWaitingForData(GameTooltip, false)
	end
	GameTooltip:Show()
end

-- Time left on a world quest, once it's getting short.
local function AddTimeLeft(block, questID, module)
	if not QuestUtils_ShouldDisplayExpirationWarning(questID) then
		return
	end
	local minutes = C_TaskQuest.GetQuestTimeLeftMinutes(questID)
	if minutes and minutes > 0 and minutes < WORLD_QUESTS_TIME_CRITICAL_MINUTES then
		block:AddObjective('TimeLeft', BONUS_OBJECTIVE_TIME_LEFT:format(SecondsToTime(minutes * 60)), nil, T.DASH_HIDE, C.TimeLeft)
		module.needsTicker = true
	end
end

-- A task's objectives (bonus objective, world quest, threat quest).
local function SetUpQuestBlock(module, block, taskName, numObjectives)
	local questID = block.id
	local isWorldQuest = module.showWorldQuests
	local isComplete = C_QuestLog.IsComplete(questID)
	local isThreat = C_QuestLog.IsThreatQuest(questID)
	local logIndex = C_QuestLog.GetLogIndexForQuestID(questID)

	if logIndex then
		local _, item, _, showWhenComplete = GetQuestLogSpecialItemInfo(logIndex)
		if item and (not isComplete or showWhenComplete) then
			block:SetItemTag(item)
		end
	end

	block:SetHeader(taskName)
	block:EnableMouse(not taskName)

	if QuestUtils_IsQuestWorldQuest(questID) then
		block:SetPOI(questID, 'world', questID == C_SuperTrack.GetSuperTrackedQuestID())
	end

	local showAsCompleted = isThreat and isComplete
	local addedTimeLeft = false
	for index = 1, numObjectives or 0 do
		local text, objectiveType, finished = GetQuestObjectiveInfo(questID, index, false)
		if text then
			if finished then
				if not showAsCompleted then
					local line = block:AddObjective(index, text, nil, T.DASH_HIDE, C.Complete)
					line.Icon:SetAtlas('ui-questtracker-tracker-check', false)
					line.Icon:Show()
				end
			else
				block:AddObjective(index, T.ColorCounts(text))
			end
		end
		if objectiveType == 'progressbar' and not finished then
			if isWorldQuest and not addedTimeLeft then
				AddTimeLeft(block, questID, module)
				addedTimeLeft = true
			end
			block:AddProgressBar(questID, GetQuestProgressBarPercent(questID))
		end
	end
	if showAsCompleted then
		local text = logIndex and GetQuestLogCompletionText(logIndex) or QUEST_WATCH_QUEST_READY
		block:AddObjective('QuestComplete', text, nil, T.DASH_HIDE, C.Complete)
	end
	if isWorldQuest and not addedTimeLeft then
		AddTimeLeft(block, questID, module)
	end
end

local function AddQuest(module, questID, isTrackedWorldQuest)
	local isInArea, _, numObjectives, taskName, displayAsObjective = GetTaskInfo(questID)
	if not numObjectives or not (isTrackedWorldQuest or isInArea) then
		return true
	end
	if displayAsObjective and not module.showWorldQuests then
		module.headerText = TRACKER_HEADER_OBJECTIVE
	end
	local block = module:GetBlock(questID)
	SetUpQuestBlock(module, block, taskName, numObjectives)
	return module:LayoutBlock(block)
end

local function ByDistance(ids)
	local distance = {}
	for _, id in ipairs(ids) do
		distance[id] = T.QuestDistance(id)
	end
	table.sort(ids, function(a, b)
		if distance[a] ~= distance[b] then
			return distance[a] < distance[b]
		end
		return a < b
	end)
	return ids
end

local function OnBlockHeaderClick(module, block, mouseButton)
	local questID = block.id
	if type(questID) ~= 'number' or questID < 0 then
		return
	end
	local isThreat = C_QuestLog.IsThreatQuest(questID)
	if not (module.showWorldQuests or isThreat) then
		return
	end
	if mouseButton == 'LeftButton' then
		if T.TryInsertQuestLink(questID) then
			return
		end
		if IsShiftKeyDown() then
			if QuestUtils_IsQuestWatched(questID) and not isThreat then
				C_QuestLog.RemoveWorldQuestWatch(questID)
			end
		else
			local mapID = C_TaskQuest.GetQuestZoneID(questID)
			if mapID and C_Map.OpenWorldMap then
				C_Map.OpenWorldMap(mapID)
			elseif mapID then
				OpenQuestLog(mapID)
			end
		end
	elseif mouseButton == 'RightButton' and not isThreat and QuestUtils_IsQuestWatched(questID) then
		T.ContextMenu(function(_, root)
			root:CreateTitle(C_TaskQuest.GetQuestInfoByQuestID(questID))
			root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
				C_QuestLog.RemoveWorldQuestWatch(questID)
			end)
		end)
	end
end

local events = {
	'QUEST_LOG_UPDATE', 'QUEST_WATCH_LIST_CHANGED', 'QUEST_ACCEPTED', 'QUEST_REMOVED', 'QUEST_TURNED_IN',
	'SUPER_TRACKING_CHANGED', 'SCENARIO_BONUS_VISIBILITY_UPDATE', 'SCENARIO_CRITERIA_UPDATE', 'SCENARIO_UPDATE',
	'CRITERIA_COMPLETE',
}

-- Bonus objectives -------------------------------------------------------------------

local bonus = T:NewModule({
	key = 'bonus',
	order = 10,
	priority = true,
	headerText = TRACKER_HEADER_BONUS_OBJECTIVES,
	events = events,
})

-- Scenario bonus steps (no header; the first line carries a status icon).
-- A step superseded by another shows until it's done, then the superseding
-- one takes over.
local function AddScenarioBonusSteps(module)
	if not C_Scenario.IsInScenario() then
		return true
	end
	local steps = C_Scenario.GetBonusSteps()
	local superseded = C_Scenario.GetSupersededObjectives and C_Scenario.GetSupersededObjectives() or {}
	local remove = {}
	for _, pair in ipairs(superseded) do
		local by, step = pair[1], pair[2]
		local done = true
		local _, _, numCriteria = C_Scenario.GetStepInfo(step)
		for i = 1, numCriteria or 0 do
			local info = C_ScenarioInfo.GetCriteriaInfoByStep(step, i)
			if info and not info.completed then
				done = false
				break
			end
		end
		remove[done and step or by] = true
	end

	for _, step in ipairs(steps) do
		local _, _, numCriteria, stepFailed, _, _, shouldShow = C_Scenario.GetStepInfo(step)
		if shouldShow and not remove[step] then
			local block = module:GetBlock(-step) -- negative: never collides with quest IDs
			local finished, first = true, nil
			for i = 1, numCriteria do
				local info = C_ScenarioInfo.GetCriteriaInfoByStep(step, i)
				if info and not T.IsSecret(info.quantity, info.completed) then
					local text = info.description
					if not info.isWeightedProgress and not info.isFormatted then
						text = ('%d/%d %s'):format(info.quantity, info.totalQuantity, text)
					end
					local line
					if info.completed then
						line = block:AddObjective(i, text, nil, T.DASH_HIDE, C.Complete)
					elseif info.failed then
						finished = false
						line = block:AddObjective(i, text, nil, T.DASH_HIDE, C.Failed)
					else
						finished = false
						line = block:AddObjective(i, T.ColorCounts(text), nil, T.DASH_HIDE)
					end
					if info.duration > 0 and info.elapsed <= info.duration and not (info.failed or info.completed) then
						block:AddTimerBar(-step * 100 - i, info.duration, GetTime() - info.elapsed)
					end
					first = first or line
				end
			end
			if first then
				first.Icon:SetAtlas(stepFailed and 'ui-questtracker-objective-fail'
					or finished and 'ui-questtracker-tracker-check'
					or 'ui-questtracker-objective-nub', false)
				first.Icon:Show()
			end
			block:EnableMouse(true)
			if not module:LayoutBlock(block) then
				return false
			end
		end
	end
	return true
end

function bonus:LayoutContents()
	self.headerText = TRACKER_HEADER_BONUS_OBJECTIVES
	if AddScenarioBonusSteps(self) then
		local ids = {}
		for _, questID in ipairs(GetTasksTable()) do
			if not QuestUtils_IsQuestWorldQuest(questID) and not QuestUtils_IsQuestWatched(questID) then
				tinsert(ids, questID)
			end
		end
		for _, questID in ipairs(ByDistance(ids)) do
			if not AddQuest(self, questID) then
				break
			end
		end
	end
	if self.hasContents then
		self:SetHeader(self.headerText)
	end
end

bonus.OnBlockHeaderClick = OnBlockHeaderClick

function bonus:OnBlockHeaderEnter(block)
	ShowRewardsTooltip(block, false)
end

function bonus:OnBlockHeaderLeave()
	GameTooltip:Hide()
end

-- World quests ------------------------------------------------------------------------

local world = T:NewModule({
	key = 'worldquests',
	order = 11,
	headerText = TRACKER_HEADER_WORLD_QUESTS,
	events = events,
	showWorldQuests = true,
})

-- World quests in the area first, then watched ones; both by distance.
function world:LayoutContents()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
	self.needsTicker = false

	local local_, watched = {}, {}
	for _, questID in ipairs(GetTasksTable()) do
		if QuestUtils_IsQuestWorldQuest(questID) and not QuestUtils_IsQuestWatched(questID) then
			tinsert(local_, questID)
		end
	end
	for i = 1, C_QuestLog.GetNumWorldQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForWorldQuestWatchIndex(i)
		if questID then
			tinsert(watched, questID)
		end
	end

	local done = false
	for _, questID in ipairs(ByDistance(local_)) do
		if not AddQuest(self, questID) then
			done = true
			break
		end
	end
	if not done then
		for _, questID in ipairs(ByDistance(watched)) do
			if not AddQuest(self, questID, true) then
				break
			end
		end
	end

	-- Time left counts down; refresh it every ten seconds while shown.
	if self.needsTicker then
		self.ticker = C_Timer.NewTimer(10, function()
			self.ticker = nil
			T:MarkDirty()
		end)
	end
end

world.OnBlockHeaderClick = OnBlockHeaderClick

function world:OnBlockHeaderEnter(block)
	ShowRewardsTooltip(block, true)
end

function world:OnBlockHeaderLeave()
	GameTooltip:Hide()
end
