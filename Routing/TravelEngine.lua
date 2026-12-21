-- Quest Route Planner: Travel graph, speed detection, and shortest-path engine.
local _, QRP = ...

local Travel = {}
QRP.Travel = Travel

local BASE_RUN_SPEED = 7.0     -- yards/s (unmounted base run speed in Classic)
local FLY_SPEED = 20.5         -- effective straight-line yards/s
local FLIGHT_OVERHEAD = 20     -- seconds to mount/take off/land
local CROSSING_COST = 25       -- seconds for crossing a zone border
local HOSTILE_PENALTY = 1200   -- avoid routing through enemy capitals

local graphNodes = nil
local graphByZone = nil
local builtSide = nil
local builtRideSpeed = nil
local lastMountedSpeed = nil
local distCache = {}
local distCacheRows = 0
local MAX_DIST_CACHE_ROWS = 400
local nodeDistCache = {}
local cachedSpeed, cachedSpeedLabel, cachedSpeedAt, cachedMountBracket = nil, nil, nil, nil
local SPEED_CACHE_TTL = 2.0
local sIdx, sCost, eIdx, eCost = {}, {}, {}, {}

local function IsSpellKnownFast(spellID)
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and known then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and known then return true end
	end
	if IsSpellKnown then
		local ok, known = pcall(IsSpellKnown, spellID)
		if ok and known then return true end
	end
	return false
end

local function GetRidingSkillRank()
	if not (GetNumSkillLines and GetSkillLineInfo) then return 0 end
	local okN, num = pcall(GetNumSkillLines)
	if not okN or type(num) ~= "number" then return 0 end
	for i = 1, num do
		local ok, name, isHeader, _, rank = pcall(GetSkillLineInfo, i)
		if ok and not isHeader and type(name) == "string" and name:lower():find("riding", 1, true) then
			return tonumber(rank) or 0
		end
	end
	return 0
end

local function GetTalentRankByName(pattern)
	if not (GetNumTalentTabs and GetNumTalents and GetTalentInfo) then return 0 end
	local okT, numTabs = pcall(GetNumTalentTabs)
	if not okT or type(numTabs) ~= "number" then return 0 end
	local pat = pattern:lower()
	for tab = 1, numTabs do
		local okN, numTalents = pcall(GetNumTalents, tab)
		if okN and type(numTalents) == "number" then
			for i = 1, numTalents do
				local ok, name, _, _, _, rank = pcall(GetTalentInfo, tab, i)
				if ok and type(name) == "string" and name:lower():find(pat, 1, true) then
					return tonumber(rank) or 0
				end
			end
		end
	end
	return 0
end

local function SampleMountedSpeed()
	if QRP.SafeCall(UnitOnTaxi, "player") then return end
	if QRP.SafeCall(IsFlying) then return end
	if QRP.SafeCall(IsSwimming) then return end
	if not QRP.SafeCall(IsMounted) then return end
	if GetUnitSpeed then
		local okS, _, run = pcall(GetUnitSpeed, "player")
		if okS and type(run) == "number" and not (issecretvalue and issecretvalue(run)) and run >= 9.0 and run <= 18.0 then
			lastMountedSpeed = run
		end
	end
end

