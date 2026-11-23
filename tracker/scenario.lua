local _, ns = ...
local T = ns.tracker
local C = T.COLORS

-- Scenarios, dungeons, delves and Mythic+. A port of Blizzard's
-- ScenarioObjectiveTracker, flattened to text:
--   stage block   "Stage 2" (or "Final Stage") and the stage name, then the
--                 criteria; weighted stages get a progress bar instead
--   Mythic+       keystone level, a countdown bar for the time limit, deaths
--                 and the time they cost, affixes
-- Left out for now: Blizzard's stage art, scenario spell buttons (they'd need
-- secure buttons), UI widgets (delve and zone status), Proving Grounds and
-- Maw buffs. Takes its room before other modules, as in Blizzard's.

local module = T:NewModule({
	key = 'scenario',
	order = 1,
	priority = true,
	headerText = TRACKER_HEADER_SCENARIO,
	fromBlockOffsetY = 6,
	events = {
		'SCENARIO_UPDATE', 'SCENARIO_CRITERIA_UPDATE', 'SCENARIO_COMPLETED', 'SCENARIO_CRITERIA_SHOW_STATE_UPDATE',
		'CHALLENGE_MODE_START', 'CHALLENGE_MODE_COMPLETED', 'CHALLENGE_MODE_RESET', 'CHALLENGE_MODE_DEATH_COUNT_UPDATED',
		'WORLD_STATE_TIMER_START', 'WORLD_STATE_TIMER_STOP', 'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED_NEW_AREA',
		'ACTIVE_DELVE_DATA_UPDATE',
	},
})

-- Mythic+ ---------------------------------------------------------------------------

-- The running keystone timer: timerID, elapsed seconds and the time limit.
local function ChallengeTimer()
	if not GetWorldElapsedTimers then
		return
	end
	for _, timerID in ipairs({ GetWorldElapsedTimers() }) do
		local _, elapsed, timerType = GetWorldElapsedTime(timerID)
		if timerType == Enum.WorldElapsedTimerTypes.ChallengeMode then
			local mapID = C_ChallengeMode.GetActiveChallengeMapID()
			if mapID then
				local _, _, timeLimit = C_ChallengeMode.GetMapUIInfo(mapID)
				if timeLimit and not T.IsSecret(elapsed, timeLimit) then
					return elapsed, timeLimit
				end
			end
		end
	end
end

