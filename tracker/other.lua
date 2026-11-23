local _, ns = ...
local T = ns.tracker
local C = T.COLORS

-- The smaller sections, ported from Blizzard's modules without animations:
-- collections (appearances and decor), achievements, the Traveler's Log,
-- endeavors (housing initiative tasks) and profession recipes. Shift-click
-- links, the quest-watch modifier untracks, right-click opens a menu.

-- Collections (Blizzard's "Adventure" module) ---------------------------------------------

if C_ContentTracking and ContentTrackingUtil then
	local NAVIGABLE = {
		[Enum.ContentTrackingTargetType.Vendor] = true,
		[Enum.ContentTrackingTargetType.JournalEncounter] = true,
	}

	local adventure = T:NewModule({
		key = 'collections',
		order = 5,
		headerText = ADVENTURE_TRACKING_MODULE_HEADER_TEXT,
		events = {
			'CONTENT_TRACKING_UPDATE', 'TRANSMOG_COLLECTION_SOURCE_ADDED', 'SUPER_TRACKING_CHANGED',
			'TRACKING_TARGET_INFO_UPDATE', 'TRACKABLE_INFO_UPDATE', 'HOUSE_DECOR_ADDED_TO_CHEST',
		},
	})

	local function AddTrackable(trackableType, trackableID)
		local targetType, targetID = C_ContentTracking.GetCurrentTrackingTarget(trackableType, trackableID)
		if not targetType then
			return true
		end
		local block = adventure:GetBlock(ContentTrackingUtil.MakeCombinedID(trackableType, trackableID))
		block.trackableType, block.trackableID = trackableType, trackableID
		block.targetType, block.targetID = targetType, targetID
		block.name = C_ContentTracking.GetTitle(trackableType, trackableID)
		block:SetHeader(block.name)

		local result, mapID = C_ContentTracking.GetBestMapForTrackable(trackableType, trackableID, true)
		local objective = C_ContentTracking.GetObjectiveText(targetType, targetID)
		if objective then
			block:AddObjective(1, objective, true)
		else
			block:AddObjective(1, CONTENT_TRACKING_RETRIEVING_INFO, nil, T.DASH_HIDE)
		end

		if NAVIGABLE[targetType] and objective and result ~= Enum.ContentTrackingResult.DataPending then
			if result ~= Enum.ContentTrackingResult.Success or not mapID then
				block:AddObjective(2, CONTENT_TRACKING_LOCATION_UNAVAILABLE, nil, T.DASH_HIDE)
			else
				local navResult, navigable = C_ContentTracking.IsNavigable(trackableType, trackableID)
				if navResult == Enum.ContentTrackingResult.Failure
					or (navResult == Enum.ContentTrackingResult.Success and not navigable) then
					block:AddObjective(2, CONTENT_TRACKING_ROUTE_UNAVAILABLE, nil, T.DASH_HIDE)
				else
					local superType, superID = C_SuperTrack.GetSuperTrackedContent()
					if superType == trackableType and superID == trackableID then
						local waypoint = C_ContentTracking.GetWaypointText(trackableType, trackableID)
						if waypoint then
							block:AddObjective(2, OPTIONAL_QUEST_OBJECTIVE_DESCRIPTION:format(waypoint))
						end
					end
				end
			end
		end
		return adventure:LayoutBlock(block)
	end

	function adventure:LayoutContents()
		if not ContentTrackingUtil.IsContentTrackingEnabled() then
			return
		end
		for _, trackableType in ipairs(C_ContentTracking.GetCollectableSourceTypes()) do
			for _, trackableID in ipairs(C_ContentTracking.GetTrackedIDs(trackableType)) do
				if not AddTrackable(trackableType, trackableID) then
					return
				end
			end
		end
	end

	local function Untrack(block)
		C_ContentTracking.StopTracking(block.trackableType, block.trackableID, Enum.ContentTrackingStopType.Manual)
	end

	function adventure:OnBlockHeaderClick(block, mouseButton)
		if ContentTrackingUtil.ProcessChatLink(block.trackableType, block.trackableID) then
			return
		end
		if mouseButton ~= 'RightButton' then
			if ContentTrackingUtil.IsTrackingModifierDown() then
				Untrack(block)
			elseif block.trackableType == Enum.ContentTrackingType.Appearance and IsModifiedClick('DRESSUP') then
				DressUpVisual(block.trackableID)
			elseif block.targetType == Enum.ContentTrackingTargetType.Achievement then
				ShowAchievementFrameForAchievement(block.targetID)
			elseif block.targetType == Enum.ContentTrackingTargetType.Profession then
				ProfessionsUtil.OpenProfessionFrameToRecipe(block.targetID)
			else
				ContentTrackingUtil.OpenMapToTrackable(block.trackableType, block.trackableID)
			end
			return
		end
		T.ContextMenu(function(_, root)
			root:CreateTitle(block.name)
			if block.trackableType == Enum.ContentTrackingType.Appearance then
				root:CreateButton(CONTENT_TRACKING_OPEN_JOURNAL_OPTION, function()
					TransmogUtil.OpenCollectionToItem(block.trackableID)
				end)
			end
			root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
				Untrack(block)
			end)
		end)
	end
