local _, ns = ...

-- Chat indicators: a glow on each side of the centre cluster that flashes in
-- a chat type's colour when a message of that type comes in, then fades.
--
-- Left: the gap between the stance bar and the chat (or action bar 2, when
-- the chat stands on the stance bar), half as tall as the stance bar. Right: its
-- mirror, between the damage meter (or action bar 3, when the minimap stands
-- on the bags) and the bag buttons. Worked out in screen coordinates, like
-- the chat: the bars are protected.
--
-- Each glow is a vertical gradient, opaque at the bottom. Every chat type has
-- its own layer and its own peak: each message flashes at the peak and then
-- lowers it, so a busy channel settles down to a faint flicker. The peak
-- recovers slowly while the type is quiet. Your own messages don't flash.

local GAP = 1 -- physical pixels from the neighbouring frames
local FADE = 3 -- seconds from the flash to nothing, quick at first
local DECAY = 0.75 -- each message multiplies its type's peak by this
local MAX_ALPHA = 0.15 -- a peak of 1 draws at this opacity
local MIN_PEAK = 0.2 -- of MAX_ALPHA: 3%
local RECOVER = 0.01 -- peak regained per second

-- Events to chat types (ChatTypeInfo keys). Channels (trade, general) don't flash.
local EVENTS = {
	CHAT_MSG_SAY = 'SAY',
	CHAT_MSG_YELL = 'YELL',
	CHAT_MSG_EMOTE = 'EMOTE',
	CHAT_MSG_WHISPER = 'WHISPER',
	CHAT_MSG_BN_WHISPER = 'BN_WHISPER',
	CHAT_MSG_PARTY = 'PARTY',
	CHAT_MSG_PARTY_LEADER = 'PARTY_LEADER',
	CHAT_MSG_RAID = 'RAID',
	CHAT_MSG_RAID_LEADER = 'RAID_LEADER',
	CHAT_MSG_RAID_WARNING = 'RAID_WARNING',
	CHAT_MSG_INSTANCE_CHAT = 'INSTANCE_CHAT',
	CHAT_MSG_INSTANCE_CHAT_LEADER = 'INSTANCE_CHAT_LEADER',
	CHAT_MSG_GUILD = 'GUILD',
	CHAT_MSG_OFFICER = 'OFFICER',
}

local function Secret(value)
	return issecretvalue and issecretvalue(value)
end

-- Frames -------------------------------------------------------------------------------

local sides = {}
for i = 1, 2 do
	local frame = CreateFrame('Frame', nil, UIParent)
	frame:SetFrameStrata('BACKGROUND')
	frame.layers = {}
	frame:Hide()
	sides[i] = frame
end

local function Layer(side, key)
	local layer = side.layers[key]
	if not layer then
		layer = CreateFrame('Frame', nil, side)
		layer:SetAllPoints()
		layer:SetAlpha(0)
		layer.texture = layer:CreateTexture(nil, 'ARTWORK')
		layer.texture:SetAllPoints()
		layer.texture:SetTexture(ns.media.texture)
		-- The fade runs in the client: from the flash's alpha to nothing.
		local group = layer:CreateAnimationGroup()
		group:SetToFinalAlpha(true)
		local fade = group:CreateAnimation('Alpha')
		fade:SetToAlpha(0)
		fade:SetDuration(FADE)
		fade:SetSmoothing('OUT')
		layer.group, layer.fade = group, fade
		side.layers[key] = layer
	end
	return layer
end

-- Placement ----------------------------------------------------------------------------

local function Set(frame, left, right, bottom, top)
	if not (left and right and bottom and top) or right - left < 1 or top - bottom < 1 then
		frame:Hide()
		return
	end
	-- The lower half of the bar's height, in whole pixels.
	local px = ns.Pixels(UIParent, 1)
	local height = math.max(1, math.floor((top - bottom) / px / 2)) * px
	frame:ClearAllPoints()
	frame:SetPoint('BOTTOMLEFT', UIParent, 'BOTTOMLEFT', left, bottom)
	frame:SetSize(right - left, height)
	frame:Show()