-- Detects the player's best available outdoor ground travel speed (yards/s) and a short label.
function Travel.PlayerGroundSpeed(forceRefresh)
	SampleMountedSpeed()
	local mountBracket = (lastMountedSpeed and lastMountedSpeed >= 13.5 and 2)
		or (lastMountedSpeed and lastMountedSpeed >= 10.5 and 1)
		or 0
	local now = GetTime and GetTime() or 0
	if not forceRefresh and cachedSpeed and cachedSpeedAt and (now - cachedSpeedAt) < SPEED_CACHE_TTL and mountBracket == cachedMountBracket then
		return cachedSpeed, cachedSpeedLabel
	end

	local function ReturnSpeed(spd, lbl)
		cachedSpeed, cachedSpeedLabel, cachedSpeedAt, cachedMountBracket = spd, lbl, now, mountBracket
		return spd, lbl
	end

	local ridingRank = GetRidingSkillRank()

	if lastMountedSpeed and lastMountedSpeed >= 13.5 then
		return ReturnSpeed(BASE_RUN_SPEED * 2.0, "100% mount")
	end
	if lastMountedSpeed and lastMountedSpeed >= 10.5 then
		return ReturnSpeed(BASE_RUN_SPEED * 1.6, "60% mount")
	end

	-- 1. 100% Epic Mount (+100% = 14.0 yd/s)
	if ridingRank >= 150
		or IsSpellKnownFast(33391)
		or IsSpellKnownFast(34090)
		or IsSpellKnownFast(34091)
		or IsSpellKnownFast(90265)
		or IsSpellKnownFast(23214) -- Paladin: Summon Charger
		or IsSpellKnownFast(23161) -- Warlock: Summon Dreadsteed
	then
		return ReturnSpeed(BASE_RUN_SPEED * 2.0, "100% mount")
	end

	-- 2. 60% Normal Mount (+60% = 11.2 yd/s)
	if ridingRank >= 75
		or IsSpellKnownFast(33388)
		or IsSpellKnownFast(13819) -- Paladin: Summon Warhorse
		or IsSpellKnownFast(5784)  -- Warlock: Summon Felsteed
	then
		return ReturnSpeed(BASE_RUN_SPEED * 1.6, "60% mount")
	end

	-- 3. +40% Class Travel Forms (9.8 yd/s)
	if IsSpellKnownFast(783) then
		return ReturnSpeed(BASE_RUN_SPEED * 1.4, "Travel Form")
	end
	if IsSpellKnownFast(2645) then
		return ReturnSpeed(BASE_RUN_SPEED * 1.4, "Ghost Wolf")
	end

	-- 4. Hunter Aspects (+30%, or +33% / +36% with Pathfinding / Imp. Cheetah)
	local hasPack = IsSpellKnownFast(13159)
	local hasCheetah = hasPack or IsSpellKnownFast(5118)
	if hasCheetah then
		local pfRank = 0
		if IsSpellKnownFast(19560) then
			pfRank = 2
		elseif IsSpellKnownFast(19559) then
			pfRank = 1
		else
			pfRank = math.max(GetTalentRankByName("pathfinding"), GetTalentRankByName("improved aspect of the cheetah"))
		end
		local bonus = 0.30 + math.min(2, pfRank) * 0.03
		if pfRank >= 1 then
			local baseName = hasPack and "Imp. Pack" or "Imp. Cheetah"
			return ReturnSpeed(BASE_RUN_SPEED * (1 + bonus), string.format("%s (%d%%)", baseName, math.floor(bonus * 100 + 0.5)))
		end
		return ReturnSpeed(BASE_RUN_SPEED * 1.30, hasPack and "Aspect of the Pack" or "Aspect of the Cheetah")
	end

	-- 5. Druid Cat Form (768) with Feral Swiftness (+15% / +30%)
	if IsSpellKnownFast(768) then
		local fsRank = 0
		if IsSpellKnownFast(24866) then
			fsRank = 2
		elseif IsSpellKnownFast(17002) then
			fsRank = 1
		else
			fsRank = GetTalentRankByName("feral swiftness")
		end
		if fsRank >= 2 then
			return ReturnSpeed(BASE_RUN_SPEED * 1.30, "Cat Form (30%)")
		elseif fsRank == 1 then
			return ReturnSpeed(BASE_RUN_SPEED * 1.15, "Cat Form (15%)")
		end
	end

	-- 6. Paladin Pursuit of Justice (+4% / +8% or +8% / +15%)
	local pojRank = GetTalentRankByName("pursuit of justice")
	if pojRank >= 2 then
		return ReturnSpeed(BASE_RUN_SPEED * 1.08, "Pursuit of Justice (8%)")
	elseif pojRank == 1 then
		return ReturnSpeed(BASE_RUN_SPEED * 1.04, "Pursuit of Justice (4%)")
	end

	-- 7. Base walking/running speed (7.0 yd/s)
	return ReturnSpeed(BASE_RUN_SPEED, "On foot")
end

local function GetHBD()
	return LibStub and LibStub("HereBeDragons-2.0", true) or nil
end

function Travel.ZoneOf(mapID)
	if not mapID or not C_Map or not C_Map.GetMapInfo then return mapID end
	local zoneType = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
	local info = C_Map.GetMapInfo(mapID)
	while info and info.mapType and info.mapType > zoneType and info.parentMapID and info.parentMapID > 0 do
		mapID = info.parentMapID
		info = C_Map.GetMapInfo(mapID)
	end
	return mapID
end

function Travel.Point(mapID, x, y)
	if not (mapID and x and y) then return nil end
	local hbd = GetHBD()
	if hbd then
		local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(x / 100, y / 100, mapID)
		if wx and wy and inst then
			return { map = mapID, x = x, y = y, inst = inst, wx = wx, wy = wy }
		end
	end
	if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
		local ok, inst, vec = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x / 100, y / 100))
		if ok and inst and vec then
			local a, b = vec:GetXY()
			if hbd then a, b = b, a end
			return { map = mapID, x = x, y = y, inst = inst, wx = a, wy = b }
		end
	end
	return nil
end

function Travel.PlayerPoint()
	if QRP.freshPreview then
		if QRP.PlayerSide() == "Horde" then
			return Travel.Point(1454, 55.5, 64.0) -- Orgrimmar Auction House
		end
		return Travel.Point(1453, 53.6, 59.8) -- Stormwind Auction House
	end
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
	local m = C_Map.GetBestMapForUnit("player")
	if not m then return nil end
	local z = Travel.ZoneOf(m)
	local pos = C_Map.GetPlayerMapPosition(z, "player") or C_Map.GetPlayerMapPosition(m, "player")
	if not pos then return nil end
	local x, y = pos:GetXY()
	return Travel.Point(z, x * 100, y * 100)
end

function Travel.Distance(a, b)
	if not (a and b and a.wx and b.wx) then return math.huge end
	if a.inst ~= b.inst then return math.huge end
	local dx, dy = a.wx - b.wx, a.wy - b.wy
	return math.sqrt(dx * dx + dy * dy)
end