end

-- Achievements ------------------------------------------------------------------------

local MAX_CRITERIA = 5 -- per achievement, as Blizzard's
local ARENA_CATEGORY = 165

local achievements = T:NewModule({
	key = 'achievements',
	order = 6,
	headerText = TRACKER_HEADER_ACHIEVEMENTS,
	events = { 'CONTENT_TRACKING_UPDATE', 'TRACKED_ACHIEVEMENT_UPDATE', 'TRACKED_ACHIEVEMENT_LIST_CHANGED', 'ACHIEVEMENT_EARNED' },
	timedCriteria = {},
})

-- Timers for achievements without visible criteria arrive only as events.
function achievements:OnEvent(event, ...)
	if event == 'TRACKED_ACHIEVEMENT_UPDATE' then
		local achievementID, criteriaID, elapsed, duration = ...
		if elapsed and duration and GetAchievementNumCriteria(achievementID) == 0 then
			self.timedCriteria[criteriaID] = { achievementID = achievementID, startTime = GetTime() - elapsed, duration = duration }
		end
	end
	self:MarkDirty()
end

local function AddAchievement(achievementID, name, description)
	local block = achievements:GetBlock(achievementID)
	block:SetHeader(name)
	local numCriteria = GetAchievementNumCriteria(achievementID)
	if numCriteria > 0 then
		local shown = 0
		for index = 1, numCriteria do
			local text, criteriaType, completed, _, _, _, flags, assetID, quantityString, _, eligible, duration, elapsed = GetAchievementCriteriaInfo(achievementID, index)
			if not completed then
				if shown == MAX_CRITERIA and numCriteria > MAX_CRITERIA + 1 then
					block:AddObjective('Extra', '...', nil, T.DASH_HIDE)
					break
				end
				if description and bit.band(flags, EVALUATION_TREE_FLAG_PROGRESS_BAR) == EVALUATION_TREE_FLAG_PROGRESS_BAR then
					if quantityString:lower():find('interface\\moneyframe') then
						text = quantityString .. '\n' .. description
					else
						text = quantityString:gsub(' / ', '/') .. ' ' .. description
					end
				elseif criteriaType == CRITERIA_TYPE_ACHIEVEMENT and assetID then
					text = select(2, GetAchievementInfo(assetID))
				end
				block:AddObjective(index, T.ColorCounts(text), nil, T.DASH_SHOW, eligible and C.Normal or C.Failed)
				shown = shown + 1
				if duration and elapsed and elapsed < duration then
					block:AddTimerBar(achievementID * 100 + index, duration, GetTime() - elapsed)
				end
			end
		end
	else
		local timer, failed
		for _, timed in pairs(achievements.timedCriteria) do
			if timed.achievementID == achievementID then
				if GetTime() - timed.startTime <= timed.duration then
					timer = timed
				else
					failed = true
				end
				break
			end
		end
		local eligible = not failed and IsAchievementEligible(achievementID)
		block:AddObjective(1, description, nil, T.DASH_SHOW, eligible and C.Normal or C.Failed)
		if timer then
			block:AddTimerBar(achievementID * 100, timer.duration, timer.startTime)
		end
	end
	return achievements:LayoutBlock(block)
