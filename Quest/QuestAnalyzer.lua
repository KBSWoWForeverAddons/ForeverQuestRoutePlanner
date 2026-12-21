-- Quest Route Planner: Quest Log scanner, QuestieDB bridge,
-- vendor-buyable objective detection, completion time estimation, and chain lookahead.
local _, QRP = ...

local QA = {}
QRP.QuestAnalyzer = QA

local scanCache = nil
local scanCacheAt = 0
local availCache = nil
local availCacheAt = 0
local dungeonScanCache = {}
local freshZoneCache = {}
local zoneOrSortIndex = nil
local questNameIndex = nil
local manualQuestCache = {}
local SCAN_CACHE_TTL = 2.0
local AVAIL_CACHE_TTL = 4.0
local DUNGEON_CACHE_TTL = 10.0
local azerothMapsCache = nil

-- Cache recipes the player can craft whenever a tradeskill window is opened.
local function ScanOpenTradeSkill()
	if not (QRP.charDB) then return end
	QRP.charDB.knownRecipes = QRP.charDB.knownRecipes or {}
	local recipes = QRP.charDB.knownRecipes
	local changed = false

	-- Modern C_TradeSkillUI API (Dragonflight/Forever 16001+)
	if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
		local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
		if ok and type(ids) == "table" then
			for _, rid in ipairs(ids) do
				local rok, info = pcall(C_TradeSkillUI.GetRecipeInfo, rid)
				if rok and type(info) == "table" and info.learned and info.name then
					local key = info.name:lower()
					if not recipes[key] then
						recipes[key] = true
						changed = true
					end
					if C_TradeSkillUI.GetRecipeSchematic then
						local sok, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, rid, false)
						if sok and type(sch) == "table" and sch.outputItemID then
							recipes[sch.outputItemID] = true
						end
					end
				end
			end
		end
	end

	-- Classic GetNumTradeSkills API fallback
	if GetNumTradeSkills and GetTradeSkillInfo then
		local okN, num = pcall(GetNumTradeSkills)
		if okN and type(num) == "number" then
			for i = 1, num do
				local okI, name, sType = pcall(GetTradeSkillInfo, i)
				if okI and type(name) == "string" and sType ~= "header" then
					local key = name:lower()
					if not recipes[key] then
						recipes[key] = true
						changed = true
					end
				end
			end
		end
	end

	if changed and QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
		QRP.RoutePlanner.InvalidateCache()
		QRP.ScheduleRecompute(0.15)
	end
end

QRP.On("TRADE_SKILL_SHOW", function() QRP.After(0.2, ScanOpenTradeSkill) end)
QRP.On("TRADE_SKILL_LIST_UPDATE", ScanOpenTradeSkill)

function QA.CanCraftItem(itemID, itemName)
	if QRP.freshPreview then return false, nil end
	local profHint = nil
	if itemName and QRP.Data and QRP.Data.CraftableItemProfessions then
		profHint = QRP.Data.CraftableItemProfessions[itemName:lower()]
	end
	local recipes = QRP.charDB and QRP.charDB.knownRecipes
	if type(recipes) == "table" then
		if itemID and recipes[itemID] then return true, profHint end
		if itemName and recipes[itemName:lower()] then return true, profHint end
	end
	return false, profHint
end

local function GetQuestie()
	if not (QuestieLoader and QuestieLoader.ImportModule) then return nil, nil, nil, nil end
	local ok1, qdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
	local ok2, zdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
	local ok3, aq = pcall(QuestieLoader.ImportModule, QuestieLoader, "AvailableQuests")
	local ok4, qc = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieCorrections")
	return (ok1 and qdb) or nil, (ok2 and zdb) or nil, (ok3 and aq) or nil, (ok4 and qc) or nil
end

-- Returns "Alliance", "Horde", or nil (both factions) based on QuestieDB requiredRaces bitmask.
local ALLIANCE_RACE_BITS = { 1, 4, 8, 64, 1024, 4294967296 }
local HORDE_RACE_BITS = { 2, 16, 32, 128, 512, 8589934592 }

local function HasBit(mask, bitVal)
	return (math.floor(mask / bitVal) % 2) == 1
end

local function GetQuestFactionTag(qo)
	local mask = qo and qo.requiredRaces
	if type(mask) ~= "number" or mask <= 0 then return nil end
	local hasA, hasH = false, false
	for _, b in ipairs(ALLIANCE_RACE_BITS) do
		if HasBit(mask, b) then hasA = true; break end
	end
	for _, b in ipairs(HORDE_RACE_BITS) do
		if HasBit(mask, b) then hasH = true; break end
	end
	if hasA and not hasH then return "Alliance" end
	if hasH and not hasA then return "Horde" end
	return nil
end

function QRP.FormatFactionTag(factionTag)
	if factionTag == "Alliance" then
		return " |cff4499ff(Alliance only)|r"
	elseif factionTag == "Horde" then
		return " |cffff8833(Horde only)|r"
	end
	return ""
end