function Travel.VectorFromPlayer(mapID, x, y)
	local hbd = GetHBD()
	if hbd and not QRP.freshPreview then
		local tx, ty, ti = hbd:GetWorldCoordinatesFromZone(x / 100, y / 100, mapID)
		local px, py, pi = hbd:GetPlayerWorldPosition()
		if not (tx and px) then return nil, "nopos" end
		if ti ~= pi then return nil, "continent" end
		local angle, dist = hbd:GetWorldVector(pi, px, py, tx, ty)
		return dist, angle
	end
	local p = Travel.PlayerPoint()
	local t = Travel.Point(mapID, x, y)
	if not (p and t) then return nil, "nopos" end
	if p.inst ~= t.inst then return nil, "continent" end
	local dx, dy = t.wx - p.wx, t.wy - p.wy
	local o = Travel.Point(p.map, 50, 50)
	local e = Travel.Point(p.map, 60, 50)
	local s = Travel.Point(p.map, 50, 60)
	if not (o and e and s) then return math.sqrt(dx * dx + dy * dy), 0 end
	local exv, eyv = e.wx - o.wx, e.wy - o.wy
	local sxv, syv = s.wx - o.wx, s.wy - o.wy
	local east = (dx * exv + dy * eyv) / math.sqrt(exv * exv + eyv * eyv)
	local south = (dx * sxv + dy * syv) / math.sqrt(sxv * sxv + syv * syv)
	return math.sqrt(dx * dx + dy * dy), math.atan2(-east, -south)
end

--------------------------------------------------------------------------------
-- Graph Construction
--------------------------------------------------------------------------------
function Travel.Reset()
	graphNodes = nil
	graphByZone = nil
	builtSide = nil
	builtRideSpeed = nil
	cachedSpeed = nil
	cachedSpeedLabel = nil
	cachedSpeedAt = nil
	cachedMountBracket = nil
	wipe(distCache)
	distCacheRows = 0
	wipe(nodeDistCache)
end

local function CheckSpeedChange()
	local spd = Travel.PlayerGroundSpeed(true)
	if builtRideSpeed and builtRideSpeed ~= spd then
		Travel.Reset()
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		QRP.ScheduleRecompute(0.1)
	end
end

QRP.On("PLAYER_MOUNT_DISPLAY_CHANGED", function()
	CheckSpeedChange()
	QRP.After(0.15, CheckSpeedChange)
end)
QRP.On("SPELLS_CHANGED", CheckSpeedChange)
QRP.On("SKILL_LINES_CHANGED", CheckSpeedChange)
QRP.On("LEARNED_SPELL_IN_TAB", CheckSpeedChange)
QRP.On("CHARACTER_POINTS_CHANGED", CheckSpeedChange)
QRP.On("PLAYER_TALENT_UPDATE", CheckSpeedChange)

local function SideMatches(entrySide, playerSide)
	local tag = (playerSide == "Horde") and "H" or "A"
	return entrySide == "AH" or entrySide == tag
end

local tempKnownFlights = nil

function Travel.SetTempKnownFlights(set)
	tempKnownFlights = set
	graphNodes = nil
	graphByZone = nil
	wipe(distCache)
	distCacheRows = 0
	wipe(nodeDistCache)
end

local function IsFlightKnown(fpID)
	if QRP.freshPreview then return true end
	if QRP.db and QRP.db.assumeAllFlights then return true end
	if tempKnownFlights and tempKnownFlights[fpID] then return true end
	local known = QRP.charDB and QRP.charDB.knownFlightNodes
	return type(known) == "table" and known[fpID] == true
end

function Travel.UnknownFactionFlights()
	local out = {}
	local side = QRP.PlayerSide()
	for fpID, fp in pairs((QRP.Data and QRP.Data.FlightNodes) or {}) do
		if SideMatches(fp.side, side) and not IsFlightKnown(fpID) then
			local pt = Travel.Point(fp.map, fp.x, fp.y)
			if pt then
				out[#out + 1] = {
					fpID = fpID,
					name = fp.name,
					map = fp.map,
					x = fp.x,
					y = fp.y,
					pos = pt,
				}
			end
		end
	end
	return out
end