end

local function Place()
	local stance, chat, bar2 = ns.stancebar, ns.chat, ns.actionbar.bar2
	local bags, minimap, meter, bar3 = ns.bags, ns.minimap, ns.meter, ns.actionbar.bar3
	local px = ns.Pixels(UIParent, 1)
	local gap = GAP * px

	if stance and stance:GetRight() and chat and chat:GetLeft() and bar2 and bar2:GetLeft() then
		-- The chat stands on the stance bar on small screens.
		local edge = chat:GetBottom() < stance:GetTop() and chat:GetLeft() or bar2:GetLeft()
		Set(sides[1], stance:GetRight() + gap, edge - gap, stance:GetBottom(), stance:GetTop())
	end

	if bags and bags:GetLeft() and minimap and minimap:GetBottom() and meter and meter:GetRight() and bar3 and bar3:GetRight() then
		local edge = minimap:GetBottom() < bags:GetTop() and meter:GetRight() or bar3:GetRight()
		Set(sides[2], edge + gap, bags:GetLeft() - gap, bags:GetBottom(), bags:GetTop())
	end
end

-- Layout changes come in bursts; place once they're done.
local pending = false
local function RequestPlace()
	if pending then return end
	pending = true
	C_Timer.After(0, function()
		pending = false
		Place()
	end)
end

-- Flashes -------------------------------------------------------------------------------

local peaks = {} -- key -> { level, time }

local function Peak(key, now)
	local peak = peaks[key]
	if not peak then
		return 1
	end
	return math.min(1, peak.level + (now - peak.time) * RECOVER)
end

local function Flash(key, info)
	local now = GetTime()
	local peak = Peak(key, now)
	peaks[key] = { level = math.max(MIN_PEAK, peak * DECAY), time = now }
	local alpha = peak * MAX_ALPHA

	local r, g, b = info.r, info.g, info.b
	if type(r) ~= 'number' or type(g) ~= 'number' or type(b) ~= 'number' then return end
	for _, side in ipairs(sides) do
		local layer = Layer(side, key)
		layer:Raise() -- the newest flash on top
		-- Opaque at the bottom; white vertex colour first, or the gradient
		-- doesn't take.
		layer.texture:SetVertexColor(1, 1, 1, 1)
		layer.texture:SetGradient('VERTICAL', CreateColor(r, g, b, 1), CreateColor(r, g, b, 0))
		layer.group:Stop()
		layer.fade:SetFromAlpha(alpha)
		layer:SetAlpha(alpha)
		layer.group:Play()
	end
end

local function Own(guid)
	if Secret(guid) or type(guid) ~= 'string' then
		return false
	end
	return guid == UnitGUID('player')
end

local driver = CreateFrame('Frame')

driver:SetScript('OnEvent', function(_, event, ...)
	if event == 'PLAYER_LOGIN' then
		table.insert(ns.actionbar.onLayout, RequestPlace)
		table.insert(ns.stancebar.onLayout, RequestPlace)
		for _, frame in ipairs({ ns.chat, ns.minimap, ns.meter, ns.bags }) do
			hooksecurefunc(frame, 'SetPoint', RequestPlace)
			hooksecurefunc(frame, 'SetSize', RequestPlace)
		end
		RequestPlace()
		return
	elseif event == 'UI_SCALE_CHANGED' or event == 'DISPLAY_SIZE_CHANGED' then
		RequestPlace()
		return
	end

	local key = EVENTS[event]
	if Own(select(12, ...)) then return end
	local info = ChatTypeInfo[key]
	if info then
		Flash(key, info)
	end
end)

driver:RegisterEvent('PLAYER_LOGIN')
driver:RegisterEvent('UI_SCALE_CHANGED')
driver:RegisterEvent('DISPLAY_SIZE_CHANGED')
for event in pairs(EVENTS) do
	driver:RegisterEvent(event)
end