-- Verifies a quest is valid and doable in WoW: Forever (not hidden/blacklisted,
-- not SoD/non-Forever, not wrong race/class/faction, not repeatable, not PvP).
local function IsForeverEligibleQuest(qid, QuestieDB, QuestieCorrections, excludeInstances, isChainFollowUp)
	if not qid or not QuestieDB then return true end

	-- Forever/Questie blacklist (excludes SoD, Classic-only, disabled, and hidden quests)
	if QuestieCorrections and type(QuestieCorrections.hiddenQuests) == "table" and QuestieCorrections.hiddenQuests[qid] then
		return false
	end
	if type(QuestieDB.autoBlacklist) == "table" and QuestieDB.autoBlacklist[qid] then
		return false
	end
	if QuestieDB.IsRuneAndShouldBeHidden then
		local ok, isHiddenRune = pcall(QuestieDB.IsRuneAndShouldBeHidden, qid)
		if ok and isHiddenRune then return false end
	end

	-- Exclude Tier 0.5 (Dungeon Set 2) upgrade quests
	if QRP.Data and QRP.Data.Tier05QuestIds and QRP.Data.Tier05QuestIds[qid] then
		return false
	end
	if QRP.Data and QRP.Data.Tier05Keywords and QuestieDB.QueryQuestSingle then
		local nok, qName = pcall(QuestieDB.QueryQuestSingle, qid, "name")
		if nok and type(qName) == "string" then
			local lower = qName:lower()
			for _, kw in ipairs(QRP.Data.Tier05Keywords) do
				if lower:find(kw, 1, true) then
					return false
				end
			end
		end
	end

	-- Exclude repeatable quests (e.g., cloth donations like "A Donation of Mageweave")
	if QuestieDB.IsRepeatable then
		local ok, rep = pcall(QuestieDB.IsRepeatable, qid)
		if ok and rep then return false end
	end

	-- Exclude PvP quests
	if QuestieDB.IsPvPQuest then
		local ok, pvp = pcall(QuestieDB.IsPvPQuest, qid)
		if ok and pvp then return false end
	end

	-- Exclude dungeon/raid quests using QuestieDB + dungeon catalog (works even when not in the quest log)
	if excludeInstances then
		if QuestieDB.IsDungeonQuest then
			local ok, isDung = pcall(QuestieDB.IsDungeonQuest, qid)
			if ok and isDung then return false end
		end
		if QuestieDB.IsRaidQuest then
			local ok, isRaid = pcall(QuestieDB.IsRaidQuest, qid)
			if ok and isRaid then return false end
		end
		if QRP.Data and QRP.Data.IsDungeonQuest then
			local zos = nil
			if QuestieDB.QueryQuestSingle then
				local zok, z = pcall(QuestieDB.QueryQuestSingle, qid, "zoneOrSort")
				if zok and type(z) == "number" then zos = z end
			end
			if QRP.Data.IsDungeonQuest(qid, zos) then return false end
		end
	end

	-- For available quests (not future chain steps whose prerequisite isn't done yet),
	-- require QuestieDB.IsDoable() so race/class/rep/prereq/Forever rules match Questie exactly.
	if not isChainFollowUp and QuestieDB.IsDoable then
		local ok, doable = pcall(QuestieDB.IsDoable, qid)
		if ok and doable == false then return false end
	end

	return true
end

function QA.HasQuestie()
	local qdb = GetQuestie()
	return qdb ~= nil
end

function QA.ClearCache()
	scanCache = nil
	scanCacheAt = 0
	availCache = nil
	availCacheAt = 0
	wipe(dungeonScanCache)
	wipe(freshZoneCache)
	wipe(manualQuestCache)
end

-- Builds a one-time [zoneOrSort] -> { qid, ... } index so switching dungeons
-- is O(dungeon quests) instead of scanning all 6,000+ QuestieDB entries every click.
local function GetZoneOrSortIndex(QuestieDB)
	if zoneOrSortIndex then return zoneOrSortIndex end
	if not (QuestieDB and QuestieDB.QuestPointers) then return nil end
	local idx = {}
	for qid in pairs(QuestieDB.QuestPointers) do
		if type(qid) == "number" then
			local zok, zos = pcall(QuestieDB.QueryQuestSingle, qid, "zoneOrSort")
			if (not zok or zos == nil) and QuestieDB.GetQuest then
				local qok, qt = pcall(QuestieDB.GetQuest, qid)
				if qok and type(qt) == "table" then zos = qt.zoneOrSort end
			end
			if type(zos) == "number" then
				local list = idx[zos]
				if not list then
					list = {}
					idx[zos] = list
				end
				list[#list + 1] = qid
			end
		end
	end
	zoneOrSortIndex = idx
	return idx
end

local function GetAzerothZoneMaps()
	if azerothMapsCache then return azerothMapsCache end
	azerothMapsCache = {}
	local zoneType = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
	if C_Map and C_Map.GetMapChildrenInfo then
		local ok, kids = pcall(C_Map.GetMapChildrenInfo, 947, zoneType, true)
		if ok and type(kids) == "table" then
			for _, k in ipairs(kids) do
				if type(k) == "table" and type(k.mapID) == "number" then
					azerothMapsCache[#azerothMapsCache + 1] = k.mapID
				end
			end
		end
	end
	return azerothMapsCache
end

local function AreaToMap(areaId, ZoneDB)
	if not areaId or areaId <= 0 then return nil end
	if ZoneDB and ZoneDB.GetUiMapIdByAreaId then
		local ok, m = pcall(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaId)
		if ok and type(m) == "number" and m > 0 then
			return QRP.Travel.ZoneOf(m) or m
		end
	end
	return nil
end

-- Converts a Questie spawns table { [areaId] = { {x, y}, ... } } into a list of
-- { map, x, y, pos } points.
local function ExtractSpawnPoints(spawns, ZoneDB, maxPerZone)
	local pts = {}
	if type(spawns) ~= "table" then return pts end
	maxPerZone = maxPerZone or 12
	for areaId, coords in pairs(spawns) do
		local mapID = AreaToMap(areaId, ZoneDB)
		if mapID and type(coords) == "table" then
			local n = #coords
			local function PushCoord(c)
				if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and c[1] > 0 and c[2] > 0 then
					local pos = QRP.Travel.Point(mapID, c[1], c[2])
					if pos then
						pts[#pts + 1] = { map = mapID, x = c[1], y = c[2], pos = pos }
					end
				end
			end
			if n <= maxPerZone then
				for idx = 1, n do
					PushCoord(coords[idx])
				end
			elseif maxPerZone == 1 then
				PushCoord(coords[1])
			else
				for k = 0, maxPerZone - 1 do
					local idx = math.floor(1 + k * (n - 1) / (maxPerZone - 1) + 0.5)
					PushCoord(coords[idx])
				end
			end
		end
	end
	return pts
end

-- Picks the representative point from a list of { map, x, y, pos } closest to nearPt (or first).
function QA.PickBestPoint(pts, nearPt)
	if not pts or #pts == 0 then return nil end
	if #pts == 1 or not nearPt then return pts[1] end
	local best, bestT = pts[1], math.huge
	for _, p in ipairs(pts) do
		local t = QRP.Travel.Time(nearPt, p.pos)
		if t < bestT then
			bestT = t
			best = p
		end
	end
	return best
end

-- Override NPCs whose first QuestieDB spawn/waypoint is a rare patrol point instead of their camp/hub
local NPC_SPAWN_OVERRIDE = {
	[738] = {
		{ map = 1434, x = 38.0, y = 4.0 }, -- Private Thorsen: Rebel Camp campfire
		{ map = 1434, x = 40.0, y = 8.2 }, -- Private Thorsen: Southern patrol endpoint
	},
}

local function IsNpcFriendlyToPlayer(npc)
	if type(npc) ~= "table" then return false end
	local f = npc.friendlyToFaction
	if type(f) == "string" and f ~= "" then
		if f == "AH" then return true end
		local side = QRP.PlayerSide()
		if f == "A" then return side == "Alliance" end
		if f == "H" then return side == "Horde" end
		return false
	end
	return npc.friendly ~= false
end

-- Resolves a Questie Finisher / Starter table ({ NPC = {...}, GameObject = {...} })
local function ResolveEntityList(npcIds, objIds, QuestieDB, ZoneDB, allowOtherFaction)
	local pts = {}
	local primaryName = nil
	local primaryNpcId = nil

	if QuestieDB and type(npcIds) == "table" then
		for _, npcId in ipairs(npcIds) do
			local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
			if ok and type(npc) == "table" and (allowOtherFaction or IsNpcFriendlyToPlayer(npc)) and npc.spawns then
				local ov = NPC_SPAWN_OVERRIDE[npcId]
				local nPts
				if ov then
					nPts = {}
					for _, pt in ipairs(ov) do
						nPts[#nPts + 1] = { map = pt.map, x = pt.x, y = pt.y }
					end
				else
					nPts = ExtractSpawnPoints(npc.spawns, ZoneDB, 2)
				end
				if #nPts > 0 then
					if not primaryName then
						primaryName = npc.name
						primaryNpcId = npcId
					end
					for _, p in ipairs(nPts) do
						p.npcName = npc.name
						p.npcId = npcId
						pts[#pts + 1] = p
					end
				end
			end
		end
	end

	if #pts == 0 and QuestieDB and type(objIds) == "table" then
		for _, objId in ipairs(objIds) do
			local ok, obj = pcall(QuestieDB.GetObject, QuestieDB, objId)
			if ok and type(obj) == "table" and obj.spawns then
				local oPts = ExtractSpawnPoints(obj.spawns, ZoneDB, 2)
				if #oPts > 0 then
					if not primaryName then primaryName = obj.name end
					for _, p in ipairs(oPts) do
						p.npcName = obj.name
						pts[#pts + 1] = p
					end
				end
			end
		end
	end

	return pts, primaryName, primaryNpcId
end

local function LocateTurnIn(questID, qo, QuestieDB, ZoneDB, isComplete)
	-- 1. QuestieDB Finisher (exact turn-in NPC/Object coords for both complete and incomplete quests)
	if qo and qo.Finisher and QuestieDB then
		local pts, npcName, npcId = ResolveEntityList(qo.Finisher.NPC, qo.Finisher.GameObject, QuestieDB, ZoneDB)
		if #pts > 0 then
			local p = pts[1]
			return {
				map = p.map, x = p.x, y = p.y, pos = p.pos,
				zoneName = QRP.MapName(p.map),
				npcName = p.npcName or npcName,
				npcId = p.npcId or npcId,
				candidates = pts,
			}
		end
	end

	-- 2. Blizzard NextWaypoint fallback (only reliable for completed quests)
	if isComplete and C_QuestLog and C_QuestLog.GetNextWaypoint then
		local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
		if ok and type(mapID) == "number" and type(x) == "number" and type(y) == "number" then
			local rm = QRP.Travel.ZoneOf(mapID) or mapID
			local rx = math.floor(x * 1000 + 0.5) / 10
			local ry = math.floor(y * 1000 + 0.5) / 10
			local pos = QRP.Travel.Point(rm, rx, ry)
			if pos then
				return { map = rm, x = rx, y = ry, pos = pos, zoneName = QRP.MapName(rm), exact = true }
			end
		end
	end

	-- 3. Blizzard GetQuestsOnMap fallback
	if C_QuestLog and C_QuestLog.GetQuestsOnMap then
		local bestMap, bestX, bestY, bestEdge
		for _, mapID in ipairs(GetAzerothZoneMaps()) do
			local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
			if ok and type(list) == "table" then
				for _, q in ipairs(list) do
					if type(q) == "table" and q.questID == questID and not q.isQuestStart
						and type(q.x) == "number" and type(q.y) == "number" then
						local edge = math.min(q.x, 1 - q.x, q.y, 1 - q.y)
						if not bestEdge or edge > bestEdge then
							bestEdge = edge
							bestMap = (type(q.mapID) == "number" and q.mapID or mapID)
							bestX = math.floor(q.x * 1000 + 0.5) / 10
							bestY = math.floor(q.y * 1000 + 0.5) / 10
						end
					end
				end
			end
		end
		if bestMap and bestX and bestY then
			local rm = QRP.Travel.ZoneOf(bestMap) or bestMap
			local pos = QRP.Travel.Point(rm, bestX, bestY)
			if pos then
				return { map = rm, x = bestX, y = bestY, pos = pos, zoneName = QRP.MapName(rm) }
			end
		end
	end

	return nil
end

-- Analyzes a single objective using QuestieDB for vendor/spawn info and work time.
local function AnalyzeObjective(objIdx, rawObj, qo, QuestieDB, ZoneDB)
	local numReq = (rawObj and rawObj.numRequired) or 1
	local numFul = (rawObj and rawObj.numFulfilled) or 0
	local finished = (rawObj and rawObj.finished) or (numFul >= numReq)
	if finished then return nil end

	local rem = math.max(1, numReq - numFul)
	local text = (rawObj and rawObj.text) or ""
	local objType = (rawObj and rawObj.type) or ""

	local qObj = qo and qo.ObjectiveData and qo.ObjectiveData[objIdx]
	if not qObj and qo and qo.ObjectiveData and text ~= "" then
		local lowerText = text:lower()
		for _, candidate in ipairs(qo.ObjectiveData) do
			if candidate.Text and lowerText:find(candidate.Text:lower(), 1, true) then
				qObj = candidate
				break
			end
		end
	end

	local kind = "field"
	local workSecs = rem * 12
	local spawns = {}
	local vendors = {}
	local dropZones = {}
	local hasMonsterOrObjectSource = false
	local itemID, itemName

	if qObj and QuestieDB then
		if qObj.Type == "item" and qObj.Id then
			itemID = qObj.Id
			local ok, item = pcall(QuestieDB.GetItem, QuestieDB, itemID)
			if ok and type(item) == "table" then
				itemName = item.name or QRP.ItemName(itemID)
				if type(item.Sources) == "table" then
					-- Check for friendly vendors first!
					for _, src in ipairs(item.Sources) do
						if src.Vendor and src.Id then
							local nok, npc = pcall(QuestieDB.GetNPC, QuestieDB, src.Id)
							if nok and type(npc) == "table" and IsNpcFriendlyToPlayer(npc) and npc.spawns then
								local vPts = ExtractSpawnPoints(npc.spawns, ZoneDB, 1)
								for _, p in ipairs(vPts) do
									p.npcName = npc.name or "Vendor"
									p.npcId = src.Id
									vendors[#vendors + 1] = p
								end
							end
						end
					end

					if #vendors > 0 then
						kind = "vendor"
						workSecs = 15
					else
						-- Monster/object drops
						local bestRate = 0.5
						for _, src in ipairs(item.Sources) do
							if src.Type == "monster" and src.Id then
								hasMonsterOrObjectSource = true
								local nok, npc = pcall(QuestieDB.GetNPC, QuestieDB, src.Id)
								if nok and type(npc) == "table" and npc.spawns then
									local nPts = ExtractSpawnPoints(npc.spawns, ZoneDB, 24)
									for _, p in ipairs(nPts) do
										p.label = npc.name
										if p.map then dropZones[p.map] = true end
										spawns[#spawns + 1] = p
									end
								end
								if QuestieDB.GetItemDroprate then
									local dok, rate = pcall(QuestieDB.GetItemDroprate, itemID, src.Id)
									if dok and type(rate) == "number" and rate > 0 then
										if rate > 1 then rate = rate / 100 end
										bestRate = math.max(bestRate, rate)
									end
								end
							elseif src.Type == "object" and src.Id then
								hasMonsterOrObjectSource = true
								local ook, obj = pcall(QuestieDB.GetObject, QuestieDB, src.Id)
								if ook and type(obj) == "table" and obj.spawns then
									local oPts = ExtractSpawnPoints(obj.spawns, ZoneDB, 2)
									for _, p in ipairs(oPts) do
										p.label = obj.name
										if p.map then dropZones[p.map] = true end
										spawns[#spawns + 1] = p
									end
								end
							end
							if #spawns >= 60 then break end
						end
						local estKills = math.min(40, math.ceil(rem / math.max(0.10, bestRate)))
						workSecs = estKills * 12
					end
				end
			end
		elseif qObj.Type == "monster" and qObj.Id then
			local nok, npc = pcall(QuestieDB.GetNPC, QuestieDB, qObj.Id)
			if nok and type(npc) == "table" and npc.spawns then
				local nPts = ExtractSpawnPoints(npc.spawns, ZoneDB, 24)
				for _, p in ipairs(nPts) do
					p.label = npc.name
					spawns[#spawns + 1] = p
				end
			end
			workSecs = rem * 12
		elseif qObj.Type == "object" and qObj.Id then
			local ook, obj = pcall(QuestieDB.GetObject, QuestieDB, qObj.Id)
			if ook and type(obj) == "table" and obj.spawns then
				local oPts = ExtractSpawnPoints(obj.spawns, ZoneDB, 3)
				for _, p in ipairs(oPts) do
					p.label = obj.name
					spawns[#spawns + 1] = p
				end
			end
			workSecs = rem * 10
		end
	end

	if #spawns == 0 and #vendors == 0 and qo and type(qo.triggerEnd) == "table" and type(qo.triggerEnd[2]) == "table" then
		spawns = ExtractSpawnPoints(qo.triggerEnd[2], ZoneDB, 2)
		workSecs = 30
	end

	return {
		kind = kind, -- "vendor" or "field"
		text = text ~= "" and text or (qObj and qObj.Text) or (itemName and (itemName .. " x" .. rem)) or "Objective",
		objType = objType,
		rem = rem,
		numFulfilled = numFul,
		numRequired = numReq,
		workSecs = workSecs,
		vendors = vendors,
		spawns = spawns,
		dropZones = dropZones,
		hasMonsterOrObjectSource = hasMonsterOrObjectSource,
		itemID = itemID,
		itemName = itemName,
	}
end

local function InferRequiredCount(qo, qObj, QuestieDB)
	local texts = {}
	if qObj and type(qObj.Text) == "string" and qObj.Text ~= "" then
		texts[#texts + 1] = qObj.Text
	end
	if qo and type(qo.objectivesText) == "table" then
		for _, line in ipairs(qo.objectivesText) do
			if type(line) == "string" and line ~= "" then texts[#texts + 1] = line end
		end
	elseif qo and type(qo.objectivesText) == "string" and qo.objectivesText ~= "" then
		texts[#texts + 1] = qo.objectivesText
	end

	local label = qObj and qObj.Text or ""
	if label == "" and qObj and qObj.Type == "item" and qObj.Id then
		label = QRP.ItemName(qObj.Id)
	elseif label == "" and qObj and qObj.Type == "monster" and qObj.Id and QuestieDB and QuestieDB.GetNPC then
		local ok, npc = pcall(QuestieDB.GetNPC, QuestieDB, qObj.Id)
		if ok and type(npc) == "table" and npc.name then label = npc.name end
	end
	if type(label) == "string" and label ~= "" then
		local clean = label:gsub("%s+slain%s*$", ""):gsub("%s+collected%s*$", "")
		local candidates = { clean:lower() }
		if candidates[1]:sub(-1) == "y" then
			candidates[2] = candidates[1]:sub(1, -2) .. "ies"
		end
		for _, cand in ipairs(candidates) do
			local esc = cand:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
			for _, t in ipairs(texts) do
				local lt = t:lower()
				local n = lt:match(esc .. ".-%d+/(%d+)")
					or lt:match("(%d+)%s*[xX]?%s*" .. esc)
					or lt:match(esc .. "%s*[xX:%(]+%s*(%d+)")
				if n then
					local num = tonumber(n)
					if num and num > 0 then return num end
				end
			end
		end
	end
	return 1
end

local function DetectInstanceTag(questID, info, QuestieDB, qo, header)
	local isDungeon, isRaid = false, false
	if C_QuestLog and C_QuestLog.GetQuestTagInfo then
		local ok, tag = pcall(C_QuestLog.GetQuestTagInfo, questID)
		if ok and type(tag) == "table" then
			local dungeonID = Enum and Enum.QuestTag and Enum.QuestTag.Dungeon or 81
			local raidID = Enum and Enum.QuestTag and Enum.QuestTag.Raid or 62
			local raid10 = Enum and Enum.QuestTag and Enum.QuestTag.Raid10 or 88
			local raid25 = Enum and Enum.QuestTag and Enum.QuestTag.Raid25 or 89
			if tag.tagID == dungeonID or tag.tagName == "Dungeon" then
				isDungeon = true
			elseif tag.tagID == raidID or tag.tagID == raid10 or tag.tagID == raid25 or tag.tagName == "Raid" then
				isRaid = true
			end
		end
	end
	if not isDungeon and not isRaid and QuestieDB then
		if QuestieDB.IsDungeonQuest then
			local ok, d = pcall(QuestieDB.IsDungeonQuest, questID)
			if ok and d then isDungeon = true end
		end
		if not isDungeon and QuestieDB.IsRaidQuest then
			local ok, r = pcall(QuestieDB.IsRaidQuest, questID)
			if ok and r then isRaid = true end
		end
	end
	if not isDungeon and not isRaid and QRP.Data and QRP.Data.IsDungeonQuest then
		local zos = qo and qo.zoneOrSort or nil
		if type(zos) ~= "number" and QuestieDB and QuestieDB.QueryQuestSingle then
			local zok, z = pcall(QuestieDB.QueryQuestSingle, questID, "zoneOrSort")
			if zok and type(z) == "number" then zos = z end
		end
		if QRP.Data.IsDungeonQuest(questID, zos, header) then
			isDungeon = true
		end
	end
	if not isDungeon and not isRaid and info and info.suggestedGroup and info.suggestedGroup >= 3 then
		isDungeon = true
	end
	return isDungeon, isRaid
end

function QA.IsInstanceQuest(questID, qo, header)
	local QuestieDB = GetQuestie()
	local d, r = DetectInstanceTag(questID, nil, QuestieDB, qo, header)
	return d or r
end

function QA.ScanQuestLog(force)
	if QRP.freshPreview then return {} end
	local now = GetTime and GetTime() or 0
	if not force and scanCache and (now - scanCacheAt) < SCAN_CACHE_TTL then
		return scanCache
	end

	local out = {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
		return out
	end

	local QuestieDB, ZoneDB = GetQuestie()
	local isCompleteFn = C_QuestLog.IsComplete or IsQuestComplete
	local num = C_QuestLog.GetNumQuestLogEntries() or 0
	local currentHeader = "General"
	local seen = {}

	for i = 1, num do
		local info = C_QuestLog.GetInfo(i)
		if type(info) == "table" then
			if info.isHeader then
				currentHeader = info.title or currentHeader
			elseif type(info.questID) == "number" and not seen[info.questID] then
				seen[info.questID] = true
				local qid = info.questID
				local complete = false
				if isCompleteFn then
					local ok, c = pcall(isCompleteFn, qid)
					complete = (ok and c == true)
				end

				local qo = nil
				if QuestieDB and QuestieDB.GetQuest then
					local ok, q = pcall(QuestieDB.GetQuest, qid)
					if ok and type(q) == "table" then qo = q end
				end

				local isDungeon, isRaid = DetectInstanceTag(qid, info, QuestieDB, qo, currentHeader)
				local turnIn = LocateTurnIn(qid, qo, QuestieDB, ZoneDB, complete)

				local incompleteObjs = {}
				local vendorReady = false
				local totalWorkSecs = 15 -- hand-in time
				local rawObjs = C_QuestLog.GetQuestObjectives and QRP.SafeCall(C_QuestLog.GetQuestObjectives, qid)

				if not complete and type(rawObjs) == "table" and #rawObjs > 0 then
					local allVendor = true
					for idx, rawObj in ipairs(rawObjs) do
						local aObj = AnalyzeObjective(idx, rawObj, qo, QuestieDB, ZoneDB)
						if aObj then
							-- Fallback spawn to turnIn zone if Questie had no spawn
							if #aObj.spawns == 0 and #aObj.vendors == 0 and turnIn then
								aObj.spawns = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos } }
							end
							incompleteObjs[#incompleteObjs + 1] = aObj
							totalWorkSecs = totalWorkSecs + (aObj.workSecs or 15)
							if aObj.kind ~= "vendor" then
								allVendor = false
							end
						end
					end
					if #incompleteObjs > 0 and allVendor then
						vendorReady = true
					end
				end

				local hasChain = (qo and qo.nextQuestInChain and qo.nextQuestInChain > 0) and true or false

				out[#out + 1] = {
					questID = qid,
					title = info.title or (qo and qo.name) or ("Quest #" .. tostring(qid)),
					level = info.level or (qo and qo.level) or 0,
					header = currentHeader,
					isComplete = complete,
					vendorReady = vendorReady,
					isDungeon = isDungeon,
					isRaid = isRaid,
					objectives = incompleteObjs,
					rawObjectives = rawObjs,
					turnIn = turnIn,
					workSecs = totalWorkSecs,
					hasChain = hasChain,
					nextQuestInChain = qo and qo.nextQuestInChain or nil,
					zoneOrSort = qo and qo.zoneOrSort or nil,
					factionTag = GetQuestFactionTag(qo),
				}
			end
		end
	end

	scanCache = out
	scanCacheAt = now
	return out
end

-- Scans QuestieDB directly for ALL Forever-eligible quests belonging to a zone
-- (ignoring completed flags, quest log, bags/bank, and player level) and walks
-- prerequisite chains back to their starting breadcrumbs for a fresh-start preview.
function QA.ScanZoneQuestsFresh(mapID, includeOptionalChains)
	if not mapID then return {} end
	local cacheKey = tostring(mapID) .. ":" .. tostring(includeOptionalChains and true or false)
	if freshZoneCache[cacheKey] then
		return freshZoneCache[cacheKey]
	end

	local out = {}
	local QuestieDB, ZoneDB, _, QuestieCorrections = GetQuestie()
	if not (QuestieDB and QuestieDB.QuestPointers and ZoneDB) then
		return out
	end

	local zIndex = GetZoneOrSortIndex(QuestieDB)
	if not zIndex then return out end

	local playerSide = QRP.PlayerSide()
	local optIds = QRP.Data and QRP.Data.OptionalQuestIds

	local function IsFreshEligible(qid, qo)
		if not qid or qid <= 0 then return false end
		if not IsForeverEligibleQuest(qid, QuestieDB, QuestieCorrections, true, true) then
			return false
		end
		if qo == nil then
			local ok, q = pcall(QuestieDB.GetQuest, qid)
			if ok and type(q) == "table" then qo = q end
		end
		if type(qo) ~= "table" or qo.isHidden then return false end
		local fTag = GetQuestFactionTag(qo)
		if fTag and fTag ~= playerSide then return false end
		if type(qo.requiredClasses) == "number" and qo.requiredClasses > 0 then return false end
		if not includeOptionalChains and optIds and optIds[qid] then return false end
		return true, qo
	end

	local zoneSet = {}
	for zos, list in pairs(zIndex) do
		if type(zos) == "number" and zos > 0 and AreaToMap(zos, ZoneDB) == mapID then
			for _, qid in ipairs(list) do
				if not zoneSet[qid] then
					local ok, qo = IsFreshEligible(qid, nil)
					if ok and qo then
						zoneSet[qid] = qo
					end
				end
			end
		end
	end

	local function PickFreshSinglePrereq(list)
		if type(list) ~= "table" then return nil end
		for _, sId in ipairs(list) do
			if IsFreshEligible(sId, nil) then
				return sId
			end
		end
		return nil
	end

	local rootIds = {}
	local rootPrereqs = {}
	local visited = {}
	local qoCache = {}

	local function GetFreshQO(qid)
		if zoneSet[qid] then return zoneSet[qid] end
		if qoCache[qid] ~= nil then return qoCache[qid] end
		local ok, q = pcall(QuestieDB.GetQuest, qid)
		local val = (ok and type(q) == "table") and q or false
		qoCache[qid] = val
		return val
	end

	local function WalkToRoot(qid, depth)
		if not qid or qid <= 0 or depth > 8 or visited[qid] then return end
		visited[qid] = true
		local ok, qo = IsFreshEligible(qid, GetFreshQO(qid) or nil)
		if not (ok and qo) then return end

		local eligiblePrereqs = {}
		local seenP = {}
		if type(qo.preQuestGroup) == "table" then
			for _, gId in ipairs(qo.preQuestGroup) do
				local aid = math.abs(gId)
				if not seenP[aid] and IsFreshEligible(aid, GetFreshQO(aid) or nil) then
					seenP[aid] = true
					eligiblePrereqs[#eligiblePrereqs + 1] = aid
				end
			end
		end
		if type(qo.preQuestSingle) == "table" then
			local picked = PickFreshSinglePrereq(qo.preQuestSingle)
			if picked and not seenP[picked] then
				seenP[picked] = true
				eligiblePrereqs[#eligiblePrereqs + 1] = picked
			end
		end

		if #eligiblePrereqs == 0 then
			rootIds[qid] = true
			return
		end

		local linkedByChain = false
		for _, pid in ipairs(eligiblePrereqs) do
			local pq = GetFreshQO(pid)
			if pq and pq.nextQuestInChain == qid then
				linkedByChain = true
			end
			WalkToRoot(pid, depth + 1)
		end

		-- Include branching zone follow-ups (like Stone Is Better than Cloth) that
		-- GetChainFollowUps won't auto-expand via nextQuestInChain.
		if zoneSet[qid] and not linkedByChain then
			rootIds[qid] = true
			rootPrereqs[qid] = eligiblePrereqs
		end
	end

	for qid in pairs(zoneSet) do
		WalkToRoot(qid, 0)
	end

	for qid in pairs(rootIds) do
		local qo = GetFreshQO(qid)
		if qo then
			local starterPts, starterName = ResolveEntityList(qo.Starts and qo.Starts.NPC, qo.Starts and qo.Starts.GameObject, QuestieDB, ZoneDB)
			if #starterPts > 0 then
				local starter = starterPts[1]
				local turnIn = LocateTurnIn(qid, qo, QuestieDB, ZoneDB, false)
				if turnIn then
					local isDungeon, isRaid = DetectInstanceTag(qid, nil, QuestieDB, qo)
					local objs = {}
					local vendorReady = false
					local totalWorkSecs = 25
					if type(qo.ObjectiveData) == "table" and #qo.ObjectiveData > 0 then
						local allVendor = true
						for idx, qObj in ipairs(qo.ObjectiveData) do
							local reqCount = InferRequiredCount(qo, qObj, QuestieDB)
							local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, qo, QuestieDB, ZoneDB)
							if aObj then
								if #aObj.spawns == 0 and #aObj.vendors == 0 then
									aObj.spawns = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos } }
								end
								objs[#objs + 1] = aObj
								totalWorkSecs = totalWorkSecs + (aObj.workSecs or 15)
								if aObj.kind ~= "vendor" then allVendor = false end
							end
						end
						if #objs > 0 and allVendor then vendorReady = true end
					end

					local zoneName = QRP.MapName(starter.map)
					out[#out + 1] = {
						questID = qid,
						title = qo.name or ("Quest #" .. tostring(qid)),
						level = qo.level or 0,
						header = zoneName,
						isAvailable = true,
						isComplete = false,
						vendorReady = vendorReady,
						isDungeon = isDungeon,
						isRaid = isRaid,
						starter = starter,
						starterName = starterName,
						objectives = objs,
						turnIn = turnIn,
						workSecs = totalWorkSecs,
						hasChain = (qo.nextQuestInChain and qo.nextQuestInChain > 0) and true or false,
						nextQuestInChain = qo.nextQuestInChain,
						zoneOrSort = qo.zoneOrSort,
						factionTag = GetQuestFactionTag(qo),
						prereqQuestIDs = rootPrereqs[qid],
					}
				end
			end
		end
	end

	table.sort(out, function(a, b)
		if a.header ~= b.header then return a.header < b.header end
		if a.level ~= b.level then return a.level < b.level end
		return a.title < b.title
	end)

	freshZoneCache[cacheKey] = out
	return out
end

-- Scans Questie's AvailableQuests (__availableQuests) for quests not yet in the player's quest log.
function QA.ScanAvailableQuests(force, includeInstances)
	if QRP.freshPreview and QRP.charDB and QRP.charDB.targetZone and not QRP.charDB.targetDungeon then
		return QA.ScanZoneQuestsFresh(QRP.charDB.targetZone, QRP.db ~= nil and QRP.db.includeOptionalChains == true)
	end
	local now = GetTime and GetTime() or 0
	if not includeInstances and not force and availCache and (now - availCacheAt) < AVAIL_CACHE_TTL then
		return availCache
	end

	local out = {}
	local QuestieDB, ZoneDB, AvailableQuests, QuestieCorrections = GetQuestie()
	if not (QuestieDB and AvailableQuests and type(AvailableQuests.__availableQuests) == "table") then
		return out
	end
	local excl
	if includeInstances == true then
		excl = false
	elseif QRP.charDB and QRP.charDB.targetDungeon then
		excl = false
	else
		excl = (QRP.db == nil) or (QRP.db.excludeInstances ~= false)
	end

	for qid, isAvail in pairs(AvailableQuests.__availableQuests) do
		if isAvail and type(qid) == "number" then
			local onQuest = C_QuestLog and C_QuestLog.IsOnQuest and QRP.SafeCall(C_QuestLog.IsOnQuest, qid)
			local completed = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, qid)
			if not onQuest and not completed and IsForeverEligibleQuest(qid, QuestieDB, QuestieCorrections, excl, false) then
				local ok, qo = pcall(QuestieDB.GetQuest, qid)
				if ok and type(qo) == "table" and not qo.isHidden then
					local starterPts, starterName = ResolveEntityList(qo.Starts and qo.Starts.NPC, qo.Starts and qo.Starts.GameObject, QuestieDB, ZoneDB)
					if #starterPts > 0 then
						local starter = starterPts[1]
						local turnIn = LocateTurnIn(qid, qo, QuestieDB, ZoneDB, false)
						if turnIn then
							local isDungeon, isRaid = DetectInstanceTag(qid, nil, QuestieDB, qo)
							local objs = {}
							local vendorReady = false
							local totalWorkSecs = 25 -- pickup + hand-in
							if type(qo.ObjectiveData) == "table" and #qo.ObjectiveData > 0 then
								local allVendor = true
								for idx, qObj in ipairs(qo.ObjectiveData) do
									local reqCount = InferRequiredCount(qo, qObj, QuestieDB)
									local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, qo, QuestieDB, ZoneDB)
									if aObj then
										if #aObj.spawns == 0 and #aObj.vendors == 0 then
											aObj.spawns = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos } }
										end
										objs[#objs + 1] = aObj
										totalWorkSecs = totalWorkSecs + (aObj.workSecs or 15)
										if aObj.kind ~= "vendor" then allVendor = false end
									end
								end
								if #objs > 0 and allVendor then vendorReady = true end
							end

							local zoneName = QRP.MapName(starter.map)
							out[#out + 1] = {
								questID = qid,
								title = qo.name or ("Quest #" .. tostring(qid)),
								level = qo.level or 0,
								header = zoneName,
								isAvailable = true,
								isComplete = false,
								vendorReady = vendorReady,
								isDungeon = isDungeon,
								isRaid = isRaid,
								starter = starter,
								starterName = starterName,
								objectives = objs,
								turnIn = turnIn,
								workSecs = totalWorkSecs,
								hasChain = (qo.nextQuestInChain and qo.nextQuestInChain > 0) and true or false,
								nextQuestInChain = qo.nextQuestInChain,
								zoneOrSort = qo.zoneOrSort,
								factionTag = GetQuestFactionTag(qo),
							}
						end
					end
				end
			end
		end
	end

	table.sort(out, function(a, b)
		if a.header ~= b.header then return a.header < b.header end
		if a.level ~= b.level then return a.level < b.level end
		return a.title < b.title
	end)

	if not includeInstances then
		availCache = out
		availCacheAt = now
	end
	return out
end

-- Returns up to maxDepth eligible follow-up quest descriptors in a chain starting after questID.
function QA.GetChainFollowUps(questID, maxDepth, excludeInstances)
	local QuestieDB, ZoneDB, _, QuestieCorrections = GetQuestie()
	if not QuestieDB then return {} end

	maxDepth = maxDepth or 3
	local chain = {}
	local seen = { [questID] = true }
	local curId = questID
	local playerLevel = (UnitLevel and UnitLevel("player")) or 60

	local prevFinisherNpcId = nil
	do
		local ok, curQ = pcall(QuestieDB.GetQuest, curId)
		if ok and curQ and curQ.Finisher and curQ.Finisher.NPC then
			prevFinisherNpcId = curQ.Finisher.NPC[1]
		end
	end

	for depth = 1, maxDepth do
		local ok, curQ = pcall(QuestieDB.GetQuest, curId)
		if not (ok and type(curQ) == "table" and type(curQ.nextQuestInChain) == "number" and curQ.nextQuestInChain > 0) then
			break
		end
		local nextId = curQ.nextQuestInChain
		if seen[nextId] then break end
		seen[nextId] = true

		-- Skip if already completed or already in quest log (ignored in Fresh Preview)
		if not QRP.freshPreview then
			if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, nextId) then
				break
			end
			if C_QuestLog and C_QuestLog.IsOnQuest and QRP.SafeCall(C_QuestLog.IsOnQuest, nextId) then
				break
			end
		end
		if not IsForeverEligibleQuest(nextId, QuestieDB, QuestieCorrections, excludeInstances, true) then
			break
		end

		local nok, nq = pcall(QuestieDB.GetQuest, nextId)
		if not (nok and type(nq) == "table") then break end

		-- Basic level & instance checks (ignored in Fresh Preview)
		if not QRP.freshPreview then
			if nq.requiredLevel and nq.requiredLevel > playerLevel then break end
			if nq.requiredMaxLevel and nq.requiredMaxLevel > 0 and playerLevel > nq.requiredMaxLevel then break end
		end
		local isDungeon, isRaid = DetectInstanceTag(nextId, nil, QuestieDB, nq)
		if excludeInstances and (isDungeon or isRaid) then break end

		-- Starter & Finisher
		local starterPts, starterName, starterNpcId = ResolveEntityList(nq.Starts and nq.Starts.NPC, nq.Starts and nq.Starts.GameObject, QuestieDB, ZoneDB)
		local sameStarterNPC = (prevFinisherNpcId and starterNpcId and prevFinisherNpcId == starterNpcId) or false
		local turnIn = LocateTurnIn(nextId, nq, QuestieDB, ZoneDB, false)
		if not turnIn then break end

		-- Build synthetic objectives from QuestieDB
		local objs = {}
		local workSecs = 15
		if type(nq.ObjectiveData) == "table" then
			for idx, qObj in ipairs(nq.ObjectiveData) do
				local reqCount = InferRequiredCount(nq, qObj, QuestieDB)
				local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, nq, QuestieDB, ZoneDB)
				if aObj then
					objs[#objs + 1] = aObj
					workSecs = workSecs + (aObj.workSecs or 15)
				end
			end
		end

		chain[#chain + 1] = {
			questID = nextId,
			title = nq.name or ("Quest #" .. tostring(nextId)),
			level = nq.level or 0,
			chainDepth = depth,
			parentQuestID = questID,
			sameStarterNPC = sameStarterNPC,
			starter = starterPts[1],
			starterName = starterName,
			objectives = objs,
			turnIn = turnIn,
			workSecs = workSecs,
			factionTag = GetQuestFactionTag(nq),
		}

		curId = nextId
		prevFinisherNpcId = (nq.Finisher and nq.Finisher.NPC and nq.Finisher.NPC[1]) or nil
	end

	return chain
end

-- Checks whether a quest's chain enters targetMapID via a follow-up quest's starter or turn-in.
-- When includeOptionalChains is false, excludes long/multi-zone chains (3+ zones or entering
-- after 2+ steps) such as Myzrael or Pearl Diving while keeping direct lead-ins like
-- Ironband Wants You! (Loch Modan -> Badlands).
function QA.ChainLeadsToZone(questID, targetMapID, maxDepth, excludeInstances, includeOptionalChains)
	if not (questID and targetMapID) then return false end
	local depthLimit = includeOptionalChains and (maxDepth or 6) or math.min(maxDepth or 5, 2)
	local followUps = QA.GetChainFollowUps(questID, depthLimit, excludeInstances)
	if #followUps == 0 then return false end

	local zones = {}
	local zoneCount = 0
	local function AddZone(z)
		if z and not zones[z] then
			zones[z] = true
			zoneCount = zoneCount + 1
		end
	end

	local entersTarget = false
	for _, cq in ipairs(followUps) do
		local sm = cq.starter and cq.starter.map
		local tm = cq.turnIn and cq.turnIn.map
		AddZone(sm)
		AddZone(tm)
		if sm == targetMapID or tm == targetMapID then
			entersTarget = true
		end
		if cq.objectives then
			for _, obj in ipairs(cq.objectives) do
				if obj.spawns and #obj.spawns > 0 then
					local objZones = {}
					local objZoneCount = 0
					local inTarget = false
					for _, sp in ipairs(obj.spawns) do
						if sp.map then
							if not objZones[sp.map] then
								objZones[sp.map] = true
								objZoneCount = objZoneCount + 1
							end
							if sp.map == targetMapID then inTarget = true end
						end
					end
					if inTarget and objZoneCount <= 2 then
						entersTarget = true
						AddZone(targetMapID)
					end
				end
			end
		end
	end

	if not entersTarget then return false end
	if not includeOptionalChains and zoneCount >= 3 then
		return false
	end
	return true
end

-- Checks whether a quest's chain (up to maxDepth follow-ups) leads into a dungeon
-- (matched by QuestieDB zoneOrSort areaId or dungeon name).
function QA.ChainLeadsToDungeon(questID, dungeonAreaId, dungeonNameLower, maxDepth)
	if not (questID and dungeonAreaId) then return false end
	local QuestieDB, _, _, QuestieCorrections = GetQuestie()
	if not QuestieDB then return false end

	local curId = questID
	local seen = { [questID] = true }
	for _ = 1, (maxDepth or 6) do
		local ok, curQ = pcall(QuestieDB.GetQuest, curId)
		if not (ok and type(curQ) == "table" and type(curQ.nextQuestInChain) == "number" and curQ.nextQuestInChain > 0) then
			break
		end
		local nextId = curQ.nextQuestInChain
		if seen[nextId] then break end
		seen[nextId] = true
		if QuestieCorrections and type(QuestieCorrections.hiddenQuests) == "table" and QuestieCorrections.hiddenQuests[nextId] then
			break
		end
		local nok, nq = pcall(QuestieDB.GetQuest, nextId)
		if not (nok and type(nq) == "table") then break end
		if nq.zoneOrSort == dungeonAreaId then return true end
		if dungeonNameLower and type(nq.name) == "string" and nq.name:lower():find(dungeonNameLower, 1, true) then
			return true
		end
		curId = nextId
	end
	return false
end

-- Checks if an item is a Quest item (classID 12) or soulbound (cannot be bought on AH).
local function IsNonTradeableItem(itemID)
	if not itemID then return true end
	if C_Item and C_Item.GetItemInfoInstant then
		local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, itemID)
		if ok and classID == 12 then return true end -- Enum.ItemClass.Questitem
	end
	if C_Item and C_Item.GetItemInfo then
		local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(C_Item.GetItemInfo, itemID)
		if ok and (bindType == 1 or bindType == 4) then -- BoP or Quest bind
			return true
		end
	elseif GetItemInfo then
		local ok, _, _, _, _, _, itemType, _, _, _, _, _, _, _, bindType = pcall(GetItemInfo, itemID)
		if ok then
			if itemType == "Quest" then return true end
			if bindType == 1 or bindType == 4 then return true end
		end
	end
	return false
end

local function IsTradeGoodItem(itemID)
	if not itemID then return false end
	if C_Item and C_Item.GetItemInfoInstant then
		local ok, _, _, _, _, _, classID = pcall(C_Item.GetItemInfoInstant, itemID)
		if ok and classID == 7 then return true end -- Enum.ItemClass.Tradegoods
	end
	return false
end

-- Collects non-farmable, non-vendor, non-soulbound items required by the selected
-- quests AND their follow-up chains (e.g., Frost Oil for Coolant Heads Prevail,
-- Gyrochronatom for Gyro... What?). Items that drop from monsters/objects in any
-- active zone (like Buzzard Wings in Badlands) are excluded because you farm them there.
-- Returns: craftItems, ahItems, prepItemSet
function QA.CollectTownPrepItems(selectedQuests, activeZones, excludeInstances)
	local craftItems = {}
	local ahItems = {}
	local bankItems = {}
	local prepItemSet = {}
	if not selectedQuests or #selectedQuests == 0 then
		return craftItems, ahItems, prepItemSet, bankItems
	end

	local agg = {} -- [itemID] = { itemID, itemName, required, questSet, questOrder }
	local seenQuests = {}

	local QuestieDB, ZoneDB, _, QuestieCorrections = GetQuestie()
	local prereqChildrenIndex = nil
	local function GetPrereqChildren(pid)
		if not prereqChildrenIndex then
			prereqChildrenIndex = {}
			if QuestieDB and QuestieDB.QuestPointers and QuestieDB.QueryQuestSingle then
				for qid in pairs(QuestieDB.QuestPointers) do
					local ok1, pqs = pcall(QuestieDB.QueryQuestSingle, qid, "preQuestSingle")
					if ok1 and type(pqs) == "table" then
						for _, preId in ipairs(pqs) do
							if type(preId) == "number" and preId > 0 then
								prereqChildrenIndex[preId] = prereqChildrenIndex[preId] or {}
								prereqChildrenIndex[preId][qid] = true
							end
						end
					end
					local ok2, pqg = pcall(QuestieDB.QueryQuestSingle, qid, "preQuestGroup")
					if ok2 and type(pqg) == "table" then
						for _, preId in ipairs(pqg) do
							if type(preId) == "number" and preId > 0 then
								prereqChildrenIndex[preId] = prereqChildrenIndex[preId] or {}
								prereqChildrenIndex[preId][qid] = true
							end
						end
					end
					local ok3, nxt = pcall(QuestieDB.QueryQuestSingle, qid, "nextQuestInChain")
					if ok3 and type(nxt) == "number" and nxt > 0 then
						prereqChildrenIndex[qid] = prereqChildrenIndex[qid] or {}
						prereqChildrenIndex[qid][nxt] = true
					end
				end
			end
		end
		return prereqChildrenIndex[pid]
	end

	local function ConsiderObjective(obj, questTitle)
		if not (obj and obj.itemID) then return end
		local itemID = obj.itemID
		local itemName = obj.itemName or QRP.ItemName(itemID)
		if (not itemName or itemName == "") and QuestieDB and QuestieDB.GetItem then
			local iok, item = pcall(QuestieDB.GetItem, QuestieDB, itemID)
			if iok and type(item) == "table" and type(item.name) == "string" and item.name ~= "" then
				itemName = item.name
			end
		end
		if IsNonTradeableItem(itemID) then return end

		local lowerName = itemName and itemName:lower() or ""
		local knownCraftable = QRP.Data and QRP.Data.CraftableItemProfessions and (QRP.Data.CraftableItemProfessions[lowerName] ~= nil)
		local canCraft = QA.CanCraftItem(itemID, itemName)

		-- For non-craftable vendor items (e.g. infinite-supply vendor goods), keep the vendor step.
		-- Craftable items like Gyrochronatom/Frost Oil/Bronze Tube ALWAYS go to town prep (Craft or AH)
		-- because vendors often have limited supply and shouldn't cause a mid-zone flight back.
		if obj.kind == "vendor" and not knownCraftable and not canCraft then
			return
		end

		-- Exclude items that are farmable in any active/target zone (e.g., Buzzard Wings in Badlands).
		if obj.dropZones and activeZones then
			for zMap in pairs(obj.dropZones) do
				if activeZones[zMap] then
					return
				end
			end
		end

		-- Include if explicitly known as a crafted/trade-good item, is a Trade Good (classID 7),
		-- OR if it has no mob/object drop source at all.
		if not knownCraftable and not canCraft and not IsTradeGoodItem(itemID) and obj.hasMonsterOrObjectSource then
			return
		end

		local entry = agg[itemID]
		if not entry then
			entry = {
				itemID = itemID,
				itemName = itemName,
				required = 0,
				questSet = {},
				questOrder = {},
			}
			agg[itemID] = entry
		end
		entry.required = entry.required + (obj.rem or 1)
		if questTitle and not entry.questSet[questTitle] then
			entry.questSet[questTitle] = true
			entry.questOrder[#entry.questOrder + 1] = questTitle
		end
	end

	local function ProcessQuest(q)
		if not (q and q.questID) or seenQuests[q.questID] then return end
		seenQuests[q.questID] = true
		if not q.isComplete and q.objectives then
			for _, obj in ipairs(q.objectives) do
				ConsiderObjective(obj, q.title)
			end
		end
		-- Look ahead in the chain (including branching follow-ups like Stone Is Better than Cloth
		-- for Patterned Bronze Bracers) so all follow-up items are included before leaving town.
		local followUps = QA.GetChainFollowUps(q.questID, 5, excludeInstances)
		local bfsQueue = { { id = q.questID, depth = 0 } }
		for _, cq in ipairs(followUps) do
			if not seenQuests[cq.questID] then
				seenQuests[cq.questID] = true
				bfsQueue[#bfsQueue + 1] = { id = cq.questID, depth = cq.chainDepth or 1 }
				if cq.objectives then
					for _, obj in ipairs(cq.objectives) do
						ConsiderObjective(obj, cq.title)
					end
				end
			end
		end

		if QuestieDB then
			local playerLevel = (UnitLevel and UnitLevel("player")) or 60
			local head = 1
			while head <= #bfsQueue do
				local node = bfsQueue[head]
				head = head + 1
				if node.depth < 5 then
					local children = GetPrereqChildren(node.id)
					if children then
						for childId in pairs(children) do
							if not seenQuests[childId] then
								seenQuests[childId] = true
								local completed = (not QRP.freshPreview) and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, childId)
								if not completed and IsForeverEligibleQuest(childId, QuestieDB, QuestieCorrections, excludeInstances, true) then
									local nok, nq = pcall(QuestieDB.GetQuest, childId)
									if nok and type(nq) == "table" and not nq.isHidden then
										local lvlOk = QRP.freshPreview or ((not nq.requiredLevel or nq.requiredLevel <= playerLevel)
											and (not nq.requiredMaxLevel or nq.requiredMaxLevel <= 0 or playerLevel <= nq.requiredMaxLevel))
										local isDungeon, isRaid = DetectInstanceTag(childId, nil, QuestieDB)
										if lvlOk and not (excludeInstances and (isDungeon or isRaid)) then
											bfsQueue[#bfsQueue + 1] = { id = childId, depth = node.depth + 1 }
											if type(nq.ObjectiveData) == "table" then
												for idx, qObj in ipairs(nq.ObjectiveData) do
													local reqCount = InferRequiredCount(nq, qObj, QuestieDB)
													local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, nq, QuestieDB, ZoneDB)
													if aObj then
														ConsiderObjective(aObj, nq.name or ("Quest #" .. tostring(childId)))
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	for _, q in ipairs(selectedQuests) do
		ProcessQuest(q)
	end

	for itemID, entry in pairs(agg) do
		local inBags = QRP.BagCount(itemID)
		local totalHave = QRP.TotalItemCount and QRP.TotalItemCount(itemID) or inBags
		if inBags < entry.required then
			if totalHave >= entry.required then
				prepItemSet[itemID] = true
				bankItems[#bankItems + 1] = {
					itemID = itemID,
					itemName = entry.itemName,
					required = entry.required,
					have = inBags,
					needed = entry.required - inBags,
					quests = entry.questOrder,
				}
			else
				local canCraft, prof = QA.CanCraftItem(itemID, entry.itemName)
				local rec = {
					itemID = itemID,
					itemName = entry.itemName,
					required = entry.required,
					have = totalHave,
					needed = entry.required - totalHave,
					profession = prof,
					quests = entry.questOrder,
				}
				prepItemSet[itemID] = true
				if canCraft then
					craftItems[#craftItems + 1] = rec
				else
					ahItems[#ahItems + 1] = rec
				end
			end
		end
	end

	table.sort(craftItems, function(a, b) return (a.itemName or "") < (b.itemName or "") end)
	table.sort(ahItems, function(a, b) return (a.itemName or "") < (b.itemName or "") end)
	table.sort(bankItems, function(a, b) return (a.itemName or "") < (b.itemName or "") end)
	return craftItems, ahItems, prepItemSet, bankItems
end

-- Helper: checks if a quest is already completed or in the provided inLogSet.
local function IsQuestDoneOrInLog(qid, inLogSet)
	if not qid or qid <= 0 then return true end
	if inLogSet and inLogSet[qid] then return true end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, qid) then
		return true
	end
	if C_QuestLog and C_QuestLog.IsOnQuest and QRP.SafeCall(C_QuestLog.IsOnQuest, qid) then
		return true
	end
	return false
end

-- Scans QuestieDB directly for ALL Forever-eligible quests belonging to a dungeon
-- (regardless of whether Questie has dungeon icons hidden on the map), PLUS any
-- uncompleted prerequisite quests leading up to them (e.g. Screecher Spirits before
-- The Prophecy of Mosh'aru).
-- Returns: preQuests (in-log or available quests to complete before entering),
--          dungeonPickups (available dungeon quests to pick up, NOT already in log).
function QA.ScanDungeonQuests(dungeon, silent)
	local preQuests = {}
	local dungeonPickups = {}
	if not (dungeon and dungeon.areaId) then
		return preQuests, dungeonPickups
	end

	local cacheKey = (QRP.freshPreview and "fresh:" or "") .. tostring(dungeon.key or dungeon.areaId)
	local now = GetTime and GetTime() or 0
	local cached = dungeonScanCache[cacheKey]
	if cached and (now - cached.at) < DUNGEON_CACHE_TTL then
		return cached.preQuests, cached.dungeonPickups
	end

	local QuestieDB, ZoneDB, _, QuestieCorrections = GetQuestie()
	if not (QuestieDB and QuestieDB.QuestPointers) then
		return preQuests, dungeonPickups
	end

	local areaId = dungeon.areaId
	local nameLower = dungeon.name and dungeon.name:lower() or nil
	local playerLevel = (UnitLevel and UnitLevel("player")) or 60

	-- Build exact in-log set from ScanQuestLog(true) so nothing in the player's log
	-- can ever be emitted as a pickup step.
	local logQuests = QA.ScanQuestLog(true)
	local inLogSet = {}
	local logById = {}
	local targetAreaIds = { [areaId] = true }
	if type(dungeon.areaIds) == "table" then
		for _, id in ipairs(dungeon.areaIds) do
			targetAreaIds[id] = true
		end
	end
	local otherDungeonAreaIds = {}
	if QRP.Data and QRP.Data.Dungeons then
		for _, d in ipairs(QRP.Data.Dungeons) do
			if not targetAreaIds[d.areaId] then otherDungeonAreaIds[d.areaId] = true end
			if type(d.areaIds) == "table" then
				for _, id in ipairs(d.areaIds) do
					if not targetAreaIds[id] then otherDungeonAreaIds[id] = true end
				end
			end
		end
	end
	local wingBase = nameLower and nameLower:match("^([^:]+)") or nameLower
	for _, q in ipairs(logQuests) do
		inLogSet[q.questID] = true
		logById[q.questID] = q
		-- If a quest already in the player's quest log has a header matching this dungeon
		-- (e.g. "Zul'Farrak"), include its QuestieDB zoneOrSort in case Forever uses a different ID.
		if wingBase and q.header and q.header:lower():find(wingBase, 1, true) and q.zoneOrSort then
			targetAreaIds[q.zoneOrSort] = true
		end
	end

	-- Wing filter helper for multi-wing dungeons (Dire Maul E/W/N, Stratholme Live/Undead).
	local function MatchesWing(qo)
		if not (dungeon.wingKeywords or dungeon.excludeKeywords) then return true end
		local qName = (qo and type(qo.name) == "string") and qo.name:lower() or ""
		local objText = ""
		if qo and type(qo.ObjectiveData) == "table" then
			for _, o in ipairs(qo.ObjectiveData) do
				if o.Text then objText = objText .. " " .. o.Text:lower() end
			end
		end
		local hay = qName .. " " .. objText
		if dungeon.wingKeywords then
			for _, kw in ipairs(dungeon.wingKeywords) do
				if hay:find(kw, 1, true) then return true end
			end
		end
		if dungeon.excludeKeywords then
			for _, kw in ipairs(dungeon.excludeKeywords) do
				if hay:find(kw, 1, true) then return false end
			end
		end
		return true
	end

	local function IsOptionalLongPreQuest(qid, qo)
		if QRP.Data and QRP.Data.OptionalPreQuestIds and QRP.Data.OptionalPreQuestIds[qid] then
			return true
		end
		if QRP.Data and QRP.Data.OptionalPreQuestKeywords and qo and type(qo.name) == "string" then
			local lower = qo.name:lower()
			for _, kw in ipairs(QRP.Data.OptionalPreQuestKeywords) do
				if lower:find(kw, 1, true) then
					return true
				end
			end
		end
		return false
	end

	local insideDungeonPrereq = {}

	local function BuildAvailableDescriptor(qid, qo, isPreQuest, isDoneByPlayer, isOptionalLong, prereqIDs)
		local fTag = GetQuestFactionTag(qo)
		local isOtherFaction = (fTag ~= nil and fTag ~= QRP.PlayerSide())
		local starterPts, starterName = ResolveEntityList(qo.Starts and qo.Starts.NPC, qo.Starts and qo.Starts.GameObject, QuestieDB, ZoneDB, isOtherFaction)
		local turnIn = LocateTurnIn(qid, qo, QuestieDB, ZoneDB, false)
		if #starterPts == 0 and qo.Starts and type(qo.Starts.Item) == "table" and qo.Starts.Item[1] then
			local itemId = qo.Starts.Item[1]
			local iok, item = false, nil
			if QuestieDB.GetItem then
				iok, item = pcall(QuestieDB.GetItem, QuestieDB, itemId)
			end
			local iPts, iName = {}, nil
			if iok and type(item) == "table" then
				iPts, iName = ResolveEntityList(item.npcDrops, item.objectDrops, QuestieDB, ZoneDB, isOtherFaction)
			end
			if #iPts > 0 then
				starterPts = iPts
				starterName = string.format("%s (%s)", (item and item.name) or "Item", iName or "Drop")
			else
				-- Item drops inside the dungeon (no outdoor spawn).
				if isPreQuest and not isDoneByPlayer and not inLogSet[qid] then
					insideDungeonPrereq[qid] = true
					return nil
				end
				local dropNpcName = nil
				if iok and type(item) == "table" and type(item.npcDrops) == "table" and item.npcDrops[1] and QuestieDB.GetNPC then
					local nok, dnpc = pcall(QuestieDB.GetNPC, QuestieDB, item.npcDrops[1])
					if nok and type(dnpc) == "table" and dnpc.name then dropNpcName = dnpc.name end
				end
				local itemName = (iok and type(item) == "table" and item.name) or "Item"
				starterName = string.format("Dungeon drop: %s%s", itemName, dropNpcName and (" (" .. dropNpcName .. ")") or "")
				if turnIn then
					starterPts = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos, npcName = starterName } }
				end
			end
		end
		if #starterPts == 0 and isOtherFaction then
			-- Still show opposite-faction dungeon quests even if starter has no outdoor spawn
			local npcId = qo.Starts and qo.Starts.NPC and qo.Starts.NPC[1]
			if npcId and QuestieDB.GetNPC then
				local nok, npc = pcall(QuestieDB.GetNPC, QuestieDB, npcId)
				if nok and type(npc) == "table" and npc.name then starterName = npc.name end
			end
			starterPts = { { map = nil, x = nil, y = nil, pos = nil, npcName = starterName } }
		end
		if #starterPts == 0 then return nil end
		local starter = starterPts[1]
		-- Pre-quests need a turnIn to route completion; dungeon pickups, optional long chains,
		-- other-faction reference entries, and completed reference entries only need a starter.
		local pickupOnly = (not isPreQuest) or isDoneByPlayer or isOptionalLong or isOtherFaction
		if not pickupOnly and not turnIn then return nil end
		if not turnIn then
			turnIn = { map = starter.map, x = starter.x, y = starter.y, pos = starter.pos, zoneName = starter.map and QRP.MapName(starter.map) or "Other Faction" }
		end

		local objs = {}
		local vendorReady = false
		local totalWorkSecs = pickupOnly and ((isDoneByPlayer or isOptionalLong or isOtherFaction) and 0 or 10) or 25
		if not pickupOnly and type(qo.ObjectiveData) == "table" and #qo.ObjectiveData > 0 then
			local allVendor = true
			for idx, qObj in ipairs(qo.ObjectiveData) do
				local reqCount = InferRequiredCount(qo, qObj, QuestieDB)
				local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, qo, QuestieDB, ZoneDB)
				if aObj then
					if #aObj.spawns == 0 and #aObj.vendors == 0 then
						aObj.spawns = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos } }
					end
					objs[#objs + 1] = aObj
					totalWorkSecs = totalWorkSecs + (aObj.workSecs or 15)
					if aObj.kind ~= "vendor" then allVendor = false end
				end
			end
			if #objs > 0 and allVendor then vendorReady = true end
		end

		local isDungeon, isRaid = DetectInstanceTag(qid, nil, QuestieDB)
		return {
			questID = qid,
			title = qo.name or ("Quest #" .. tostring(qid)),
			level = qo.level or 0,
			header = starter.map and QRP.MapName(starter.map) or (fTag or "Dungeon"),
			isAvailable = true,
			isComplete = false,
			isCompletedByPlayer = isDoneByPlayer and true or false,
			isOptionalLong = isOptionalLong and true or false,
			isOtherFaction = isOtherFaction and true or false,
			isDungeonPickup = pickupOnly and true or false,
			isPreQuest = isPreQuest,
			prereqQuestIDs = prereqIDs,
			vendorReady = vendorReady,
			isDungeon = isDungeon,
			isRaid = isRaid,
			starter = starter,
			starterName = starterName,
			objectives = objs,
			turnIn = turnIn,
			workSecs = totalWorkSecs,
			hasChain = false, -- Don't auto-expand post-dungeon world chains
			zoneOrSort = qo.zoneOrSort,
			factionTag = GetQuestFactionTag(qo),
		}
	end

	local seenPre = {}
	local seenPickups = {}
	local playerSide = QRP.PlayerSide()

	-- Helper: picks the best prerequisite quest from a preQuestSingle list:
	-- 1) An already-completed or in-log alternative (so we don't re-send you down another branch).
	-- 2) The first Forever-eligible alternative matching the player's faction.
	-- 3) Any Forever-eligible alternative (for opposite-faction preview).
	local function PickSinglePrereq(list)
		if type(list) ~= "table" or #list == 0 then return nil end
		if not QRP.freshPreview then
			for _, sId in ipairs(list) do
				if inLogSet[sId] then return sId end
				if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, sId) then
					return sId
				end
			end
		end
		local fallback = nil
		for _, sId in ipairs(list) do
			if IsForeverEligibleQuest(sId, QuestieDB, QuestieCorrections, false, true) then
				local ok, pq = pcall(QuestieDB.GetQuest, sId)
				if ok and type(pq) == "table" and not pq.isHidden then
					local fTag = GetQuestFactionTag(pq)
					if fTag == nil or fTag == playerSide then
						return sId
					elseif not fallback then
						fallback = sId
					end
				end
			end
		end
		return fallback
	end

	local function QueuePreQuestChain(preId, depth)
		if not preId or preId <= 0 or depth > 12 or seenPre[preId] then return end
		seenPre[preId] = true

		local preDone = (not QRP.freshPreview) and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, preId) or false

		local ok, pq = pcall(QuestieDB.GetQuest, preId)
		if not (ok and type(pq) == "table" and not pq.isHidden) then return end
		-- Never pull in quests that belong to a DIFFERENT dungeon (e.g. Scholomance inside Stratholme)
		if pq.zoneOrSort and otherDungeonAreaIds[pq.zoneOrSort] then return end
		if not IsForeverEligibleQuest(preId, QuestieDB, QuestieCorrections, false, true) then return end
		local minLvl = pq.requiredLevel or 1
		local belowLevel = (not QRP.freshPreview) and (playerLevel < minLvl)

		-- If a prerequisite is itself an uncompleted quest inside THIS dungeon (e.g. Twilight Mementos
		-- before Lingering Essence), don't emit it as a pre-dungeon task and mark it as an
		-- inside-dungeon blocker so follow-ups aren't routed before entering the dungeon.
		if not preDone and pq.zoneOrSort and targetAreaIds[pq.zoneOrSort] then
			local isDungQ = DetectInstanceTag(preId, nil, QuestieDB)
			if isDungQ then
				insideDungeonPrereq[preId] = true
				return
			end
		end

		-- Walk earlier prerequisites first and record them so the route enforces turn-in order
		-- (e.g. Witherbark Cages must be turned in before picking up The Altar of Zul).
		local prereqIDs = {}
		if type(pq.preQuestGroup) == "table" then
			for _, gId in ipairs(pq.preQuestGroup) do
				local aid = math.abs(gId)
				QueuePreQuestChain(aid, depth + 1)
				prereqIDs[#prereqIDs + 1] = aid
			end
		end
		if type(pq.preQuestSingle) == "table" then
			local picked = PickSinglePrereq(pq.preQuestSingle)
			if picked then
				QueuePreQuestChain(picked, depth + 1)
				prereqIDs[#prereqIDs + 1] = picked
			end
		end

		for _, pid in ipairs(prereqIDs) do
			if insideDungeonPrereq[pid] then
				insideDungeonPrereq[preId] = true
				return
			end
		end

		local optLong = IsOptionalLongPreQuest(preId, pq)
		if inLogSet[preId] then
			local lq = logById[preId]
			if lq then
				lq.hasChain = false
				lq.isPreQuest = true
				lq.isOptionalLong = optLong
				lq.prereqQuestIDs = (#prereqIDs > 0) and prereqIDs or nil
				preQuests[#preQuests + 1] = lq
			end
		else
			local desc = BuildAvailableDescriptor(preId, pq, true, preDone, optLong, (#prereqIDs > 0) and prereqIDs or nil)
			if desc then
				if belowLevel then
					desc.title = string.format("[Lv %d+] %s", minLvl, desc.title)
				end
				preQuests[#preQuests + 1] = desc
			end
		end
	end

	-- Look up only quests matching this dungeon's zoneOrSort areaId(s) via the cached index,
	-- plus any explicit dungeon.questIds (for dungeons whose Forever zoneOrSort differs).
	local zIndex = GetZoneOrSortIndex(QuestieDB)
	local candidateIds = {}
	local seenCand = {}
	if zIndex then
		for id in pairs(targetAreaIds) do
			local list = zIndex[id]
			if list then
				for _, qid in ipairs(list) do
					if not seenCand[qid] then
						seenCand[qid] = true
						candidateIds[#candidateIds + 1] = qid
					end
				end
			end
		end
	end
	if type(dungeon.questIds) == "table" then
		for _, qid in ipairs(dungeon.questIds) do
			if not seenCand[qid] then
				seenCand[qid] = true
				candidateIds[#candidateIds + 1] = qid
			end
		end
	end

	local statZone, statDone, statElig, statLvl, statStarter = #candidateIds, 0, 0, 0, 0
	for _, qid in ipairs(candidateIds) do
		local completed = (not QRP.freshPreview) and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, qid) or false
		if completed then statDone = statDone + 1 end
		if IsForeverEligibleQuest(qid, QuestieDB, QuestieCorrections, false, true)
			and not (dungeon.excludeQuestIds and dungeon.excludeQuestIds[qid]) then
			statElig = statElig + 1
			local ok, qo = pcall(QuestieDB.GetQuest, qid)
			if ok and type(qo) == "table" and not qo.isHidden and MatchesWing(qo) then
				local minLvl = qo.requiredLevel or 1
				local maxLvl = qo.requiredMaxLevel or 0
				local levelOk = QRP.freshPreview or (maxLvl <= 0 or playerLevel <= maxLvl)
				local tooLow = (not QRP.freshPreview) and (playerLevel < minLvl)
				if levelOk then
					statLvl = statLvl + 1
					-- Queue prerequisite quests leading up to this dungeon quest (completed ones show grayed out)
					local dPrereqs = {}
					if type(qo.preQuestGroup) == "table" then
						for _, gId in ipairs(qo.preQuestGroup) do
							local aid = math.abs(gId)
							QueuePreQuestChain(aid, 1)
							dPrereqs[#dPrereqs + 1] = aid
						end
					end
					if type(qo.preQuestSingle) == "table" then
						local picked = PickSinglePrereq(qo.preQuestSingle)
						if picked then
							QueuePreQuestChain(picked, 1)
							dPrereqs[#dPrereqs + 1] = picked
						end
					end

					-- Queue pickup step (if already in quest log, don't emit pickup; if already completed, show grayed out!)
					local blockedByDungeonDrop = false
					for _, pid in ipairs(dPrereqs) do
						if insideDungeonPrereq[pid] then
							blockedByDungeonDrop = true
							break
						end
					end
					if not blockedByDungeonDrop and not inLogSet[qid] and not seenPickups[qid] then
						local desc = BuildAvailableDescriptor(qid, qo, false, completed, false, (#dPrereqs > 0) and dPrereqs or nil)
						if desc then
							if tooLow then
								desc.title = string.format("[Lv %d+] %s", minLvl, desc.title)
							end
							statStarter = statStarter + 1
							seenPickups[qid] = true
							dungeonPickups[#dungeonPickups + 1] = desc
						end
					end
				end
			end
		end
	end

	-- Also check any quest currently in the player's quest log whose header matches this dungeon name
	-- and queue its pre-quests if missing.
	if nameLower then
		for _, lq in ipairs(logQuests) do
			if not lq.isRaid and lq.header and lq.header:lower():find(nameLower, 1, true) then
				local ok, qo = pcall(QuestieDB.GetQuest, lq.questID)
				if ok and type(qo) == "table" and type(qo.preQuestSingle) == "table" then
					for _, sId in ipairs(qo.preQuestSingle) do
						if IsForeverEligibleQuest(sId, QuestieDB, QuestieCorrections, false, true) then
							QueuePreQuestChain(sId, 1)
							break
						end
					end
				end
			end
		end
	end

	dungeonScanCache[cacheKey] = {
		at = now,
		preQuests = preQuests,
		dungeonPickups = dungeonPickups,
	}
	return preQuests, dungeonPickups
end

function QA.DiagnoseDungeon(dungeon)
	local QuestieDB, ZoneDB, _, QuestieCorrections = GetQuestie()
	if not QuestieDB then
		QRP.Print("Diag: QuestieDB not found")
		return
	end
	local qCount = 0
	if QuestieDB.QuestPointers then
		for _ in pairs(QuestieDB.QuestPointers) do qCount = qCount + 1 end
	end
	local zIndex = GetZoneOrSortIndex(QuestieDB)
	local cand = (zIndex and dungeon and zIndex[dungeon.areaId]) or {}
	QRP.Print("Diag: %s (areaId=%s) | QuestPointers=%d | zIndex[areaId]=%d",
		tostring(dungeon and dungeon.name), tostring(dungeon and dungeon.areaId), qCount, #cand)

	local pt2548 = QRP.Travel and QRP.Travel.Point and QRP.Travel.Point(2548, 50, 50)
	QRP.Print("Diag: Travel.Point(2548, 50, 50) = %s", pt2548 and "OK" or "NIL")

	local testIds = (#cand > 0) and cand or { 94968, 94982 }
	for i = 1, math.min(4, #testIds) do
		local qid = testIds[i]
		local ok, qo = pcall(QuestieDB.GetQuest, qid)
		local elig = IsForeverEligibleQuest(qid, QuestieDB, QuestieCorrections, false, true)
		local zos = ok and type(qo) == "table" and qo.zoneOrSort or "nil"
		local npcId = ok and type(qo) == "table" and qo.Starts and qo.Starts.NPC and qo.Starts.NPC[1] or nil
		local sPts, sName = nil, nil
		if ok and type(qo) == "table" then
			sPts, sName = ResolveEntityList(qo.Starts and qo.Starts.NPC, qo.Starts and qo.Starts.GameObject, QuestieDB, ZoneDB, true)
		end
		QRP.Print("  Q %d: ok=%s zos=%s elig=%s npc=%s pts=%d (%s)",
			qid, tostring(ok), tostring(zos), tostring(elig), tostring(npcId), sPts and #sPts or 0, tostring(sName))
	end
end

-- Lazily builds a [i] = { id, name, lower } index of non-hidden, non-blacklisted
-- QuestieDB quests so typing in the search bar is fast.
local function GetQuestNameIndex(QuestieDB, QuestieCorrections)
	if questNameIndex and #questNameIndex > 0 then return questNameIndex end
	if not (QuestieDB and QuestieDB.QuestPointers) then return nil end
	local idx = {}
	for qid in pairs(QuestieDB.QuestPointers) do
		if type(qid) == "number" then
			local hidden = QuestieCorrections and type(QuestieCorrections.hiddenQuests) == "table" and QuestieCorrections.hiddenQuests[qid]
			local blacklisted = type(QuestieDB.autoBlacklist) == "table" and QuestieDB.autoBlacklist[qid]
			if not hidden and not blacklisted then
				local qName = nil
				if QuestieDB.QueryQuestSingle then
					local nok, n = pcall(QuestieDB.QueryQuestSingle, qid, "name")
					if nok and type(n) == "string" and n ~= "" then qName = n end
				end
				if not qName and QuestieDB.GetQuest then
					local qok, qt = pcall(QuestieDB.GetQuest, qid)
					if qok and type(qt) == "table" and type(qt.name) == "string" and qt.name ~= "" then
						qName = qt.name
					end
				end
				if qName then
					idx[#idx + 1] = { id = qid, name = qName, lower = qName:lower() }
				end
			end
		end
	end
	if #idx > 0 then
		questNameIndex = idx
	end
	return idx
end

-- Builds a full quest descriptor (pickup + objectives + turn-in) for any QuestieDB questID
-- so a player can manually add a quest that is not in their quest log.
function QA.BuildQuestByID(qid)
	if type(qid) ~= "number" then return nil end
	local cached = manualQuestCache[qid]
	if cached ~= nil then
		return (cached ~= false) and cached or nil
	end

	local QuestieDB, ZoneDB = GetQuestie()
	if not (QuestieDB and QuestieDB.GetQuest) then return nil end
	local ok, qo = pcall(QuestieDB.GetQuest, qid)
	if not (ok and type(qo) == "table") then
		manualQuestCache[qid] = false
		return nil
	end

	local starterPts, starterName = ResolveEntityList(qo.Starts and qo.Starts.NPC, qo.Starts and qo.Starts.GameObject, QuestieDB, ZoneDB)
	if #starterPts == 0 and qo.Starts and type(qo.Starts.Item) == "table" and qo.Starts.Item[1] then
		local itemId = qo.Starts.Item[1]
		local iok, item = false, nil
		if QuestieDB.GetItem then
			iok, item = pcall(QuestieDB.GetItem, QuestieDB, itemId)
		end
		if iok and type(item) == "table" then
			local iPts, iName = ResolveEntityList(item.npcDrops, item.objectDrops, QuestieDB, ZoneDB)
			if #iPts > 0 then
				starterPts = iPts
				starterName = string.format("%s (%s)", item.name or "Item", iName or "Drop")
			end
		end
	end

	local starter = starterPts[1]
	local turnIn = LocateTurnIn(qid, qo, QuestieDB, ZoneDB, false)
	if not turnIn and starter and starter.pos then
		turnIn = {
			map = starter.map,
			x = starter.x,
			y = starter.y,
			pos = starter.pos,
			zoneName = QRP.MapName(starter.map),
			npcName = starterName,
		}
	end
	if not (turnIn and turnIn.pos) then
		manualQuestCache[qid] = false
		return nil
	end

	local isDungeon, isRaid = DetectInstanceTag(qid, nil, QuestieDB, qo)
	local objs = {}
	local vendorReady = false
	local totalWorkSecs = 25 -- pickup + hand-in
	if type(qo.ObjectiveData) == "table" and #qo.ObjectiveData > 0 then
		local allVendor = true
		for idx, qObj in ipairs(qo.ObjectiveData) do
			local reqCount = InferRequiredCount(qo, qObj, QuestieDB)
			local aObj = AnalyzeObjective(idx, { numRequired = reqCount, numFulfilled = 0, finished = false, text = qObj.Text or "" }, qo, QuestieDB, ZoneDB)
			if aObj then
				if #aObj.spawns == 0 and #aObj.vendors == 0 then
					aObj.spawns = { { map = turnIn.map, x = turnIn.x, y = turnIn.y, pos = turnIn.pos } }
				end
				objs[#objs + 1] = aObj
				totalWorkSecs = totalWorkSecs + (aObj.workSecs or 15)
				if aObj.kind ~= "vendor" then allVendor = false end
			end
		end
		if #objs > 0 and allVendor then vendorReady = true end
	end

	local zoneName = (starter and starter.map and QRP.MapName(starter.map))
		or (turnIn.map and QRP.MapName(turnIn.map))
		or "Quest Database"

	local desc = {
		questID = qid,
		title = qo.name or ("Quest #" .. tostring(qid)),
		level = qo.level or 0,
		header = zoneName,
		isAvailable = true,
		isManual = true,
		isComplete = false,
		vendorReady = vendorReady,
		isDungeon = isDungeon,
		isRaid = isRaid,
		starter = starter,
		starterName = starterName,
		objectives = objs,
		turnIn = turnIn,
		workSecs = totalWorkSecs,
		hasChain = (qo.nextQuestInChain and qo.nextQuestInChain > 0) and true or false,
		nextQuestInChain = qo.nextQuestInChain,
		zoneOrSort = qo.zoneOrSort,
		factionTag = GetQuestFactionTag(qo),
	}
	manualQuestCache[qid] = desc
	return desc
end

-- Fast lightweight search across QuestieDB by quest name substring or numeric ID.
-- Returns: results, status ("ok" | "short" | "no_questie" | "loading")
function QA.SearchQuests(query, limit)
	limit = limit or 25
	local trimmed = (tostring(query or "")):gsub("^%s+", ""):gsub("%s+$", "")
	local qLower = trimmed:lower()
	local idQuery = tonumber(trimmed:match("^#?(%d+)$"))
	if not idQuery and #qLower < 2 then
		return {}, "short"
	end

	local QuestieDB, ZoneDB, AvailableQuests, QuestieCorrections = GetQuestie()
	if not QuestieDB then
		return {}, "no_questie"
	end
	if Questie and Questie.started == false then
		return {}, "loading"
	end

	local idx = GetQuestNameIndex(QuestieDB, QuestieCorrections)
	if not idx or #idx == 0 then
		return {}, "loading"
	end

	local raw = {}
	for i = 1, #idx do
		local entry = idx[i]
		local rank = nil
		if idQuery and entry.id == idQuery then
			rank = 1
		elseif entry.lower == qLower then
			rank = 1
		elseif entry.lower:sub(1, #qLower) == qLower then
			rank = 2
		elseif entry.lower:find(qLower, 1, true) then
			rank = 3
		end
		if rank then
			raw[#raw + 1] = { id = entry.id, name = entry.name, rank = rank }
		end
	end

	table.sort(raw, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		return a.name < b.name
	end)

	local playerSide = QRP.PlayerSide()
	local availTbl = AvailableQuests and type(AvailableQuests.__availableQuests) == "table" and AvailableQuests.__availableQuests or nil
	local results = {}
	local maxInspect = math.min(#raw, 80)

	for i = 1, maxInspect do
		local cand = raw[i]
		local qid = cand.id
		local skip = false
		if QuestieDB.IsRuneAndShouldBeHidden then
			local rok, isHiddenRune = pcall(QuestieDB.IsRuneAndShouldBeHidden, qid)
			if rok and isHiddenRune then skip = true end
		end
		if not skip then
			local ok, qo = pcall(QuestieDB.GetQuest, qid)
			if ok and type(qo) == "table" and not qo.isHidden then
				local fTag = GetQuestFactionTag(qo)
				if fTag == nil or fTag == playerSide then
					local zoneName = nil
					if type(qo.zoneOrSort) == "number" and qo.zoneOrSort > 0 then
						local mapID = AreaToMap(qo.zoneOrSort, ZoneDB)
						if mapID then
							zoneName = QRP.MapName(mapID)
						elseif QRP.Data and QRP.Data.GetDungeonByAreaId then
							local d = QRP.Data.GetDungeonByAreaId(qo.zoneOrSort)
							if d and d.name then zoneName = d.name end
						end
					end
					if not zoneName then zoneName = "Quest Database" end

					local isInLog = (C_QuestLog and C_QuestLog.IsOnQuest and QRP.SafeCall(C_QuestLog.IsOnQuest, qid)) and true or false
					local isCompleted = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, qid)) and true or false
					local isAvailable = (availTbl and availTbl[qid] == true) and true or false
					local isDungeon, isRaid = DetectInstanceTag(qid, nil, QuestieDB)

					results[#results + 1] = {
						questID = qid,
						title = qo.name or cand.name,
						level = qo.level or 0,
						header = zoneName,
						rank = cand.rank,
						isDbResult = true,
						isInLog = isInLog,
						isCompleted = isCompleted,
						isAvailable = isAvailable,
						isDungeon = isDungeon,
						isRaid = isRaid,
						hasChain = (qo.nextQuestInChain and qo.nextQuestInChain > 0) and true or false,
						zoneOrSort = qo.zoneOrSort,
						factionTag = fTag,
					}
					if #results >= limit then break end
				end
			end
		end
	end

	table.sort(results, function(a, b)
		if a.isCompleted ~= b.isCompleted then return not a.isCompleted end
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.level ~= b.level then return a.level < b.level end
		return a.title < b.title
	end)

	return results, "ok"
end