local function ScanTaxiMap()
	if not (NumTaxiNodes and TaxiNodeName and TaxiNodeGetType and QRP.charDB) then return end
	local num = QRP.SafeCall(NumTaxiNodes) or 0
	if num <= 0 then return end

	QRP.charDB.knownFlightNodes = QRP.charDB.knownFlightNodes or {}
	local known = QRP.charDB.knownFlightNodes
	local side = QRP.PlayerSide()
	local playerPt = Travel.PlayerPoint()
	local curInst = playerPt and playerPt.inst
	local seenHere = {}

	for i = 1, num do
		local nType = QRP.SafeCall(TaxiNodeGetType, i)
		if nType == "CURRENT" or nType == "REACHABLE" then
			local tName = QRP.SafeCall(TaxiNodeName, i)
			if type(tName) == "string" and tName ~= "" then
				local shortTaxi = (tName:match("^([^,]+)") or tName):lower():gsub("^%s+", ""):gsub("%s+$", "")
				for fpID, fp in pairs((QRP.Data and QRP.Data.FlightNodes) or {}) do
					if SideMatches(fp.side, side) and fp.name then
						local shortFp = (fp.name:match("^([^,]+)") or fp.name):lower():gsub("^%s+", ""):gsub("%s+$", "")
						if shortTaxi == shortFp then
							seenHere[fpID] = true
						end
					end
				end
			end
		end
	end

	local changed = false
	for fpID, fp in pairs((QRP.Data and QRP.Data.FlightNodes) or {}) do
		local fpPt = Travel.Point(fp.map, fp.x, fp.y)
		if fpPt and (not curInst or fpPt.inst == curInst) then
			local shouldKnow = seenHere[fpID] == true
			if (known[fpID] == true) ~= shouldKnow then
				known[fpID] = shouldKnow and true or nil
				changed = true
			end
		end
	end

	if changed or not QRP.charDB.flightSyncV2 then
		QRP.charDB.flightSyncV2 = true
		local total = 0
		for _ in pairs(known) do total = total + 1 end
		Travel.Reset()
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		QRP.ScheduleRecompute(0.1)
		QRP.Print("Synced known flight paths (%d total known).", total)
	end
end

QRP.On("TAXIMAP_OPENED", ScanTaxiMap)

--------------------------------------------------------------------------------
-- Live Flight Tracking (reroute immediately from destination on takeoff)
--------------------------------------------------------------------------------
local activeFlight = nil

local function FindFlightNodeByTaxiName(tName)
	if type(tName) ~= "string" or tName == "" then return nil, nil end
	local shortTaxi = (tName:match("^([^,]+)") or tName):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local side = QRP.PlayerSide()
	local subID, subFp = nil, nil
	for fpID, fp in pairs((QRP.Data and QRP.Data.FlightNodes) or {}) do
		if SideMatches(fp.side, side) and fp.name then
			local shortFp = (fp.name:match("^([^,]+)") or fp.name):lower():gsub("^%s+", ""):gsub("%s+$", "")
			if shortTaxi == shortFp then
				return fpID, fp
			end
			if not subID and (shortTaxi:find(shortFp, 1, true) or shortFp:find(shortTaxi, 1, true)) then
				subID, subFp = fpID, fp
			end
		end
	end
	return subID, subFp
end

function Travel.ActiveFlight()
	if QRP.freshPreview then return nil end
	if not activeFlight then return nil end
	local onTaxi = (QRP.SafeCall(UnitOnTaxi, "player") == true)
	if onTaxi then
		activeFlight.confirmed = true
		return activeFlight
	end
	local now = GetTime and GetTime() or 0
	if not activeFlight.confirmed and (now - (activeFlight.startedAt or 0)) < 2.0 then
		return activeFlight
	end
	activeFlight = nil
	return nil
end

function Travel.SetActiveFlight(dest)
	activeFlight = dest
end

local function OnTakeTaxiNode(slot)
	local tName = QRP.SafeCall(TaxiNodeName, slot)
	local fpID, fp = FindFlightNodeByTaxiName(tName)
	if not (fpID and fp) then return end
	local pt = Travel.Point(fp.map, fp.x, fp.y)
	if not pt then return end
	local flight = {
		fpID = fpID,
		name = fp.name,
		map = fp.map,
		x = fp.x,
		y = fp.y,
		pos = pt,
		startedAt = GetTime and GetTime() or 0,
		confirmed = false,
	}
	activeFlight = flight
	if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
		QRP.RoutePlanner.InvalidateCache()
	end
	QRP.ScheduleRecompute(0.1)
	QRP.After(2.0, function()
		if activeFlight == flight and not flight.confirmed and not (QRP.SafeCall(UnitOnTaxi, "player") == true) then
			activeFlight = nil
			if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
				QRP.RoutePlanner.InvalidateCache()
			end
			QRP.ScheduleRecompute(0.05)
		end
	end)
end

if hooksecurefunc and TakeTaxiNode then
	hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
end

QRP.On("PLAYER_CONTROL_LOST", function()
	if activeFlight and (QRP.SafeCall(UnitOnTaxi, "player") == true) then
		activeFlight.confirmed = true
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		QRP.ScheduleRecompute(0.05)
	end
end)

QRP.On("PLAYER_CONTROL_GAINED", function()
	if activeFlight and not (QRP.SafeCall(UnitOnTaxi, "player") == true) then
		activeFlight = nil
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		QRP.ScheduleRecompute(0.1)
	end
end)