end

function achievements:LayoutContents()
	local _, instanceType = IsInInstance()
	local arenaOnly = instanceType == 'arena' and CompactArenaFrame and CompactArenaFrame:IsShown()
	for _, achievementID in ipairs(C_ContentTracking.GetTrackedIDs(Enum.ContentTrackingType.Achievement)) do
		local _, name, _, _, _, _, _, description, _, _, _, _, earnedByMe = GetAchievementInfo(achievementID)
		local show = not earnedByMe and (not arenaOnly or GetAchievementCategory(achievementID) == ARENA_CATEGORY)
		if show and not AddAchievement(achievementID, name, description) then
			return
		end
	end
end

local function UntrackAchievement(achievementID)
	C_ContentTracking.StopTracking(Enum.ContentTrackingType.Achievement, achievementID, Enum.ContentTrackingStopType.Manual)
end

function achievements:OnBlockHeaderClick(block, mouseButton)
	local achievementID = block.id
	if T.ChatLinkClick() then
		T.InsertLink(GetAchievementLink(achievementID))
	elseif mouseButton ~= 'RightButton' then
		if IsModifiedClick('QUESTWATCHTOGGLE') then
			UntrackAchievement(achievementID)
		else
			ShowAchievementFrameForAchievement(achievementID)
		end
	else
		T.ContextMenu(function(_, root)
			root:CreateTitle(select(2, GetAchievementInfo(achievementID)))
			root:CreateButton(OBJECTIVES_VIEW_ACHIEVEMENT, function()
				ShowAchievementFrameForAchievement(achievementID)
			end)
			root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
				UntrackAchievement(achievementID)
			end)
		end)
	end
end

-- Traveler's Log and endeavors ------------------------------------------------------------------

-- Both are lists of tasks with requirement lines.
local function AddRequirements(module, id, name, requirements)
	local block = module:GetBlock(id)
	block.name = name
	block:SetHeader(name)
	for index, requirement in ipairs(requirements) do
		if not requirement.completed then
			block:AddObjective(index, T.ColorCounts((requirement.requirementText:gsub(' / ', '/'))), nil, T.DASH_COLLAPSE)
		end
	end
	return module:LayoutBlock(block)
end

if C_PerksActivities then
	local activities = T:NewModule({
		key = 'activities',
		order = 7,
		headerText = TRACKER_HEADER_MONTHLY_ACTIVITIES,
		events = { 'PERKS_ACTIVITY_COMPLETED', 'PERKS_ACTIVITIES_TRACKED_UPDATED', 'PERKS_ACTIVITIES_TRACKED_LIST_CHANGED' },
	})

	function activities:LayoutContents()
		for _, activityID in ipairs(C_PerksActivities.GetTrackedPerksActivities().trackedIDs) do
			local info = C_PerksActivities.GetPerksActivityInfo(activityID)
			if info and not info.completed and not AddRequirements(self, info.ID, info.activityName, info.requirementsList) then
				return
			end
		end
	end

	local function Open(activityID)
		if not EncounterJournal then
			EncounterJournal_LoadUI()
		end
		MonthlyActivitiesFrame_OpenFrameToActivity(activityID)
	end

	function activities:OnBlockHeaderClick(block, mouseButton)
		if T.ChatLinkClick() then
			T.InsertLink(C_PerksActivities.GetPerksActivityChatLink(block.id))
		elseif mouseButton ~= 'RightButton' then
			if IsModifiedClick('QUESTWATCHTOGGLE') then
				C_PerksActivities.RemoveTrackedPerksActivity(block.id)
			else
				Open(block.id)
			end
		else
			T.ContextMenu(function(_, root)
				root:CreateTitle(block.name)
				root:CreateButton(OBJECTIVES_VIEW_IN_TRAVELERS_LOG, function()
					Open(block.id)
				end)
				root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
					C_PerksActivities.RemoveTrackedPerksActivity(block.id)
				end)
			end)
		end
	end
