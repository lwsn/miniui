local addonName, ns = ...

-- /way: sets the game's own map waypoint (and its arrow), which OpenMap and
-- the world map follow.
--   /way 45.2 61.8                in the current zone
--   /way Tanaris 52 28            in a zone by name (case-insensitive)
--   /way 45 61 52 28 60 40        a route (commas optional: /way 45,61 52,28)
--   /way recalc                   switches to the nearest point of the route
--   /way                          clears it
-- A route sets the nearest point first. A few seconds after arriving there it
-- moves on to whichever remaining point is then nearest. Another /way adds to
-- the route (and re-picks the nearest); the route survives reloads. Reaching
-- the last point ends the route, leaving the game's waypoint in place.

local MAX_MAP_ID = 3000 -- searched once for zone names
local ZONE = Enum.UIMapType and Enum.UIMapType.Zone or 3

-- This close counts as arrived (also when the game clears the waypoint).
-- Coordinates typed with decimals are precise, so they need a closer approach.
local ARRIVE_YARDS = 30
local ARRIVE_YARDS_PRECISE = 10
local ARRIVE_DELAY = 3 -- seconds before switching to the next point
local TICK = 0.25

local function Print(message)
	print('|cff9a9a9aminiui:|r ' .. message)
end

-- Zones first (cities are zones too), so "Stormwind City" beats a
-- same-named micro map.
local names
local function FindMap(name)
	if not names then
		names = {}
		for mapID = 1, MAX_MAP_ID do
			local info = C_Map.GetMapInfo(mapID)
			if info and info.name and info.name ~= '' then
				local key = info.name:lower()
				local known = names[key]
				if not known or (info.mapType == ZONE and known.mapType ~= ZONE) then
					names[key] = { mapID = mapID, mapType = info.mapType }
				end
			end
		end
	end
	local found = names[name:lower()]
	return found and found.mapID
end

local function IsSecret(value)
	return issecretvalue and issecretvalue(value)
end

-- World coordinates (yards), so distances work across zones on a continent.
-- Positions come back as plain {x, y} tables, without Vector2D methods.
local function WorldPos(mapID, x, y)
	local continent, pos = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
	if continent and pos then
		return continent, pos.x, pos.y
	end
end

local function PlayerWorldPos()
	local mapID = C_Map.GetBestMapForUnit('player')
	local pos = mapID and C_Map.GetPlayerMapPosition(mapID, 'player')
	if not pos then
		return
	end
	local x, y = pos.x, pos.y
	if IsSecret(x) or IsSecret(y) then
		return
	end
	return WorldPos(mapID, x, y)
end

-- nil when unknown (instance, other continent).
local function Distance(point)
	local continent, x, y = PlayerWorldPos()
	if not continent or continent ~= point.continent then
		return
	end
	local dx, dy = x - point.wx, y - point.wy
	return math.sqrt(dx * dx + dy * dy)
end

local function PointText(point)
	local info = C_Map.GetMapInfo(point.mapID)
	return ('%s %.1f, %.1f'):format(info and info.name or point.mapID, point.x * 100, point.y * 100)
end

---------------------------------------------------------------------------
-- Route

-- Saved per character (miniuiWaypointDB), so a route survives reloads.
local route = {
	current = nil, -- the point the game's waypoint is set to
	remaining = {}, -- points still to visit
	step = 0,
	total = 0,
	arrived = false,
}
local ticker
local restored = false -- the saved route is picked up on entering the world

local function StopTicker()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function Stop()
	StopTicker()
	route.current = nil
	route.remaining = {}
	route.step = 0
	route.total = 0
	route.arrived = false
end

-- Nearest remaining point, or the first one if the player's position is
-- unknown.
local function TakeNearest()
	local best, bestDistance = 1, nil
	for i, point in ipairs(route.remaining) do
		local distance = Distance(point)
		if distance and (not bestDistance or distance < bestDistance) then
			best, bestDistance = i, distance
		end
	end
	return table.remove(route.remaining, best)
end

local Tick

local function SetPoint(point)
	route.current = point
	route.arrived = false
	route.step = route.step + 1
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(point.mapID, point.x, point.y))
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end
	if route.total > 1 then
		Print(('waypoint %d/%d: %s'):format(route.step, route.total, PointText(point)))
	else
		Print('waypoint: ' .. PointText(point))
	end
	if not ticker then
		ticker = C_Timer.NewTicker(TICK, Tick)
	end
end

local function Arrive()
	local point = route.current
	if not point or route.arrived then
		return
	end
	route.arrived = true
	StopTicker()
	if #route.remaining == 0 then
		if route.total > 1 then
			Print('route done')
		end
		Stop()
		return
	end
	C_Timer.After(ARRIVE_DELAY, function()
		if route.current == point then
			SetPoint(TakeNearest())
		end
	end)
end

function Tick()
	local distance = route.current and Distance(route.current)
	if distance and distance <= (route.current.yards or ARRIVE_YARDS) then
		Arrive()
	end
end