local function BuildGraph()
	local side = QRP.PlayerSide()
	local rideSpeed = Travel.PlayerGroundSpeed()
	if graphNodes and builtSide == side and builtRideSpeed == rideSpeed then
		return graphNodes, graphByZone
	end
	wipe(distCache)
	distCacheRows = 0
	wipe(nodeDistCache)

	local nodes = {}
	local byZone = {}
	local hostile = (QRP.Data and QRP.Data.HostileCapitals and QRP.Data.HostileCapitals[side]) or {}

	local function AddNode(n)
		local idx = #nodes + 1
		n.idx = idx
		n.edges = {}
		nodes[idx] = n
		if n.map then
			byZone[n.map] = byZone[n.map] or {}
			byZone[n.map][#byZone[n.map] + 1] = n
		end
		return n
	end

	local function AddEdge(a, b, cost, kind, label)
		a.edges[#a.edges + 1] = { to = b.idx, cost = cost, kind = kind, label = label }
	end

	local flightNodes = {}
	for fpID, fp in pairs((QRP.Data and QRP.Data.FlightNodes) or {}) do
		if SideMatches(fp.side, side) and IsFlightKnown(fpID) then
			local pt = Travel.Point(fp.map, fp.x, fp.y)
			if pt then
				local n = AddNode({
					kind = "flight",
					fpID = fpID,
					name = fp.name,
					map = fp.map,
					x = fp.x,
					y = fp.y,
					inst = pt.inst,
					wx = pt.wx,
					wy = pt.wy,
				})
				flightNodes[#flightNodes + 1] = n
			end
		end
	end

	for i = 1, #flightNodes do
		for j = i + 1, #flightNodes do
			local a, b = flightNodes[i], flightNodes[j]
			if a.inst == b.inst then
				local d = Travel.Distance(a, b)
				local secs = math.floor(d / FLY_SPEED + FLIGHT_OVERHEAD + 0.5)
				AddEdge(a, b, secs, "fly", "Fly to " .. b.name)
				AddEdge(b, a, secs, "fly", "Fly to " .. a.name)
			end
		end
	end

	for _, ship in ipairs((QRP.Data and QRP.Data.Ships) or {}) do
		if SideMatches(ship.side, side) then
			local pFrom = Travel.Point(ship.fromMap, ship.fx, ship.fy)
			local pTo = Travel.Point(ship.toMap, ship.tx, ship.ty)
			if pFrom and pTo then
				local na = AddNode({
					kind = ship.kind,
					name = ship.label,
					map = ship.fromMap,
					x = ship.fx,
					y = ship.fy,
					inst = pFrom.inst,
					wx = pFrom.wx,
					wy = pFrom.wy,
				})
				local nb = AddNode({
					kind = "landing",
					name = QRP.MapName(ship.toMap),
					map = ship.toMap,
					x = ship.tx,
					y = ship.ty,
					inst = pTo.inst,
					wx = pTo.wx,
					wy = pTo.wy,
				})
				AddEdge(na, nb, ship.time or 240, ship.kind, ship.label)
			end
		end
	end

	for _, rc in ipairs((QRP.Data and QRP.Data.RoadCrossings) or {}) do
		local pa = Travel.Point(rc[1], rc[2], rc[3])
		local pb = Travel.Point(rc[4], rc[5], rc[6])
		if pa and pb then
			local na = AddNode({
				kind = "road",
				name = QRP.MapName(rc[4]),
				map = rc[1],
				x = rc[2],
				y = rc[3],
				inst = pa.inst,
				wx = pa.wx,
				wy = pa.wy,
			})
			local nb = AddNode({
				kind = "road",
				name = QRP.MapName(rc[1]),
				map = rc[4],
				x = rc[5],
				y = rc[6],
				inst = pb.inst,
				wx = pb.wx,
				wy = pb.wy,
			})
			local penA = hostile[rc[4]] and HOSTILE_PENALTY or 0
			local penB = hostile[rc[1]] and HOSTILE_PENALTY or 0
			local extra = rc[7] or 0
			local guardPen = (rc[8] and ((rc[8] == "A" and side == "Alliance") or (rc[8] == "H" and side == "Horde"))) and 120 or 0
			AddEdge(na, nb, CROSSING_COST + extra + guardPen + penA, "road", "Cross into " .. QRP.MapName(rc[4]))
			AddEdge(nb, na, CROSSING_COST + extra + guardPen + penB, "road", "Cross into " .. QRP.MapName(rc[1]))
		end
	end

	for zone, list in pairs(byZone) do
		local pen = hostile[zone] and HOSTILE_PENALTY or 0
		for i = 1, #list do
			for j = i + 1, #list do
				local a, b = list[i], list[j]
				if a.inst == b.inst then
					local ride = Travel.Distance(a, b) / rideSpeed * 1.15 + pen
					AddEdge(a, b, ride, "ride")
					AddEdge(b, a, ride, "ride")
				end
			end
		end
	end

	graphNodes = nodes
	graphByZone = byZone
	builtSide = side
	builtRideSpeed = rideSpeed
	return nodes, byZone
end

--------------------------------------------------------------------------------
-- Dijkstra Shortest Path
--------------------------------------------------------------------------------
local function RunDijkstra(startPt, endPt)
	if not (startPt and endPt) then return 600, {} end
	local rideSpeed = Travel.PlayerGroundSpeed()
	if startPt.map == endPt.map and startPt.inst == endPt.inst then
		local direct = Travel.Distance(startPt, endPt) / rideSpeed * 1.1
		if direct < 120 then return direct, {} end
	end

	local nodes, byZone = BuildGraph()
	local N = #nodes
	local startIdx = N + 1
	local endIdx = N + 2

	local dist = {}
	local prev = {}
	local prevEdge = {}
	local visited = {}
	for i = 1, endIdx do dist[i] = math.huge end
	dist[startIdx] = 0

	local startEdges = {}
	if startPt.map == endPt.map and startPt.inst == endPt.inst then
		local direct = Travel.Distance(startPt, endPt) / rideSpeed * 1.15
		startEdges[#startEdges + 1] = { to = endIdx, cost = direct, kind = "ride" }
	end
	for _, n in ipairs(byZone[startPt.map] or {}) do
		if n.inst == startPt.inst then
			startEdges[#startEdges + 1] = { to = n.idx, cost = Travel.Distance(startPt, n) / rideSpeed * 1.15, kind = "ride" }
		end
	end
	if #startEdges == 0 then
		local nearest = {}
		for _, n in ipairs(nodes) do
			if n.inst == startPt.inst then
				nearest[#nearest + 1] = { idx = n.idx, d = Travel.Distance(startPt, n) }
			end
		end
		table.sort(nearest, function(a, b) return a.d < b.d end)
		for i = 1, math.min(3, #nearest) do
			startEdges[#startEdges + 1] = { to = nearest[i].idx, cost = nearest[i].d / rideSpeed * 1.25, kind = "ride" }
		end
	end

	local toEndCost = {}
	local endZoneNodes = byZone[endPt.map] or {}
	if #endZoneNodes > 0 then
		for _, n in ipairs(endZoneNodes) do
			if n.inst == endPt.inst then
				toEndCost[n.idx] = Travel.Distance(n, endPt) / rideSpeed * 1.15
			end
		end
	else
		local nearest = {}
		for _, n in ipairs(nodes) do
			if n.inst == endPt.inst then
				nearest[#nearest + 1] = { idx = n.idx, d = Travel.Distance(n, endPt) }
			end
		end
		table.sort(nearest, function(a, b) return a.d < b.d end)
		for i = 1, math.min(3, #nearest) do
			toEndCost[nearest[i].idx] = nearest[i].d / rideSpeed * 1.25
		end
	end

	for _ = 1, endIdx do
		local u, bestD = nil, math.huge
		for i = 1, endIdx do
			if not visited[i] and dist[i] < bestD then
				u, bestD = i, dist[i]
			end
		end
		if not u or u == endIdx then break end
		visited[u] = true

		local edges = (u == startIdx) and startEdges or (nodes[u] and nodes[u].edges) or nil
		if edges then
			for _, e in ipairs(edges) do
				local nd = bestD + e.cost
				if nd < dist[e.to] then
					dist[e.to] = nd
					prev[e.to] = u
					prevEdge[e.to] = e
				end
			end
		end
		local ec = toEndCost[u]
		if ec then
			local nd = bestD + ec
			if nd < dist[endIdx] then
				dist[endIdx] = nd
				prev[endIdx] = u
				prevEdge[endIdx] = { to = endIdx, cost = ec, kind = "ride" }
			end
		end
	end

	if dist[endIdx] == math.huge then
		return 900, {}
	end

	local chain = {}
	local cur = endIdx
	while cur and cur ~= startIdx do
		local p = prev[cur]
		local e = prevEdge[cur]
		if p and e then
			chain[#chain + 1] = { from = p, to = cur, edge = e }
		end
		cur = p
	end

	local steps = {}
	for i = #chain, 1, -1 do
		local seg = chain[i]
		local e = seg.edge
		local fromNode = nodes[seg.from]
		local toNode = nodes[seg.to]
		if e.kind == "fly" and fromNode and toNode then
			steps[#steps + 1] = {
				kind = "fly",
				map = fromNode.map,
				x = fromNode.x,
				y = fromNode.y,
				destMap = toNode.map,
				destX = toNode.x,
				destY = toNode.y,
				destName = toNode.name,
				fromName = fromNode.name,
				secs = math.floor(e.cost + 0.5),
			}
		elseif (e.kind == "boat" or e.kind == "zeppelin") and fromNode and toNode then
			steps[#steps + 1] = {
				kind = e.kind,
				map = fromNode.map,
				x = fromNode.x,
				y = fromNode.y,
				destMap = toNode.map,
				label = e.label,
				secs = math.floor(e.cost + 0.5),
			}
		elseif e.kind == "road" and fromNode and toNode then
			steps[#steps + 1] = {
				kind = "road",
				map = fromNode.map,
				x = fromNode.x,
				y = fromNode.y,
				destMap = toNode.map,
				label = e.label,
				secs = math.floor(e.cost + 0.5),
			}
		end
	end

	return dist[endIdx], steps
end

local function GetNodeDists(startIdx, nodes)
	local cached = nodeDistCache[startIdx]
	if cached then return cached end

	local N = #nodes
	local dist = {}
	local visited = {}
	for i = 1, N do dist[i] = math.huge end
	dist[startIdx] = 0

	for _ = 1, N do
		local u, bestD = nil, math.huge
		for i = 1, N do
			if not visited[i] and dist[i] < bestD then
				u, bestD = i, dist[i]
			end
		end
		if not u then break end
		visited[u] = true
		local edges = nodes[u] and nodes[u].edges
		if edges then
			for i = 1, #edges do
				local e = edges[i]
				local nd = bestD + e.cost
				if nd < dist[e.to] then
					dist[e.to] = nd
				end
			end
		end
	end

	nodeDistCache[startIdx] = dist
	return dist
end

local function GetAccessNodes(pt, nodes, byZone, rideSpeed, outIdx, outCost)
	local count = 0
	local zoneNodes = byZone[pt.map]
	if zoneNodes and #zoneNodes > 0 then
		for i = 1, #zoneNodes do
			local n = zoneNodes[i]
			if n.inst == pt.inst then
				count = count + 1
				outIdx[count] = n.idx
				outCost[count] = Travel.Distance(pt, n) / rideSpeed * 1.15
			end
		end
		return count
	end

	local d1, d2, d3 = math.huge, math.huge, math.huge
	local i1, i2, i3 = nil, nil, nil
	for i = 1, #nodes do
		local n = nodes[i]
		if n.inst == pt.inst then
			local d = Travel.Distance(pt, n)
			if d < d1 then
				d3, i3 = d2, i2
				d2, i2 = d1, i1
				d1, i1 = d, n.idx
			elseif d < d2 then
				d3, i3 = d2, i2
				d2, i2 = d, n.idx
			elseif d < d3 then
				d3, i3 = d, n.idx
			end
		end
	end
	if i1 then count = count + 1; outIdx[count] = i1; outCost[count] = d1 / rideSpeed * 1.25 end
	if i2 then count = count + 1; outIdx[count] = i2; outCost[count] = d2 / rideSpeed * 1.25 end
	if i3 then count = count + 1; outIdx[count] = i3; outCost[count] = d3 / rideSpeed * 1.25 end
	return count
end

function Travel.Time(startPt, endPt)
	if not (startPt and endPt) then return 600 end
	local k1 = (startPt.map or 0) * 1000000 + math.floor((startPt.x or 0) + 0.5) * 1000 + math.floor((startPt.y or 0) + 0.5)
	local k2 = (endPt.map or 0) * 1000000 + math.floor((endPt.x or 0) + 0.5) * 1000 + math.floor((endPt.y or 0) + 0.5)
	local row = distCache[k1]
	if row and row[k2] then return row[k2] end

	local rideSpeed = Travel.PlayerGroundSpeed()
	local best = math.huge
	if startPt.map == endPt.map and startPt.inst == endPt.inst then
		local distYds = Travel.Distance(startPt, endPt)
		local direct = distYds / rideSpeed * 1.1
		if direct < 120 then
			if not row then
				if distCacheRows >= MAX_DIST_CACHE_ROWS then
					wipe(distCache)
					distCacheRows = 0
				end
				row = {}
				distCache[k1] = row
				distCacheRows = distCacheRows + 1
			end
			row[k2] = direct
			return direct
		end
		best = distYds / rideSpeed * 1.15
	end

	local nodes, byZone = BuildGraph()
	local sCount = GetAccessNodes(startPt, nodes, byZone, rideSpeed, sIdx, sCost)
	local eCount = GetAccessNodes(endPt, nodes, byZone, rideSpeed, eIdx, eCost)
	if sCount > 0 and eCount > 0 then
		for i = 1, sCount do
			local dRow = GetNodeDists(sIdx[i], nodes)
			local sc = sCost[i]
			if sc < best then
				for j = 1, eCount do
					local cand = sc + dRow[eIdx[j]] + eCost[j]
					if cand < best then
						best = cand
					end
				end
			end
		end
	end

	if best == math.huge then best = 900 end
	if not row then
		if distCacheRows >= MAX_DIST_CACHE_ROWS then
			wipe(distCache)
			distCacheRows = 0
		end
		row = {}
		distCache[k1] = row
		distCacheRows = distCacheRows + 1
	end
	row[k2] = best
	return best
end

function Travel.Steps(startPt, endPt)
	local secs, steps = RunDijkstra(startPt, endPt)
	return steps, secs
end

--------------------------------------------------------------------------------
-- Available Teleports / Hearthstone
--------------------------------------------------------------------------------
-- Values can be a single flight nodeID or { A = allianceNodeID, H = hordeNodeID } for neutral hubs.
local BIND_LOOKUP = {
	-- Alliance
	["Stormwind"] = 2, ["Trade District"] = 2, ["Ironforge"] = 6, ["Menethil"] = 7,
	["Thelsamar"] = 8, ["Darkshire"] = 12, ["Southshore"] = 14, ["Refuge Pointe"] = 16,
	["Auberdine"] = 26, ["Astranaar"] = 28, ["Theramore"] = 32, ["Sentinel Hill"] = 4,
	["Lakeshire"] = 5, ["Aerie Peak"] = 43, ["Feathermoon"] = 41, ["Nijel's Point"] = 37,
	-- Horde
	["Orgrimmar"] = 23, ["Valley of Strength"] = 23, ["Thunder Bluff"] = 22, ["Undercity"] = 11,
	["The Sepulcher"] = 10, ["Crossroads"] = 25, ["Camp Taurajo"] = 77, ["Grom'gol"] = 20,
	["Kargath"] = 21, ["Tarren Mill"] = 13, ["Stonard"] = 56, ["Hammerfall"] = 17,
	["Freewind Post"] = 30, ["Sun Rock Retreat"] = 29, ["Camp Mojache"] = 42,
	["Shadowprey"] = 38, ["Brackenwall"] = 55, ["Splintertree"] = 61, ["Revantusk"] = 76,
	["Flame Crest"] = 70, ["Zoram'gar"] = 58, ["Bloodvenom"] = 48,
	-- Neutral (separate A/H flight node IDs)
	["Booty Bay"] = { A = 19, H = 18 },
	["Gadgetzan"] = { A = 39, H = 40 },
	["Everlook"]  = { A = 52, H = 53 },
	["Light's Hope"] = { A = 67, H = 68 },
	["Ratchet"] = 80,
}

local function IsSpellKnownSafe(spellID)
	return IsSpellKnownFast(spellID)
end

local function SpellCooldownRemaining(spellID)
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
		if ok and type(info) == "table" and info.startTime and info.duration and info.duration > 1.5 then
			return math.max(0, (info.startTime + info.duration) - GetTime())
		end
	elseif GetSpellCooldown then
		local start, dur = GetSpellCooldown(spellID)
		if start and dur and dur > 1.5 then
			return math.max(0, (start + dur) - GetTime())
		end
	end
	return 0
end

local MAGE_TELEPORTS = {
	{ spellID = 3561, side = "Alliance", minLevel = 20, name = "Teleport: Stormwind",     map = 1453, x = 49.6, y = 87.2 },
	{ spellID = 3562, side = "Alliance", minLevel = 20, name = "Teleport: Ironforge",     map = 1455, x = 27.2, y = 8.6  },
	{ spellID = 3565, side = "Alliance", minLevel = 30, name = "Teleport: Darnassus",     map = 1457, x = 40.4, y = 81.8 },
	{ spellID = 3567, side = "Horde",    minLevel = 20, name = "Teleport: Orgrimmar",     map = 1454, x = 38.6, y = 85.4 },
	{ spellID = 3563, side = "Horde",    minLevel = 20, name = "Teleport: Undercity",     map = 1458, x = 85.2, y = 17.0 },
	{ spellID = 3566, side = "Horde",    minLevel = 30, name = "Teleport: Thunder Bluff", map = 1456, x = 22.2, y = 13.8 },
}

function Travel.GetTeleports()
	if QRP.freshPreview then return {} end
	if QRP.db and QRP.db.useTeleports == false then return {} end
	local list = {}
	local nodes = BuildGraph()
	local byID = {}
	for _, n in ipairs(nodes) do
		if n.fpID then byID[n.fpID] = n end
	end

	local classToken
	if UnitClass then
		local _, tok = UnitClass("player")
		classToken = tok
	end
	local playerLevel = (UnitLevel and UnitLevel("player")) or 60
	local side = QRP.PlayerSide()

	local bindDest, bindName
	if GetBindLocation then
		local bind = GetBindLocation()
		if type(bind) == "string" and bind ~= "" then
			bindName = bind
			local fpID
			local sideTag = (side == "Horde") and "H" or "A"
			for pattern, id in pairs(BIND_LOOKUP) do
				if bind:find(pattern, 1, true) then
					local resolved = (type(id) == "table") and id[sideTag] or id
					if resolved and byID[resolved] then
						fpID = resolved
						break
					end
				end
			end
			if fpID and byID[fpID] then
				local n = byID[fpID]
				bindDest = Travel.Point(n.map, n.x, n.y)
				local ready = 0
				if C_Container and C_Container.GetItemCooldown then
					local start, dur = C_Container.GetItemCooldown(6948)
					if start and dur and dur > 0 then ready = math.max(0, (start + dur) - GetTime()) end
				end
				list[#list + 1] = {
					key = "hearth",
					kind = "hearth",
					name = "Hearthstone (" .. bind .. ")",
					cast = 15,
					cd = 3600,
					ready = ready,
					dest = bindDest,
				}
			end
		end
	end

	if classToken == "SHAMAN" and bindDest and IsSpellKnownSafe(556) then
		list[#list + 1] = {
			key = "astral",
			kind = "hearth",
			name = "Astral Recall (" .. (bindName or "Hearth") .. ")",
			cast = 15,
			cd = 900,
			ready = SpellCooldownRemaining(556),
			dest = bindDest,
		}
	end

	if classToken == "DRUID" and (IsSpellKnownSafe(18960) or playerLevel >= 10) then
		local dest = Travel.Point(1450, 54.0, 32.0)
		if dest then
			list[#list + 1] = {
				key = "moonglade",
				kind = "teleport",
				name = "Teleport: Moonglade",
				cast = 15,
				cd = 0,
				ready = 0,
				dest = dest,
			}
		end
	end

	if classToken == "MAGE" then
		for _, mt in ipairs(MAGE_TELEPORTS) do
			if mt.side == side and (IsSpellKnownSafe(mt.spellID) or playerLevel >= mt.minLevel) then
				local dest = Travel.Point(mt.map, mt.x, mt.y)
				if dest then
					list[#list + 1] = {
						key = "mage_" .. mt.spellID,
						kind = "teleport",
						name = mt.name,
						cast = 15,
						cd = 0,
						ready = 0,
						dest = dest,
					}
				end
			end
		end
	end

	return list
end
