local _, ns = ...

-- /way: sets the game's own map waypoint (and its arrow), which OpenMap and
-- the world map follow.
--   /way 45.2 61.8           in the current zone
--   /way Tanaris 52 28       in a zone by name (case-insensitive)
--   /way                     clears it

local MAX_MAP_ID = 3000 -- searched once for zone names
local ZONE = Enum.UIMapType and Enum.UIMapType.Zone or 3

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

local function Way(msg)
	msg = (msg or ''):gsub(',', ' '):match('^%s*(.-)%s*$')
	if msg == '' then
		C_Map.ClearUserWaypoint()
		Print('waypoint cleared')
		return
	end

	local zone, x, y = msg:match('^(.-)%s*(%d+%.?%d*)%s+(%d+%.?%d*)$')
	x, y = tonumber(x), tonumber(y)
	if not (x and y) or x > 100 or y > 100 then
		Print('usage: /way [zone] x y, or /way to clear')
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

	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end
	local info = C_Map.GetMapInfo(mapID)
	Print(('waypoint: %s %.1f, %.1f'):format(info and info.name or mapID, x, y))
end

SLASH_MINIUI_WAY1 = '/way'
SlashCmdList.MINIUI_WAY = Way