local function AddChallenge()
	local elapsed, timeLimit = ChallengeTimer()
	if not elapsed then
		return true
	end
	local block = module:GetBlock('challenge')
	local level, affixes = C_ChallengeMode.GetActiveKeystoneInfo()
	block:SetHeader(CHALLENGE_MODE_POWER_LEVEL:format(level or 0), C.HeaderHighlight)
	block:AddTimerBar('challenge', timeLimit, GetTime() - elapsed)

	local count, timeLost = C_ChallengeMode.GetDeathCount()
	if count and count > 0 and not T.IsSecret(count, timeLost) then
		local text = CHALLENGE_MODE_DEATH_COUNT_TITLE:format(count)
		if timeLost and timeLost > 0 then
			text = text .. ' (-' .. SecondsToClock(timeLost) .. ')'
		end
		block:AddObjective('deaths', text, nil, T.DASH_COLLAPSE, C.Failed)
	end

	if affixes and #affixes > 0 then
		local names = {}
		for _, affixID in ipairs(affixes) do
			names[#names + 1] = C_ChallengeMode.GetAffixInfo(affixID)
		end
		block:AddObjective('affixes', table.concat(names, ', '), nil, T.DASH_COLLAPSE, C.Complete)
	end
	return module:LayoutBlock(block)
end

-- Stage and criteria --------------------------------------------------------------------

local function AddCriteria(block, numCriteria)
	for index = 1, numCriteria do
		local info = C_ScenarioInfo.GetCriteriaInfo(index)
		if info and not T.IsSecret(info.quantity, info.completed, info.duration) then
			local text = info.description
			if not info.isWeightedProgress and not info.isFormatted then
				text = ('%d/%d %s'):format(info.quantity, info.totalQuantity, info.description)
			end
			local line
			if info.completed then
				line = block:AddObjective(index, text, nil, T.DASH_HIDE, C.Complete)
				line.Icon:SetAtlas('ui-questtracker-tracker-check', false)
			else
				line = block:AddObjective(index, T.ColorCounts(text), nil, T.DASH_HIDE)
				line.Icon:SetAtlas('ui-questtracker-objective-nub', false)
			end
			line.Icon:Show()
			if info.isWeightedProgress and not info.completed then
				block:AddProgressBar('criteria' .. index, info.quantity)
			end
			if info.duration > 0 and info.elapsed <= info.duration then
				block:AddTimerBar('timer' .. index, info.duration, GetTime() - info.elapsed)
			end
		end
	end
end

local function AddStage(scenarioType, flags, currentStage, numStages)
	local stageName, stageDescription, numCriteria, _, _, _, _, _, _, weightedProgress = C_Scenario.GetStepInfo()
	local completed = currentStage > numStages
	local block = module:GetBlock('stage')
	block.stageName, block.stageDescription = stageName, stageDescription

	if completed then
		local dungeon = scenarioType == LE_SCENARIO_TYPE_USE_DUNGEON_DISPLAY
		block:SetHeader(dungeon and DUNGEON_COMPLETED or SCENARIO_COMPLETED_GENERIC, C.Complete)
		return module:LayoutBlock(block)
	end

	if flags and bit.band(flags, SCENARIO_FLAG_SUPRESS_STAGE_TEXT) == SCENARIO_FLAG_SUPRESS_STAGE_TEXT then
		block:SetHeader(stageName, C.HeaderHighlight)
	else
		local stage = currentStage == numStages and SCENARIO_STAGE_FINAL or SCENARIO_STAGE:format(currentStage)
		block:SetHeader(stage, C.HeaderHighlight)
		if stageName and stageName ~= '' then
			block:AddObjective('name', stageName, true, T.DASH_COLLAPSE, C.Header)
		end
	end

	if C_Scenario.ShouldShowCriteria() then
		if weightedProgress then
			if stageDescription and stageDescription ~= '' then
				block:AddObjective('description', stageDescription, true, T.DASH_HIDE)
			end
			if not T.IsSecret(weightedProgress) then
				block:AddProgressBar('weighted', weightedProgress)
			end
		else
			AddCriteria(block, numCriteria or 0)
		end
	end
	return module:LayoutBlock(block)
end

function module:LayoutContents()
	local name, currentStage, numStages, flags, _, _, _, _, _, scenarioType = C_Scenario.GetInfo()
	if not numStages or numStages == 0 then
		return
	end

	if scenarioType == LE_SCENARIO_TYPE_CHALLENGE_MODE then
		self:SetHeader(name)
	elseif scenarioType == LE_SCENARIO_TYPE_USE_DUNGEON_DISPLAY then
		self:SetHeader(TRACKER_HEADER_DUNGEON)
	else
		self:SetHeader(name)
	end

	if scenarioType == LE_SCENARIO_TYPE_CHALLENGE_MODE and not AddChallenge() then
		return
	end
	AddStage(scenarioType, flags, currentStage, numStages)
end

-- Hovering the stage: its name and description, as Blizzard's stage art does.
function module:OnBlockHeaderEnter(block)
	if block.id ~= 'stage' or not block.stageName then
		return
	end
	T.AnchorTooltip(block)
	GameTooltip_SetTitle(GameTooltip, block.stageName)
	if block.stageDescription and block.stageDescription ~= '' then
		GameTooltip_AddNormalLine(GameTooltip, block.stageDescription)
	end
	GameTooltip:Show()
end

function module:OnBlockHeaderLeave()
	GameTooltip:Hide()
end
