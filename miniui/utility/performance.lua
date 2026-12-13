local _, ns = ...

-- Frame rate and latency in the screen's top right corner, inside the edge
-- margin: "60 fps  42 ms", numbers white and units grey. Latency is the
-- world server's; hovering shows home and world. Outlined, since it's drawn
-- on the game world, in the type of the chat's tab row (ns.text.tab).

local INTERVAL = 1 -- seconds between updates
local UNIT = '|cff9a9a9a%s|r'
local FORMAT = '%d ' .. UNIT:format 'fps' .. '  %d ' .. UNIT:format 'ms'

local frame = CreateFrame('Frame', 'miniuiPerformance', UIParent)
frame:SetFrameStrata 'LOW'
local text = ns.CreateText(frame, unpack(ns.text.tab))
text:SetPoint 'TOPRIGHT'
text:SetJustifyH 'RIGHT'

local function Place()
	local px = ns.Pixels(UIParent, 1)
	local edge = ns.layout.EdgePixels(UIParent) * px
	frame:ClearAllPoints()
	frame:SetPoint('TOPRIGHT', UIParent, 'TOPRIGHT', -edge, -edge)
end

local function Update()
	local _, _, _, world = GetNetStats()
	text:SetFormattedText(FORMAT, math.floor(GetFramerate() + 0.5), world or 0)
	frame:SetSize(math.max(1, text:GetStringWidth()), math.max(1, text:GetStringHeight()))
	if GameTooltip:IsOwned(frame) then
		frame:GetScript 'OnEnter'(frame)
	end
end

frame:EnableMouse(true)
frame:SetScript('OnEnter', function(self)
	local _, _, home, world = GetNetStats()
	GameTooltip:SetOwner(self, 'ANCHOR_BOTTOMLEFT')
	GameTooltip:ClearLines()
	GameTooltip:AddLine 'Latency'
	GameTooltip:AddDoubleLine('Home', home .. ' ms', 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine('World', world .. ' ms', 1, 1, 1, 1, 1, 1)
	GameTooltip:Show()
end)
frame:SetScript('OnLeave', GameTooltip_Hide)

frame:RegisterEvent 'PLAYER_LOGIN'
frame:RegisterEvent 'UI_SCALE_CHANGED'
frame:RegisterEvent 'DISPLAY_SIZE_CHANGED'
frame:SetScript('OnEvent', function(_, event)
	Place()
	if event == 'PLAYER_LOGIN' then
		Update()
		C_Timer.NewTicker(INTERVAL, Update)
	end
end)