end

if C_NeighborhoodInitiative and C_NeighborhoodInitiative.GetTrackedInitiativeTasks then
	local endeavors = T:NewModule({
		key = 'endeavors',
		order = 8,
		headerText = TRACKER_HEADER_INITIATIVE_TASKS,
		events = {
			'INITIATIVE_TASKS_TRACKED_UPDATED', 'INITIATIVE_TASKS_TRACKED_LIST_CHANGED', 'NEIGHBORHOOD_INITIATIVE_UPDATED',
			'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED_NEW_AREA',
		},
	})

	function endeavors:OnEvent(event)
		if event == 'PLAYER_ENTERING_WORLD' or event == 'ZONE_CHANGED_NEW_AREA' then
			if #C_NeighborhoodInitiative.GetTrackedInitiativeTasks().trackedIDs > 0 then
				C_NeighborhoodInitiative.RequestNeighborhoodInitiativeInfo()
			end
		else
			self:MarkDirty()
		end
	end

	function endeavors:LayoutContents()
		for _, taskID in ipairs(C_NeighborhoodInitiative.GetTrackedInitiativeTasks().trackedIDs) do
			local info = C_NeighborhoodInitiative.GetInitiativeTaskInfo(taskID)
			if info and not info.completed and not AddRequirements(self, info.ID, info.taskName, info.requirementsList) then
				return
			end
		end
	end

	function endeavors:OnBlockHeaderClick(block, mouseButton)
		if T.ChatLinkClick() then
			T.InsertLink(C_NeighborhoodInitiative.GetInitiativeTaskChatLink(block.id))
		elseif mouseButton ~= 'RightButton' then
			if IsModifiedClick('QUESTWATCHTOGGLE') then
				C_NeighborhoodInitiative.RemoveTrackedInitiativeTask(block.id)
			elseif HousingFramesUtil then
				HousingFramesUtil.OpenFrameToTaskID(block.id)
			end
		else
			T.ContextMenu(function(_, root)
				root:CreateTitle(block.name)
				if HousingFramesUtil then
					root:CreateButton(OBJECTIVES_VIEW_IN_ENDEAVORS_TAB, function()
						HousingFramesUtil.OpenFrameToTaskID(block.id)
					end)
				end
				root:CreateButton(OBJECTIVES_STOP_TRACKING, function()
					C_NeighborhoodInitiative.RemoveTrackedInitiativeTask(block.id)
				end)
			end)
		end
	end
end

-- Profession recipes --------------------------------------------------------------------------

-- Reagents for tracked recipes: "3/5 Name", a check once you have enough.
-- Recrafts use negative IDs, as Blizzard's.
local professions = T:NewModule({
	key = 'professions',
	order = 9,
	headerText = PROFESSIONS_TRACKER_HEADER_PROFESSION,
	events = { 'CURRENCY_DISPLAY_UPDATE', 'TRACKED_RECIPE_UPDATE', 'BAG_UPDATE_DELAYED', 'ITEM_DATA_LOAD_RESULT' },
})

local function ReagentName(reagent, slot)
	if ProfessionsUtil.IsReagentSlotBasicRequired(slot) then
		if reagent.itemID then
			local name = C_Item.GetItemNameByID(reagent.itemID)
			if not name then
				C_Item.RequestLoadItemDataByID(reagent.itemID) -- ITEM_DATA_LOAD_RESULT re-lays out
			end
			return name
		elseif reagent.currencyID then
			local info = C_CurrencyInfo.GetCurrencyInfo(reagent.currencyID)
			return info and info.name
		end
	elseif ProfessionsUtil.IsReagentSlotModifyingRequired(slot) and slot.slotInfo then
		return slot.slotInfo.slotText
	end