local function IsCurrent(waypoint)
	local point = route.current
	if not (waypoint and point and waypoint.uiMapID == point.mapID) then
		return false
	end
	local x, y = waypoint.position.x, waypoint.position.y
	return math.abs(x - point.x) < 0.0005 and math.abs(y - point.y) < 0.0005
end

-- Someone else moved or cleared the waypoint: drop the route, unless it was
-- the game clearing it on arrival.
local function OnWaypointUpdated()
	if not restored or not route.current or route.arrived then
		return
	end
	local waypoint = C_Map.GetUserWaypoint()
	if IsCurrent(waypoint) then
		return
	end
	if not waypoint then
		local distance = Distance(route.current)
		if distance and distance <= (route.current.yards or ARRIVE_YARDS) then
			Arrive()
			return
		end
	end
	Stop()
end

-- Picks up the saved route. A switch that was pending when the UI reloaded
-- happens right away.
local function Restore()
	restored = true
	if not route.current then
		return
	end
	route.current.continent, route.current.wx, route.current.wy =
		WorldPos(route.current.mapID, route.current.x, route.current.y)
	for _, point in ipairs(route.remaining) do
		point.continent, point.wx, point.wy = WorldPos(point.mapID, point.x, point.y)
	end
	if route.arrived then
		if #route.remaining > 0 then
			SetPoint(TakeNearest())
		else
			Stop()
		end
	elseif not IsCurrent(C_Map.GetUserWaypoint()) then
		route.step = route.step - 1
		SetPoint(route.current)
	elseif not ticker then
		ticker = C_Timer.NewTicker(TICK, Tick)
	end
end

local events = CreateFrame('Frame')
events:RegisterEvent('ADDON_LOADED')
events:RegisterEvent('PLAYER_ENTERING_WORLD')
events:RegisterEvent('USER_WAYPOINT_UPDATED')
events:SetScript('OnEvent', function(self, event, arg)
	if event == 'ADDON_LOADED' then
		if arg == addonName then
			self:UnregisterEvent('ADDON_LOADED')
			if type(miniuiWaypointDB) == 'table' and type(miniuiWaypointDB.remaining) == 'table' then
				route = miniuiWaypointDB
			end
			miniuiWaypointDB = route
		end
	elseif event == 'PLAYER_ENTERING_WORLD' then
		self:UnregisterEvent('PLAYER_ENTERING_WORLD')
		Restore()
	else
		OnWaypointUpdated()
	end
end)

---------------------------------------------------------------------------
-- Slash command

local USAGE = 'usage: /way [zone] x y [x y ...], /way recalc, or /way to clear'

-- The current point goes back into the pool (unless it's been reached and
-- the switch is pending) and the nearest one is set.
local function Recalc()
	if not route.current then
		Print('no route')
		return
	end
	if not route.arrived then
		table.insert(route.remaining, route.current)
		route.step = route.step - 1
	end
	SetPoint(TakeNearest())
end

local function Way(msg)
	msg = (msg or ''):gsub(',', ' '):match('^%s*(.-)%s*$')
	if msg == '' then
		Stop()
		C_Map.ClearUserWaypoint()
		Print('waypoint cleared')
		return
	elseif msg:lower() == 'recalc' then
		Recalc()
		return
	end

	local zone, numbers = msg:match('^(.-)%s*([%d%.%s]+)$')
	if not numbers then
		Print(USAGE)
		return
	end
	local coords, precise = {}, {}
	for word in numbers:gmatch('%S+') do
		local n = tonumber(word)
		if not n or n > 100 then
			Print(USAGE)
			return
		end
		coords[#coords + 1] = n
		precise[#coords] = word:find('.', 1, true) ~= nil
	end
	if #coords == 0 or #coords % 2 ~= 0 then
		Print(USAGE)
		return
	end

	local mapID
	if zone ~= '' then
		mapID = FindMap(zone)
		if not mapID then
			Print('unknown zone: ' .. zone)
			return
		end
	else
		mapID = C_Map.GetBestMapForUnit('player')
	end
	if not (mapID and C_Map.CanSetUserWaypointOnMap(mapID)) then
		Print("can't set a waypoint on this map")
		return
	end

	local points = {}
	for i = 1, #coords, 2 do
		local point = { mapID = mapID, x = coords[i] / 100, y = coords[i + 1] / 100 }
		if precise[i] or precise[i + 1] then
			point.yards = ARRIVE_YARDS_PRECISE
		end
		point.continent, point.wx, point.wy = WorldPos(mapID, point.x, point.y)
		points[#points + 1] = point
	end

	-- Added to an active route. The current point goes back into the pool,
	-- unless it's been reached and the switch is pending.
	for _, point in ipairs(points) do
		table.insert(route.remaining, point)
	end
	route.total = route.total + #points
	if route.current and route.arrived then
		Print(('added %d, %d to go'):format(#points, #route.remaining))
		return
	end
	if route.current then
		Recalc()
	else
		SetPoint(TakeNearest())
	end
end

SLASH_MINIUI_WAY1 = '/way'
SlashCmdList.MINIUI_WAY = Way