end

local function AddRecipe(recipeID, isRecraft)
	local schematic = ProfessionsUtil.GetRecipeSchematic(recipeID, isRecraft)
	local block = professions:GetBlock(isRecraft and -recipeID or recipeID)
	block.recipeID, block.isRecraft = recipeID, isRecraft
	block:SetHeader(isRecraft and PROFESSIONS_CRAFTING_FORM_RECRAFTING_HEADER:format(schematic.name) or schematic.name)

	-- Modifying (optional-but-required) slots first, as Blizzard's.
	local slots = {}
	for index, slot in ipairs(schematic.reagentSlotSchematics) do
		if ProfessionsUtil.IsReagentSlotRequired(slot) then
			if ProfessionsUtil.IsReagentSlotModifyingRequired(slot) then
				tinsert(slots, 1, { index = index, slot = slot })
			else
				tinsert(slots, { index = index, slot = slot })
			end
		end
	end
	for _, entry in ipairs(slots) do
		local slot = entry.slot
		local reagent = slot.reagents[1]
		local name = ReagentName(reagent, slot)
		if name then
			if slot.IsVariableQuantityReagent and slot:IsVariableQuantityReagent(reagent) then
				local min, max = slot:GetVariableQuantityRange(reagent)
				local text = PROFESSIONS_TRACKER_REAGENT_FORMAT:format(PROFESSIONS_TRACKER_REAGENT_RANGE_FORMAT:format(min, max), name)
				block:AddObjective(entry.index, text)
			else
				local required = slot.GetQuantityRequired and slot:GetQuantityRequired(reagent) or slot.quantityRequired
				local have = ProfessionsUtil.AccumulateReagentsInPossession(slot.reagents)
				local text = PROFESSIONS_TRACKER_REAGENT_FORMAT:format(PROFESSIONS_TRACKER_REAGENT_COUNT_FORMAT:format(have, required), name)
				if have >= required then
					local line = block:AddObjective(entry.index, text, nil, T.DASH_HIDE, C.Complete)
					line.Icon:SetAtlas('ui-questtracker-tracker-check', false)
					line.Icon:Show()
				else
					block:AddObjective(entry.index, T.ColorCounts(text))
				end
			end
		end
	end
	return professions:LayoutBlock(block)
end

function professions:LayoutContents()
	if not ProfessionsUtil then
		return
	end
	for _, isRecraft in ipairs({ true, false }) do
		for _, recipeID in ipairs(C_TradeSkillUI.GetRecipesTracked(isRecraft)) do
			if not AddRecipe(recipeID, isRecraft) then
				return
			end
		end
	end
end

local function Untrack(block)
	C_TradeSkillUI.SetRecipeTracked(block.recipeID, false, block.isRecraft)
end

function professions:OnBlockHeaderClick(block, mouseButton)
	if T.ChatLinkClick() then
		T.InsertLink(C_TradeSkillUI.GetRecipeLink(block.recipeID))
	elseif mouseButton ~= 'RightButton' then
		if IsModifiedClick('RECIPEWATCHTOGGLE') then
			Untrack(block)
		elseif not block.isRecraft then
			if not ProfessionsFrame and ProfessionsFrame_LoadUI then
				ProfessionsFrame_LoadUI()
			end
			if C_TradeSkillUI.IsRecipeProfessionLearned(block.recipeID) then
				C_TradeSkillUI.OpenRecipe(block.recipeID)
			elseif Professions and Professions.InspectRecipe then
				Professions.InspectRecipe(block.recipeID)
			end
		end
	else
		T.ContextMenu(function(_, root)
			if not block.isRecraft then
				root:CreateButton(PROFESSIONS_TRACKING_VIEW_RECIPE, function()
					C_TradeSkillUI.OpenRecipe(block.recipeID)
				end)
			end
			root:CreateButton(PROFESSIONS_UNTRACK_RECIPE, function()
				Untrack(block)
			end)
		end)
	end
end
