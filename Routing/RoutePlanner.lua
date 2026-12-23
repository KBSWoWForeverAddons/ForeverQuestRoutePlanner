-- Quest Route Planner: Time-optimal, precedence-constrained route planner
-- with vendor selection, dynamic progress updates, and chain-efficiency lookahead.
local _, QRP = ...

local Planner = {}
QRP.RoutePlanner = Planner

local lastPlan = nil
local planDirty = true

function Planner.InvalidateCache()
	planDirty = true
end

function Planner.IsSelected(questID)
	if not (QRP.charDB and QRP.charDB.selectedQuests and questID) then return false end
	return QRP.charDB.selectedQuests[questID] == true
end

function Planner.SetSelected(questID, enabled)
	if not (QRP.charDB and type(questID) == "number") then return end
	QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
	QRP.charDB.deselectedQuests = QRP.charDB.deselectedQuests or {}
	if enabled then
		QRP.charDB.selectedQuests[questID] = true
		QRP.charDB.deselectedQuests[questID] = nil
	else
		QRP.charDB.selectedQuests[questID] = nil
		QRP.charDB.deselectedQuests[questID] = true
		if QRP.charDB.expectedChainQuests then
			QRP.charDB.expectedChainQuests[questID] = nil
		end
		if QRP.charDB.deferredQuests then
			QRP.charDB.deferredQuests[questID] = nil
		end
		if QRP.charDB.manualQuests then
			QRP.charDB.manualQuests[questID] = nil
		end
	end
	planDirty = true
end

function Planner.AddManualQuest(questID)
	if not (QRP.charDB and type(questID) == "number") then
		return false, "Invalid quest ID."
	end
	if not QRP.freshPreview then
		if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, questID) then
			return false, "You have already completed this quest."
		end
		if C_QuestLog and C_QuestLog.IsOnQuest and QRP.SafeCall(C_QuestLog.IsOnQuest, questID) then
			Planner.SetSelected(questID, true)
			return true
		end
	end
	local desc = QRP.QuestAnalyzer and QRP.QuestAnalyzer.BuildQuestByID and QRP.QuestAnalyzer.BuildQuestByID(questID)
	if not desc then
		return false, "No location data found for this quest."
	end
	QRP.charDB.manualQuests = QRP.charDB.manualQuests or {}
	QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
	QRP.charDB.deselectedQuests = QRP.charDB.deselectedQuests or {}
	QRP.charDB.manualQuests[questID] = true
	QRP.charDB.selectedQuests[questID] = true
	QRP.charDB.deselectedQuests[questID] = nil
	planDirty = true
	return true, desc.title
end

function Planner.AddManualBook(bookID)
	if not (QRP.charDB and type(bookID) == "number") then
		return false, "Invalid book ID."
	end
	local b = QRP.LibraryBooks and QRP.LibraryBooks.GetBookByID and QRP.LibraryBooks.GetBookByID(bookID)
	if not b then
		return false, "No location data found for this book."
	end
	if not QRP.freshPreview and QRP.LibraryBooks.IsBookCollectedOrTurnedIn and QRP.LibraryBooks.IsBookCollectedOrTurnedIn(b.book) then
		return false, "You have already collected or turned in this book."
	end
	QRP.charDB.manualBooks = QRP.charDB.manualBooks or {}
	QRP.charDB.manualBooks[bookID] = true
	local bookKey = "book:" .. tostring(bookID)
	if QRP.charDB.skippedOptionals then QRP.charDB.skippedOptionals[bookKey] = nil end
	if QRP.charDB.manualSteps then QRP.charDB.manualSteps[bookKey] = nil end
	planDirty = true
	Planner.Recompute(true)
	if QRP.RefreshUI then QRP.RefreshUI() end
	return true, b.name
end

function Planner.PlanForBook(bookID)
	if not (QRP.charDB and type(bookID) == "number") then
		return false, "Invalid book ID."
	end
	local b = QRP.LibraryBooks and QRP.LibraryBooks.GetBookByID and QRP.LibraryBooks.GetBookByID(bookID)
	if not b then
		return false, "No location data found for this book."
	end
	if not QRP.freshPreview and QRP.LibraryBooks.IsBookCollectedOrTurnedIn and QRP.LibraryBooks.IsBookCollectedOrTurnedIn(b.book) then
		return false, "You have already collected or turned in this book."
	end

	QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
	wipe(QRP.charDB.selectedQuests)
	if QRP.charDB.deselectedQuests then wipe(QRP.charDB.deselectedQuests) end
	if QRP.charDB.deferredQuests then wipe(QRP.charDB.deferredQuests) end
	if QRP.charDB.skippedOptionals then wipe(QRP.charDB.skippedOptionals) end
	if QRP.charDB.expectedChainQuests then wipe(QRP.charDB.expectedChainQuests) end
	if QRP.charDB.manualQuests then wipe(QRP.charDB.manualQuests) end
	QRP.charDB.manualBooks = QRP.charDB.manualBooks or {}
	wipe(QRP.charDB.manualBooks)
	if QRP.charDB.manualSteps then wipe(QRP.charDB.manualSteps) end
	QRP.charDB.targetZone = nil
	QRP.charDB.targetDungeon = nil

	QRP.charDB.manualBooks[bookID] = true
	planDirty = true
	local plan = Planner.Recompute(true)
	QRP.charDB.routeStarted = true
	if QRP.RouteGuide and QRP.RouteGuide.Show then
		QRP.RouteGuide.Show()
	end
	if QRP.RefreshUI then QRP.RefreshUI() end
	return true, b.name, plan
end

function Planner.SelectAll(quests)
	if not QRP.charDB then return end
	QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
	if QRP.charDB.deselectedQuests then wipe(QRP.charDB.deselectedQuests) end
	local excl = QRP.db and QRP.db.excludeInstances
	for _, q in ipairs(quests or QRP.QuestAnalyzer.ScanQuestLog()) do
		if not (excl and (q.isDungeon or q.isRaid)) then
			QRP.charDB.selectedQuests[q.questID] = true
		end
	end
	planDirty = true
end

function Planner.SelectNone()
	if not QRP.charDB then return end
	wipe(QRP.charDB.selectedQuests)
	if QRP.charDB.deselectedQuests then wipe(QRP.charDB.deselectedQuests) end
	if QRP.charDB.deferredQuests then wipe(QRP.charDB.deferredQuests) end
	if QRP.charDB.skippedOptionals then wipe(QRP.charDB.skippedOptionals) end
	if QRP.charDB.manualQuests then wipe(QRP.charDB.manualQuests) end
	if QRP.charDB.manualBooks then wipe(QRP.charDB.manualBooks) end
	QRP.charDB.targetZone = nil
	QRP.charDB.targetDungeon = nil
	QRP.charDB.routeStarted = false
	if QRP.RouteGuide and QRP.RouteGuide.Hide then
		QRP.RouteGuide.Hide()
	end
	planDirty = true
end

-- Checks whether a quest truly belongs to or leads into targetMapID.
-- Avoids pulling in unrelated quests whose objective is a broad world drop
-- (like "A Donation of Mageweave") or a multi-zone scavenger hunt (like "Sweet Amber").
-- When includeOptionalChains is false, also excludes long multi-zone chains
-- (like Pearl Diving or Myzrael) while keeping direct lead-ins on the way in.
local function QuestMatchesZone(q, targetMapID, excludeInstances, targetZoneNameLower, includeOptionalChains)
	if not (q and targetMapID) then return false end
	if not includeOptionalChains and QRP.Data and QRP.Data.OptionalQuestIds and QRP.Data.OptionalQuestIds[q.questID] then
		return false
	end
	if q.turnIn and q.turnIn.map == targetMapID then return true end
	if q.starter and q.starter.map == targetMapID then return true end

	-- Match by objective spawns ONLY if the objective is focused in targetMapID
	-- (at most 2 distinct zones total, or the quest title explicitly names the zone).
	if q.objectives then
		local titleNamesZone = targetZoneNameLower and q.title and q.title:lower():find(targetZoneNameLower, 1, true) ~= nil
		for _, obj in ipairs(q.objectives) do
			if obj.spawns and #obj.spawns > 0 then
				local inTarget = false
				local zones = {}
				local zoneCount = 0
				if obj.dropZones then
					for zMap in pairs(obj.dropZones) do
						if not zones[zMap] then
							zones[zMap] = true
							zoneCount = zoneCount + 1
						end
						if zMap == targetMapID then inTarget = true end
					end
				end
				for _, sp in ipairs(obj.spawns) do
					if sp.map then
						if not zones[sp.map] then
							zones[sp.map] = true
							zoneCount = zoneCount + 1
						end
						if sp.map == targetMapID then inTarget = true end
					end
				end
				if inTarget and (zoneCount <= 2 or titleNamesZone) then
					return true
				end
			end
		end
	end

	-- Match out-of-zone breadcrumb quests whose chain enters targetMapID.
	if q.hasChain and QRP.QuestAnalyzer and QRP.QuestAnalyzer.ChainLeadsToZone then
		if QRP.QuestAnalyzer.ChainLeadsToZone(q.questID, targetMapID, 6, excludeInstances, includeOptionalChains) then
			return true
		end
	end
	return false
end

-- Selects all quest-log quests and available quests for targetMapID (including
-- direct out-of-zone breadcrumbs/pickups like Badlands Reagent Run and Ironband Wants You!)
-- and immediately recomputes the route.
function Planner.PlanForZone(mapID)
	if not (QRP.charDB and type(mapID) == "number") then return 0 end
	local excl = true -- Always exclude dungeon/raid quests and chains in zone plans
	local includeOpt = (QRP.db ~= nil and QRP.db.includeOptionalChains == true)
	local targetZoneName = QRP.MapName(mapID)
	local targetZoneNameLower = (type(targetZoneName) == "string" and targetZoneName ~= "") and targetZoneName:lower() or nil

	wipe(QRP.charDB.selectedQuests)
	if QRP.charDB.deselectedQuests then wipe(QRP.charDB.deselectedQuests) end
	if QRP.charDB.deferredQuests then wipe(QRP.charDB.deferredQuests) end
	if QRP.charDB.skippedOptionals then wipe(QRP.charDB.skippedOptionals) end
	if QRP.charDB.manualQuests then wipe(QRP.charDB.manualQuests) end
	if QRP.charDB.manualBooks then wipe(QRP.charDB.manualBooks) end
	if QRP.charDB.manualSteps then wipe(QRP.charDB.manualSteps) end
	QRP.charDB.targetZone = mapID
	QRP.charDB.targetDungeon = nil

	local count = 0
	local logQuests = QRP.QuestAnalyzer.ScanQuestLog(true)
	for _, q in ipairs(logQuests) do
		if not (q.isDungeon or q.isRaid) and QuestMatchesZone(q, mapID, excl, targetZoneNameLower, includeOpt) then
			QRP.charDB.selectedQuests[q.questID] = true
			count = count + 1
		end
	end

	local availQuests = QRP.QuestAnalyzer.ScanAvailableQuests and QRP.QuestAnalyzer.ScanAvailableQuests(true, false) or {}
	for _, q in ipairs(availQuests) do
		if not (q.isDungeon or q.isRaid) and (QRP.freshPreview or QuestMatchesZone(q, mapID, excl, targetZoneNameLower, includeOpt)) then
			QRP.charDB.selectedQuests[q.questID] = true
			count = count + 1
		end
	end

	planDirty = true
	Planner.Recompute(true)
	return count
end

-- Selects all quests AND prerequisite chains for a specific dungeon.
local function QuestMatchesDungeon(q, areaId, nameLower)
	if not (q and areaId) then return false end
	if q.zoneOrSort and q.zoneOrSort == areaId then return true end
	if (q.isDungeon or q.isRaid) and nameLower and q.header and q.header:lower():find(nameLower, 1, true) then
		return true
	end
	if q.hasChain and QRP.QuestAnalyzer and QRP.QuestAnalyzer.ChainLeadsToDungeon then
		if QRP.QuestAnalyzer.ChainLeadsToDungeon(q.questID, areaId, nameLower, 6) then
			return true
		end
	end
	return false
end

function Planner.PlanForDungeon(dungeon)
	if not (QRP.charDB and type(dungeon) == "table" and dungeon.areaId) then return 0 end

	wipe(QRP.charDB.selectedQuests)
	if QRP.charDB.deselectedQuests then wipe(QRP.charDB.deselectedQuests) end
	if QRP.charDB.deferredQuests then wipe(QRP.charDB.deferredQuests) end
	if QRP.charDB.skippedOptionals then wipe(QRP.charDB.skippedOptionals) end
	if QRP.charDB.manualQuests then wipe(QRP.charDB.manualQuests) end
	if QRP.charDB.manualBooks then wipe(QRP.charDB.manualBooks) end
	if QRP.charDB.manualSteps then wipe(QRP.charDB.manualSteps) end
	QRP.charDB.targetZone = nil
	QRP.charDB.targetDungeon = dungeon.key or dungeon.areaId

	local count = 0
	if QRP.QuestAnalyzer and QRP.QuestAnalyzer.ScanDungeonQuests then
		local preQuests, dungeonPickups = QRP.QuestAnalyzer.ScanDungeonQuests(dungeon, false)
		for _, q in ipairs(preQuests) do
			QRP.charDB.selectedQuests[q.questID] = true
			count = count + 1
		end
		for _, q in ipairs(dungeonPickups) do
			QRP.charDB.selectedQuests[q.questID] = true
			count = count + 1
		end
	end

	planDirty = true
	Planner.Recompute(true)
	return count
end

function Planner.SelectReady(quests)
	if not QRP.charDB then return end
	QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
	local excl = QRP.db and QRP.db.excludeInstances
	for _, q in ipairs(quests or QRP.QuestAnalyzer.ScanQuestLog()) do
		if not (excl and (q.isDungeon or q.isRaid)) and (q.isComplete or q.vendorReady) then
			QRP.charDB.selectedQuests[q.questID] = true
		end
	end
	planDirty = true
end

-- Computes minimum travel time from fromPt to toPt, optionally using an off-cooldown teleport.
local function BestLegTime(fromPt, toPt, teleports, usedTeleports)
	if not (fromPt and toPt) then return 600, nil end
	local best = QRP.Travel.Time(fromPt, toPt)
	local bestTp = nil
	if teleports then
		for _, tp in ipairs(teleports) do
			if (tp.ready or 0) <= 0 and not (usedTeleports and tp.key and usedTeleports[tp.key]) and tp.dest and fromPt.map ~= tp.dest.map then
				local via = (tp.cast or 15) + QRP.Travel.Time(tp.dest, toPt)
				if via + 20 < best then
					best = via
					bestTp = tp
				end
			end
		end
	end
	return best, bestTp
end

-- Resolves the best candidate point from a list of { map, x, y, pos, npcName }
-- minimizing travel(fromPt -> cand) + 0.5 * travel(cand -> anchorPt).
local function PickBestCandidate(fromPt, candidates, anchorPt, teleports, anchorWeight, usedTeleports)
	if not candidates or #candidates == 0 then return nil, 600, nil end
	if #candidates == 1 then
		local t, tp = BestLegTime(fromPt, candidates[1].pos, teleports, usedTeleports)
		return candidates[1], t, tp
	end
	local w = anchorWeight or 0.5
	local bestCand = candidates[1]
	local bestScore = math.huge
	local bestLeg = 600
	local bestTp = nil
	for _, c in ipairs(candidates) do
		local t1, tp1 = BestLegTime(fromPt, c.pos, teleports, usedTeleports)
		local t2 = anchorPt and QRP.Travel.Time(c.pos, anchorPt) or 0
		local score = t1 + t2 * w
		if score < bestScore then
			bestScore = score
			bestCand = c
			bestLeg = t1
			bestTp = tp1
		end
	end
	return bestCand, bestLeg, bestTp
end

-- Estimates total travel + work time for a single quest from a starting point (for UI display).
function Planner.EstimateQuestTime(q, fromPt)
	if not q then return nil end
	fromPt = fromPt or QRP.Travel.PlayerPoint()
	if not fromPt then return q.workSecs or 15 end

	local cur = fromPt
	local total = 0
	local turnInPos = q.turnIn and q.turnIn.pos

	if not q.isComplete and q.objectives then
		for _, obj in ipairs(q.objectives) do
			local cands = (obj.kind == "vendor") and obj.vendors or obj.spawns
			if cands and #cands > 0 then
				local bestC, t = PickBestCandidate(cur, cands, turnInPos, nil)
				total = total + t + (obj.workSecs or 15)
				if bestC and bestC.pos then cur = bestC.pos end
			else
				total = total + (obj.workSecs or 15)
			end
		end
	end

	if turnInPos then
		total = total + QRP.Travel.Time(cur, turnInPos) + 15
	end
	return math.floor(total + 0.5)
end

-- Evaluates whether a chain follow-up is time-efficient right now from curPt.
local function EvaluateChainFollowUp(curPt, cq, nextSelectedTravel, teleports, usedTeleports, hasRemainingInZone, prepItemSet, activeZones)
	if not (curPt and cq and cq.turnIn and cq.turnIn.pos) then return false end

	local simPt = curPt
	local chainTravel = 0
	local steps = {}
	local simUsed = {}
	if usedTeleports then
		for k, v in pairs(usedTeleports) do simUsed[k] = v end
	end

	local hitsActiveZone = false
	if activeZones then
		if cq.turnIn.map and activeZones[cq.turnIn.map] then
			hitsActiveZone = true
		end
		if not hitsActiveZone and cq.objectives then
			for _, obj in ipairs(cq.objectives) do
				local cands = (obj.kind == "vendor") and obj.vendors or obj.spawns
				if cands then
					for _, c in ipairs(cands) do
						if c.map and activeZones[c.map] then
							hitsActiveZone = true
							break
						end
					end
				end
				if hitsActiveZone then break end
			end
		end
	end

	-- 1. Pickup if not same NPC (or if deferring out-of-zone turn-in to tasks)
	local sameZone = (cq.turnIn.map == curPt.map)
	local deferToTasks = (not sameZone) and (
		(hasRemainingInZone and cq.starter and cq.starter.map == curPt.map)
		or hitsActiveZone
	)
	if (not cq.sameStarterNPC or deferToTasks) and cq.starter and cq.starter.pos then
		local tPick, tpPick = BestLegTime(simPt, cq.starter.pos, teleports, simUsed)
		if tpPick and (tpPick.cd or 0) > 0 and tpPick.key then simUsed[tpPick.key] = true end
		chainTravel = chainTravel + tPick
		simPt = cq.starter.pos
		steps[#steps + 1] = {
			kind = "chainPickup",
			questID = cq.questID,
			title = cq.title,
			chainDepth = cq.chainDepth,
			map = cq.starter.map,
			x = cq.starter.x,
			y = cq.starter.y,
			pos = cq.starter.pos,
			zoneName = QRP.MapName(cq.starter.map),
			npcName = cq.starterName,
			workSecs = 10,
		}
	end

	-- 2. Objectives (skip items already covered by town-prep Craft/AH before leaving town)
	for _, obj in ipairs(cq.objectives or {}) do
		if not (prepItemSet and obj.itemID and prepItemSet[obj.itemID]) then
			local cands = (obj.kind == "vendor") and obj.vendors or obj.spawns
			if cands and #cands > 0 then
				local bestC, tObj, tpObj = PickBestCandidate(simPt, cands, cq.turnIn.pos, teleports, nil, simUsed)
				if tpObj and (tpObj.cd or 0) > 0 and tpObj.key then simUsed[tpObj.key] = true end
				chainTravel = chainTravel + tObj
				simPt = bestC.pos
				steps[#steps + 1] = {
					kind = (obj.kind == "vendor") and "chainBuy" or "chainObjective",
					questID = cq.questID,
					title = cq.title,
					chainDepth = cq.chainDepth,
					map = bestC.map,
					x = bestC.x,
					y = bestC.y,
					pos = bestC.pos,
					zoneName = QRP.MapName(bestC.map),
					npcName = bestC.npcName or bestC.label,
					itemID = obj.itemID,
					itemName = obj.itemName,
					rem = obj.rem,
					objText = obj.text,
					workSecs = obj.workSecs or 15,
				}
			end
		end
	end

	-- 3. Turn-in
	local tTurn, tpTurn = BestLegTime(simPt, cq.turnIn.pos, teleports, simUsed)
	if tpTurn and (tpTurn.cd or 0) > 0 and tpTurn.key then simUsed[tpTurn.key] = true end
	chainTravel = chainTravel + tTurn
	steps[#steps + 1] = {
		kind = "chainTurnin",
		questID = cq.questID,
		title = cq.title,
		chainDepth = cq.chainDepth,
		map = cq.turnIn.map,
		x = cq.turnIn.x,
		y = cq.turnIn.y,
		pos = cq.turnIn.pos,
		zoneName = cq.turnIn.zoneName or QRP.MapName(cq.turnIn.map),
		npcName = cq.turnIn.npcName,
		workSecs = 15,
	}

	-- Efficiency check:
	-- Same zone as current turn-in, OR starts in current zone (so in-zone steps run now and
	-- out-of-zone turn-in is deferred until leaving the zone), OR total chain travel + return
	-- cost is faster than (or within 15% of) the next selected quest / <= 120s.
	local returnPenalty = (not sameZone and hasRemainingInZone) and BestLegTime(cq.turnIn.pos, curPt, teleports, simUsed) or 0
	if deferToTasks then
		return true, steps, cq.turnIn.pos, simUsed, true
	end
	local efficient = sameZone or ((chainTravel + returnPenalty) <= math.max(120, nextSelectedTravel * 1.15))
	if not efficient then
		return false
	end

	return true, steps, cq.turnIn.pos, simUsed, false
end

function Planner.Recompute(force)
	if not force and not planDirty and lastPlan then
		return lastPlan
	end

	local quests = QRP.QuestAnalyzer.ScanQuestLog(force)
	local inLogSet = {}
	for _, q in ipairs(quests) do inLogSet[q.questID] = true end
	local targetDungeon = QRP.charDB and QRP.charDB.targetDungeon or nil
	local dungeonObj = targetDungeon and QRP.Data and QRP.Data.GetDungeonByAreaId and QRP.Data.GetDungeonByAreaId(targetDungeon) or nil
	local availQuests = {}
	if targetDungeon and dungeonObj and QRP.QuestAnalyzer and QRP.QuestAnalyzer.ScanDungeonQuests then
		local preQ, dPickups = QRP.QuestAnalyzer.ScanDungeonQuests(dungeonObj, true)
		local seenAvail = {}
		for _, q in ipairs(preQ) do
			if q.isAvailable and not inLogSet[q.questID] and not seenAvail[q.questID] then
				seenAvail[q.questID] = true
				availQuests[#availQuests + 1] = q
			end
		end
		for _, q in ipairs(dPickups) do
			if not inLogSet[q.questID] and not seenAvail[q.questID] then
				seenAvail[q.questID] = true
				availQuests[#availQuests + 1] = q
			end
		end
	else
		availQuests = QRP.QuestAnalyzer.ScanAvailableQuests and QRP.QuestAnalyzer.ScanAvailableQuests(force, false) or {}
	end
	if QRP.charDB and QRP.charDB.manualQuests and next(QRP.charDB.manualQuests) then
		local seenAvail = {}
		for _, q in ipairs(availQuests) do seenAvail[q.questID] = true end
		QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
		local deselected = QRP.charDB.deselectedQuests or {}
		local toClear = {}
		for qid in pairs(QRP.charDB.manualQuests) do
			local completed = (not QRP.freshPreview) and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and QRP.SafeCall(C_QuestLog.IsQuestFlaggedCompleted, qid)
			if completed then
				toClear[#toClear + 1] = qid
				QRP.charDB.selectedQuests[qid] = nil
			elseif inLogSet[qid] then
				toClear[#toClear + 1] = qid
				if not deselected[qid] then
					QRP.charDB.selectedQuests[qid] = true
				end
			else
				if not deselected[qid] then
					QRP.charDB.selectedQuests[qid] = true
				end
				if not seenAvail[qid] then
					local desc = QRP.QuestAnalyzer.BuildQuestByID and QRP.QuestAnalyzer.BuildQuestByID(qid)
					if desc then
						seenAvail[qid] = true
						availQuests[#availQuests + 1] = desc
					else
						toClear[#toClear + 1] = qid
					end
				end
			end
		end
		for _, qid in ipairs(toClear) do
			QRP.charDB.manualQuests[qid] = nil
		end
	end
	local playerSideTag = (QRP.PlayerSide() == "Horde") and "H" or "A"
	local viewingOtherFactionDungeon = (dungeonObj and dungeonObj.side and dungeonObj.side ~= "AH" and dungeonObj.side ~= playerSideTag) and true or false
	local startPt, teleports, activeFlight
	if viewingOtherFactionDungeon then
		if dungeonObj.side == "H" then
			startPt = QRP.Travel.Point(1454, 52.0, 64.0) -- Orgrimmar
		else
			startPt = QRP.Travel.Point(1453, 53.6, 59.8) -- Stormwind City
		end
		teleports = {} -- Don't use the player's own opposite-faction Hearthstone/teleports
	else
		activeFlight = QRP.Travel.ActiveFlight and QRP.Travel.ActiveFlight() or nil
		if activeFlight and activeFlight.pos then
			startPt = activeFlight.pos
		else
			startPt = QRP.Travel.PlayerPoint()
		end
		teleports = QRP.Travel.GetTeleports()
	end
	local speed, speedLabel = QRP.Travel.PlayerGroundSpeed()
	-- In Dungeon mode, do NOT auto-expand post-dungeon world chains (e.g., Third and Fourth Mosh'aru Tablets)
	local includeChains = (not targetDungeon) and ((QRP.db == nil) or (QRP.db.includeChains ~= false))
	local includeBooks = (QRP.db == nil) or (QRP.db.includeLibraryBooks ~= false)
	local excludeInstances
	if targetDungeon then
		excludeInstances = false
	else
		excludeInstances = (QRP.db == nil) or (QRP.db.excludeInstances ~= false)
	end
	local includeTownPrep = (QRP.db == nil) or (QRP.db.includeTownPrep ~= false)
	local targetZone = QRP.charDB and QRP.charDB.targetZone or nil

	-- Auto-select any chain follow-up quest that was unlocked by a previously selected quest,
	-- and any newly available quests starting in targetZone (respecting manual deselections).
	if QRP.charDB then
		QRP.charDB.selectedQuests = QRP.charDB.selectedQuests or {}
		QRP.charDB.deselectedQuests = QRP.charDB.deselectedQuests or {}
		QRP.charDB.expectedChainQuests = QRP.charDB.expectedChainQuests or {}
		local deselected = QRP.charDB.deselectedQuests
		if includeChains then
			if excludeInstances and QRP.QuestAnalyzer and QRP.QuestAnalyzer.IsInstanceQuest then
				for qid in pairs(QRP.charDB.expectedChainQuests) do
					if QRP.QuestAnalyzer.IsInstanceQuest(qid) then
						QRP.charDB.expectedChainQuests[qid] = nil
					end
				end
			end
			for _, q in ipairs(quests) do
				if QRP.charDB.expectedChainQuests[q.questID] and not deselected[q.questID] then
					if excludeInstances and (q.isDungeon or q.isRaid) then
						QRP.charDB.expectedChainQuests[q.questID] = nil
					else
						QRP.charDB.selectedQuests[q.questID] = true
						QRP.charDB.expectedChainQuests[q.questID] = nil
					end
				end
			end
			for _, q in ipairs(availQuests) do
				if QRP.charDB.expectedChainQuests[q.questID] and not deselected[q.questID] then
					if excludeInstances and (q.isDungeon or q.isRaid) then
						QRP.charDB.expectedChainQuests[q.questID] = nil
					else
						QRP.charDB.selectedQuests[q.questID] = true
						QRP.charDB.expectedChainQuests[q.questID] = nil
					end
				end
			end
		end
		if targetZone and not targetDungeon then
			local includeOpt = (QRP.db ~= nil and QRP.db.includeOptionalChains == true)
			local optIds = QRP.Data and QRP.Data.OptionalQuestIds
			for _, q in ipairs(availQuests) do
				if not (q.isDungeon or q.isRaid)
					and not deselected[q.questID]
					and q.starter and q.starter.map == targetZone
					and (includeOpt or not (optIds and optIds[q.questID])) then
					QRP.charDB.selectedQuests[q.questID] = true
				end
			end
		end
	end

	-- Clean up selectedQuests for quests neither in the log nor available on the map
	if QRP.charDB and QRP.charDB.selectedQuests then
		local valid = {}
		for _, q in ipairs(quests) do valid[q.questID] = true end
		for _, q in ipairs(availQuests) do valid[q.questID] = true end
		for qid in pairs(QRP.charDB.selectedQuests) do
			if not valid[qid] then
				QRP.charDB.selectedQuests[qid] = nil
			end
		end
	end

	-- Build precedence-constrained task list for selected quests (Quest Log + Available Quests)
	local tasks = {}
	local pickupRemaining = {} -- [questID] = 1 if quest must be picked up first
	local prereqRemaining = {} -- [questID] = count of incomplete obj/buy tasks
	local selectedCount = 0
	local activeZones = {}
	local selectedQuestObjs = {}
	if targetZone then activeZones[targetZone] = true end

	local function IsExcludedInstance(q)
		if not (excludeInstances and (q.isDungeon or q.isRaid)) then return false end
		if QRP.charDB and QRP.charDB.manualQuests and QRP.charDB.manualQuests[q.questID] then
			return false
		end
		return true
	end

	-- Collect selected quest objects first so we can identify town-prep items (craft/AH)
	-- before emitting in-zone farm objectives.
	for _, q in ipairs(quests) do
		if Planner.IsSelected(q.questID) and not IsExcludedInstance(q) and q.turnIn and q.turnIn.pos then
			selectedQuestObjs[#selectedQuestObjs + 1] = q
			if q.turnIn.map then activeZones[q.turnIn.map] = true end
		end
	end
	for _, q in ipairs(availQuests) do
		if Planner.IsSelected(q.questID) and not IsExcludedInstance(q) and q.turnIn and q.turnIn.pos then
			selectedQuestObjs[#selectedQuestObjs + 1] = q
			if q.turnIn.map then activeZones[q.turnIn.map] = true end
			if q.starter and q.starter.map then activeZones[q.starter.map] = true end
		end
	end

	local craftItems, ahItems, prepItemSet, bankItems = {}, {}, {}, {}
	if includeTownPrep and #selectedQuestObjs > 0 and QRP.QuestAnalyzer and QRP.QuestAnalyzer.CollectTownPrepItems then
		craftItems, ahItems, prepItemSet, bankItems = QRP.QuestAnalyzer.CollectTownPrepItems(selectedQuestObjs, activeZones, excludeInstances)
	end

	-- Surface unselected quest-log quests whose chain leads into any active zone
	-- (e.g. turning in "The Borrower" in Gadgetzan to pick up "The Super Snapper FX"
	-- for Gammerita in The Hinterlands) as [Optional] steps.
	local optionalChainQuests = {}
	if includeChains and not targetDungeon and #selectedQuestObjs > 0 and QRP.QuestAnalyzer and QRP.QuestAnalyzer.GetChainFollowUps then
		local deselected = (QRP.charDB and QRP.charDB.deselectedQuests) or {}
		for _, q in ipairs(quests) do
			if not Planner.IsSelected(q.questID)
				and not deselected[q.questID]
				and not IsExcludedInstance(q)
				and q.hasChain
				and q.turnIn and q.turnIn.pos then
				local followUps = QRP.QuestAnalyzer.GetChainFollowUps(q.questID, 2, excludeInstances)
				for _, cq in ipairs(followUps) do
					local matchedMap = nil
					if cq.objectives then
						for _, obj in ipairs(cq.objectives) do
							if obj.spawns then
								for _, sp in ipairs(obj.spawns) do
									if sp.map and activeZones[sp.map] then
										matchedMap = sp.map
										break
									end
								end
							end
							if matchedMap then break end
						end
					end
					if not matchedMap and cq.turnIn and cq.turnIn.map and activeZones[cq.turnIn.map] and cq.turnIn.map ~= q.turnIn.map then
						matchedMap = cq.turnIn.map
					end
					if matchedMap then
						optionalChainQuests[q.questID] = {
							title = cq.title or ("Quest #" .. tostring(cq.questID)),
							zoneName = QRP.MapName(matchedMap),
						}
						break
					end
				end
			end
		end
	end

	local function AddQuestTasks(q)
		local optChain = optionalChainQuests[q.questID]
		if not ((Planner.IsSelected(q.questID) or optChain) and not IsExcludedInstance(q) and q.turnIn and q.turnIn.pos) then return end
		if q.isCompletedByPlayer and not QRP.freshPreview then return end
		local optTip = optChain and string.format("Unlocks '%s' in %s", optChain.title, optChain.zoneName) or nil
		if includeChains and q.nextQuestInChain and q.nextQuestInChain > 0 and QRP.charDB and QRP.charDB.expectedChainQuests then
			local nextIsInstance = excludeInstances and QRP.QuestAnalyzer and QRP.QuestAnalyzer.IsInstanceQuest
				and QRP.QuestAnalyzer.IsInstanceQuest(q.nextQuestInChain)
			if not nextIsInstance then
				QRP.charDB.expectedChainQuests[q.nextQuestInChain] = true
			end
		end
		selectedCount = selectedCount + 1
		if q.turnIn.map then activeZones[q.turnIn.map] = true end

		if q.isAvailable and q.starter and q.starter.pos and not inLogSet[q.questID] then
			if q.starter.map then activeZones[q.starter.map] = true end
			pickupRemaining[q.questID] = q.isDungeonPickup and 0 or 1
			tasks[#tasks + 1] = {
				kind = "pickup",
				questID = q.questID,
				title = q.title,
				factionTag = q.factionTag,
				map = q.starter.map,
				x = q.starter.x,
				y = q.starter.y,
				pos = q.starter.pos,
				zoneName = QRP.MapName(q.starter.map),
				npcName = q.starterName,
				isCompletedByPlayer = q.isCompletedByPlayer,
				isOptionalLong = q.isOptionalLong,
				isOtherFaction = q.isOtherFaction,
				prereqQuestIDs = q.prereqQuestIDs,
				workSecs = (q.isCompletedByPlayer or q.isOptionalLong or q.isOtherFaction) and 0 or 10,
				done = false,
			}
			-- For dungeon quests (not pre-quests), only route the pickup before entering the dungeon.
			if q.isDungeonPickup then
				return
			end
		end

		-- In Dungeon mode, if the quest is already in the player's log and is an inside-the-dungeon
		-- quest (not a pre-quest), don't emit objectives/turn-in steps before running the dungeon.
		if targetDungeon and inLogSet[q.questID] and (q.isDungeon or q.zoneOrSort == targetDungeon) and not q.isComplete then
			return
		end

		local objCount = 0
		if not q.isComplete and q.objectives and #q.objectives > 0 then
			for _, obj in ipairs(q.objectives) do
				-- Skip redundant farm objective if the item is being crafted or bought at the AH before leaving town.
				if obj.itemID and prepItemSet[obj.itemID] then
					-- Handled by town prep step.
				else
					local cands = (obj.kind == "vendor") and obj.vendors or obj.spawns
					if cands and #cands > 0 then
						objCount = objCount + 1
						for _, c in ipairs(cands) do
							if c.map then activeZones[c.map] = true end
						end
						tasks[#tasks + 1] = {
							kind = (obj.kind == "vendor") and "buy" or "objective",
							questID = q.questID,
							title = q.title,
							factionTag = q.factionTag,
							candidates = cands,
							anchorPos = q.turnIn.pos,
							itemID = obj.itemID,
							itemName = obj.itemName,
							rem = obj.rem,
							objText = obj.text,
							workSecs = obj.workSecs or 15,
							isOptionalChain = (optChain ~= nil),
							tip = optTip,
							done = false,
						}
					end
				end
			end
		end

		prereqRemaining[q.questID] = objCount
		tasks[#tasks + 1] = {
			kind = "turnin",
			questID = q.questID,
			title = q.title,
			factionTag = q.factionTag,
			map = q.turnIn.map,
			x = q.turnIn.x,
			y = q.turnIn.y,
			pos = q.turnIn.pos,
			zoneName = q.turnIn.zoneName or QRP.MapName(q.turnIn.map),
			npcName = q.turnIn.npcName,
			hasChain = q.hasChain,
			workSecs = 15,
			isOptionalChain = (optChain ~= nil),
			tip = optTip,
			done = false,
		}
	end

	for _, q in ipairs(quests) do AddQuestTasks(q) end
	for _, q in ipairs(availQuests) do AddQuestTasks(q) end

	-- Add manually targeted Library Books (even when no quests are selected or includeBooks is off)
	-- and missing Library Books in the zones the player is already questing in.
	local bookCount = 0
	local seenBooks = {}
	local skippedOpt = (QRP.charDB and QRP.charDB.skippedOptionals) or {}
	if QRP.charDB and QRP.charDB.manualBooks and next(QRP.charDB.manualBooks) then
		local toClearBooks = {}
		for bookID in pairs(QRP.charDB.manualBooks) do
			local b = QRP.LibraryBooks and QRP.LibraryBooks.GetBookByID and QRP.LibraryBooks.GetBookByID(bookID)
			local collected = b and (not QRP.freshPreview) and QRP.LibraryBooks.IsBookCollectedOrTurnedIn and QRP.LibraryBooks.IsBookCollectedOrTurnedIn(b.book)
			if not b or collected or skippedOpt["book:" .. tostring(bookID)] then
				toClearBooks[#toClearBooks + 1] = bookID
			else
				seenBooks[b.id] = true
				bookCount = bookCount + 1
				if b.map then activeZones[b.map] = true end
				tasks[#tasks + 1] = {
					kind = "book",
					bookID = b.id,
					bookRef = b.book,
					title = b.name,
					map = b.map,
					x = b.x,
					y = b.y,
					pos = b.pos,
					zoneName = b.zoneName,
					tip = b.tip,
					workSecs = 15,
					done = false,
				}
			end
		end
		for _, bookID in ipairs(toClearBooks) do
			QRP.charDB.manualBooks[bookID] = nil
		end
	end
	if includeBooks and selectedCount > 0 and QRP.LibraryBooks and QRP.LibraryBooks.MissingInZones then
		local bookZones = targetZone and { [targetZone] = true } or activeZones
		for _, b in ipairs(QRP.LibraryBooks.MissingInZones(bookZones)) do
			if not seenBooks[b.id] and not skippedOpt["book:" .. tostring(b.id)] then
				seenBooks[b.id] = true
				bookCount = bookCount + 1
				tasks[#tasks + 1] = {
					kind = "book",
					bookID = b.id,
					bookRef = b.book,
					title = b.name,
					map = b.map,
					x = b.x,
					y = b.y,
					pos = b.pos,
					zoneName = b.zoneName,
					tip = b.tip,
					workSecs = 15,
					done = false,
				}
			end
		end
	end

	-- Prepend Town Prep steps (Bank / Craft / Auction House) so they happen BEFORE leaving town.
	local prepTasks = {}
	if bankItems and #bankItems > 0 then
		local parts = {}
		local tipLines = {}
		for _, it in ipairs(bankItems) do
			parts[#parts + 1] = string.format("%s x%d", it.itemName or "Item", it.needed or 1)
			local qStr = (it.quests and #it.quests > 0) and (" - " .. table.concat(it.quests, ", ")) or ""
			tipLines[#tipLines + 1] = string.format("%s x%d (in Bank)%s", it.itemName or "Item", it.needed or 1, qStr)
		end
		prepTasks[#prepTasks + 1] = {
			kind = "bank",
			title = "Withdraw from Bank",
			items = bankItems,
			summary = table.concat(parts, ", "),
			tip = table.concat(tipLines, "\n"),
			map = startPt and startPt.map or nil,
			x = startPt and startPt.x or nil,
			y = startPt and startPt.y or nil,
			pos = startPt,
			zoneName = startPt and QRP.MapName(startPt.map, startPt.x, startPt.y) or "Bank",
			workSecs = 15,
			done = true,
		}
	end
	if #craftItems > 0 then
		local parts = {}
		local tipLines = {}
		for _, it in ipairs(craftItems) do
			parts[#parts + 1] = string.format("%s x%d", it.itemName or "Item", it.needed or 1)
			local qStr = (it.quests and #it.quests > 0) and (" - " .. table.concat(it.quests, ", ")) or ""
			local pStr = it.profession and (" [" .. it.profession .. "]") or ""
			tipLines[#tipLines + 1] = string.format("%s x%d%s%s", it.itemName or "Item", it.needed or 1, pStr, qStr)
		end
		prepTasks[#prepTasks + 1] = {
			kind = "craft",
			title = "Craft Items",
			items = craftItems,
			summary = table.concat(parts, ", "),
			tip = table.concat(tipLines, "\n"),
			map = startPt and startPt.map or nil,
			x = startPt and startPt.x or nil,
			y = startPt and startPt.y or nil,
			pos = startPt,
			zoneName = startPt and QRP.MapName(startPt.map) or "Before leaving town",
			workSecs = #craftItems * 20,
			done = true,
		}
	end

	if #ahItems > 0 then
		-- Find a representative target destination point (prefer a task in targetZone, else first task with a pos).
		local targetPt = nil
		if targetZone then
			for _, tk in ipairs(tasks) do
				if tk.pos and tk.pos.map == targetZone then
					targetPt = tk.pos
					break
				elseif tk.candidates then
					for _, c in ipairs(tk.candidates) do
						if c.map == targetZone and c.pos then
							targetPt = c.pos
							break
						end
					end
					if targetPt then break end
				end
			end
		end
		if not targetPt then
			for _, tk in ipairs(tasks) do
				if tk.pos then
					targetPt = tk.pos
					break
				elseif tk.candidates and tk.candidates[1] and tk.candidates[1].pos then
					targetPt = tk.candidates[1].pos
					break
				end
			end
		end
		local ahLoc = (QRP.Data and QRP.Data.NearestAuctionHouse and QRP.Data.NearestAuctionHouse(startPt, targetPt, teleports)) or nil
		local parts = {}
		local tipLines = {}
		for _, it in ipairs(ahItems) do
			parts[#parts + 1] = string.format("%s x%d", it.itemName or "Item", it.needed or 1)
			local qStr = (it.quests and #it.quests > 0) and (" - " .. table.concat(it.quests, ", ")) or ""
			local pStr = it.profession and (" [" .. it.profession .. "]") or ""
			tipLines[#tipLines + 1] = string.format("%s x%d%s%s", it.itemName or "Item", it.needed or 1, pStr, qStr)
		end
		prepTasks[#prepTasks + 1] = {
			kind = "ah",
			title = ahLoc and ahLoc.name or "Auction House",
			items = ahItems,
			summary = table.concat(parts, ", "),
			tip = table.concat(tipLines, "\n"),
			map = ahLoc and ahLoc.map or (startPt and startPt.map or nil),
			x = ahLoc and ahLoc.x or (startPt and startPt.x or nil),
			y = ahLoc and ahLoc.y or (startPt and startPt.y or nil),
			pos = ahLoc and ahLoc.pos or startPt,
			zoneName = ahLoc and ahLoc.zoneName or (startPt and QRP.MapName(startPt.map) or "Capital City"),
			npcName = ahLoc and ahLoc.name or "Auctioneer",
			workSecs = 60 + #ahItems * 15,
			done = true,
		}
	end

	-- If every queued task in a dungeon route is for the opposite faction (e.g. an Alliance
	-- player previewing Shadowfang Keep or Ragefire Chasm), suppress player travel legs &
	-- Hearthstone so we never suggest Stormwind/Southshore for Horde quests.
	local hasAnyTask, allOtherFaction = false, true
	for _, t in ipairs(tasks) do
		if t.kind == "pickup" or t.kind == "objective" or t.kind == "turnin" then
			hasAnyTask = true
			if not t.isOtherFaction then
				allOtherFaction = false
				break
			end
		end
	end
	if targetDungeon and hasAnyTask and allOtherFaction then
		viewingOtherFactionDungeon = true
		teleports = {}
	end

	-- Greedy time-optimal ordering with precedence + deferred quest support + chain lookahead
	local orderedTasks = {}
	local curPt = startPt
	for _, pt in ipairs(prepTasks) do
		orderedTasks[#orderedTasks + 1] = pt
		if pt.pos then curPt = pt.pos end
	end
	-- Track quests with a scheduled turn-in so follow-up pickups (e.g. The Altar of Zul)
	-- stay locked until their prerequisite quest (e.g. Witherbark Cages) is turned in.
	local pendingTurnin = {}
	for _, t in ipairs(tasks) do
		if t.kind == "turnin" and t.questID then
			pendingTurnin[t.questID] = true
		end
	end

	local function IsTaskUnlocked(t)
		local needPickup = (pickupRemaining[t.questID] or 0) > 0
		if t.kind == "pickup" or t.kind == "chainPickup" then
			if t.prereqQuestIDs then
				for _, pid in ipairs(t.prereqQuestIDs) do
					if pendingTurnin[pid] then
						return false
					end
				end
			end
			return true
		elseif t.kind == "buy" or t.kind == "objective" or t.kind == "book" or t.kind == "chainBuy" or t.kind == "chainObjective" then
			return not needPickup
		elseif t.kind == "turnin" or t.kind == "chainTurnin" then
			return (not needPickup) and (prereqRemaining[t.questID] or 0) <= 0
		end
		return false
	end

	local chainCount = 0
	local remaining = #tasks
	local deferred = (QRP.charDB and QRP.charDB.deferredQuests) or {}
	local usedTeleports = {}

	-- Precompute overlapping objective -> unpicked-up quest pickup links so we don't
	-- send the player to grind mobs (e.g. Rock Elementals for Badlands Reagent Run)
	-- before picking up another in-zone quest at the same mobs (e.g. Study of the Elements).
	local pickupByQuest = {}
	for _, t in ipairs(tasks) do
		if (t.kind == "pickup" or t.kind == "chainPickup") and t.questID
			and not (t.isCompletedByPlayer or t.isOptionalLong or t.isOtherFaction) then
			pickupByQuest[t.questID] = t
		end
	end
	local overlapPickups = {}
	local function CandidatesOverlap(candsA, candsB)
		if not (candsA and candsB) then return false end
		local maxA = math.min(#candsA, 30)
		local maxB = math.min(#candsB, 30)
		for i = 1, maxA do
			local a = candsA[i]
			if a.map and a.x and a.y then
				for j = 1, maxB do
					local b = candsB[j]
					if b.map == a.map and b.x and b.y then
						local dx = a.x - b.x
						local dy = a.y - b.y
						if (dx * dx + dy * dy) <= 196 then -- within ~14 map units
							return true
						end
					end
				end
			end
		end
		return false
	end
	for _, t in ipairs(tasks) do
		if (t.kind == "objective" or t.kind == "chainObjective") and t.candidates then
			for _, other in ipairs(tasks) do
				if other ~= t and other.questID and other.questID ~= t.questID
					and (other.kind == "objective" or other.kind == "chainObjective") and other.candidates then
					local p = pickupByQuest[other.questID]
					if p and CandidatesOverlap(t.candidates, other.candidates) then
						overlapPickups[t] = overlapPickups[t] or {}
						overlapPickups[t][#overlapPickups[t] + 1] = p
					end
				end
			end
		end
	end

	local function IsDeferredNow(t)
		if not (t.questID and deferred[t.questID]) then return false end
		-- If the player is already in an out-of-zone turn-in's zone (e.g., Loch Modan
		-- after turning in Badlands Reagent Run), allow turning in deferred quests there
		-- instead of making a second trip later.
		if (t.kind == "turnin" or t.kind == "chainTurnin") and curPt and curPt.map and t.pos and t.pos.map == curPt.map
			and (not targetZone or curPt.map ~= targetZone) then
			return false
		end
		return true
	end

	while remaining > 0 do
		-- Check if any non-deferred unlocked task exists; if so, deferring pushes deferred quests to the end
		local hasNonDeferred = false
		for _, t in ipairs(tasks) do
			if not t.done then
				local unlocked = IsTaskUnlocked(t)
				if unlocked and not IsDeferredNow(t) then
					hasNonDeferred = true
					break
				end
			end
		end

		local hasSameZoneTask = false
		if curPt and curPt.map then
			for _, t in ipairs(tasks) do
				if not t.done then
					local unlocked = IsTaskUnlocked(t)
					if unlocked and (not hasNonDeferred or not IsDeferredNow(t)) then
						if t.pos and t.pos.map == curPt.map then
							hasSameZoneTask = true
							break
						elseif t.candidates then
							for _, c in ipairs(t.candidates) do
								if c.map == curPt.map then
									hasSameZoneTask = true
									break
								end
							end
							if hasSameZoneTask then break end
						end
					end
				end
			end
		end

		local bestIdx = nil
		local bestScore = math.huge
		local bestCand = nil
		local bestTp = nil

		for i, t in ipairs(tasks) do
			if not t.done then
				local unlocked = IsTaskUnlocked(t)
				if unlocked and (not hasNonDeferred or not IsDeferredNow(t)) then
					local cand, legTime, legTp
					if t.candidates then
						local aw = (t.kind == "buy") and 0.65 or 0.30
						cand, legTime, legTp = PickBestCandidate(curPt, t.candidates, t.anchorPos, teleports, aw, usedTeleports)
					else
						legTime, legTp = BestLegTime(curPt, t.pos, teleports, usedTeleports)
					end
					local resolvedPos = (cand and cand.pos) or t.pos
					-- Penalize leaving the current zone while unlocked tasks remain here
					-- by adding the estimated return travel cost back to curPt.
					local returnPenalty = 0
					if hasSameZoneTask and curPt and curPt.map and resolvedPos and resolvedPos.map and resolvedPos.map ~= curPt.map then
						local retUsed = usedTeleports
						if legTp and (legTp.cd or 0) > 0 and legTp.key then
							retUsed = {}
							for k, v in pairs(usedTeleports) do retUsed[k] = v end
							retUsed[legTp.key] = true
						end
						returnPenalty = BestLegTime(resolvedPos, curPt, teleports, retUsed)
					end
					-- Penalize grinding an objective if an unlocked in-zone quest sharing the same
					-- spot hasn't been picked up yet (prevents grinding the same mobs twice).
					local overlapPenalty = 0
					local oList = overlapPickups[t]
					if oList and curPt and curPt.map then
						for _, p in ipairs(oList) do
							if not p.done and IsTaskUnlocked(p) and not (p.questID and deferred[p.questID])
								and p.pos and p.pos.map == curPt.map then
								overlapPenalty = 300
								break
							end
						end
					end
					-- Pure travel/penalty score so fixed workSecs never distorts ordering;
					-- prefer same-zone pickups (grab quests on the way) and turn-ins.
					local score = legTime + returnPenalty + overlapPenalty
					if curPt and resolvedPos and resolvedPos.map == curPt.map then
						if t.kind == "pickup" or t.kind == "chainPickup" then
							score = score - 25
						elseif t.kind == "turnin" or t.kind == "chainTurnin" then
							score = score - 10
						end
					end
					if score < bestScore then
						bestScore = score
						bestIdx = i
						bestCand = cand
						bestTp = legTp
					end
				end
			end
		end

		if not bestIdx then break end
		local chosen = tasks[bestIdx]
		chosen.done = true
		remaining = remaining - 1
		if bestTp and (bestTp.cd or 0) > 0 and bestTp.key then
			usedTeleports[bestTp.key] = true
		end

		if bestCand then
			chosen.map = bestCand.map
			chosen.x = bestCand.x
			chosen.y = bestCand.y
			chosen.pos = bestCand.pos
			chosen.zoneName = QRP.MapName(bestCand.map)
			chosen.npcName = bestCand.npcName or bestCand.label
		end

		orderedTasks[#orderedTasks + 1] = chosen
		if chosen.pos and not (chosen.isCompletedByPlayer or chosen.isOptionalLong or chosen.isOtherFaction) then
			curPt = chosen.pos
		end

		if chosen.kind == "pickup" or chosen.kind == "chainPickup" then
			pickupRemaining[chosen.questID] = 0
		elseif chosen.kind == "buy" or chosen.kind == "objective" or chosen.kind == "chainBuy" or chosen.kind == "chainObjective" then
			prereqRemaining[chosen.questID] = math.max(0, (prereqRemaining[chosen.questID] or 1) - 1)
		elseif chosen.kind == "turnin" or chosen.kind == "chainTurnin" then
			pendingTurnin[chosen.questID] = nil
			if chosen.kind == "turnin" and includeChains and chosen.hasChain and curPt then
			-- Find travel time to next unlocked selected task for chain-efficiency comparison
			local nextSelTravel = math.huge
			local hasRemainingInZone = false
			for _, t in ipairs(tasks) do
				if not t.done then
					if t.pos and t.pos.map == curPt.map then
						hasRemainingInZone = true
					elseif t.candidates then
						for _, c in ipairs(t.candidates) do
							if c.map == curPt.map then
								hasRemainingInZone = true
								break
							end
						end
					end
					local unlocked = (t.kind ~= "turnin") or ((prereqRemaining[t.questID] or 0) <= 0)
					if unlocked then
						local tPos = t.pos or (t.candidates and t.candidates[1] and t.candidates[1].pos)
						if tPos then
							local tt = BestLegTime(curPt, tPos, teleports, usedTeleports)
							if tt < nextSelTravel then nextSelTravel = tt end
						end
					end
				end
			end

			local followUps = QRP.QuestAnalyzer.GetChainFollowUps(chosen.questID, 3, excludeInstances)
			local chainPt = curPt
			for _, cq in ipairs(followUps) do
				local ok, cSteps, endPt, nextUsed, deferToTasks = EvaluateChainFollowUp(chainPt, cq, nextSelTravel, teleports, usedTeleports, hasRemainingInZone, prepItemSet, activeZones)
				if not ok then break end
				chainCount = chainCount + 1
				if deferToTasks then
					local pCount = 0
					local oCount = 0
					for _, cs in ipairs(cSteps) do
						cs.prereqQuestIDs = { chosen.questID }
						if cs.kind == "chainPickup" then
							pCount = pCount + 1
						elseif cs.kind == "chainObjective" or cs.kind == "chainBuy" then
							oCount = oCount + 1
						elseif cs.kind == "chainTurnin" then
							pendingTurnin[cq.questID] = true
						end
						tasks[#tasks + 1] = cs
						remaining = remaining + 1
					end
					pickupRemaining[cq.questID] = pCount
					prereqRemaining[cq.questID] = oCount
					break
				else
					if nextUsed then usedTeleports = nextUsed end
					for _, cs in ipairs(cSteps) do
						cs.prereqQuestIDs = { chosen.questID }
						orderedTasks[#orderedTasks + 1] = cs
					end
					chainPt = endPt
					curPt = endPt
				end
			end
			end
		end
	end

	-- Dependency-safe local relocate optimization within same-zone blocks to eliminate backtracking
	if #orderedTasks - #prepTasks >= 3 and #orderedTasks <= 80 then
		local function TaskRank(kind)
			if kind == "pickup" or kind == "chainPickup" then return 1 end
			if kind == "buy" or kind == "objective" or kind == "chainBuy" or kind == "chainObjective" or kind == "book" then return 2 end
			if kind == "turnin" or kind == "chainTurnin" then return 3 end
			return 0
		end

		local function MustPrecede(a, b)
			if a.questID and b.questID and a.questID == b.questID then
				if TaskRank(a.kind) < TaskRank(b.kind) then return true end
			end
			if b.prereqQuestIDs and a.questID and (a.kind == "turnin" or a.kind == "chainTurnin") then
				for _, pid in ipairs(b.prereqQuestIDs) do
					if pid == a.questID then return true end
				end
			end
			local oList = overlapPickups[b]
			if oList then
				for _, p in ipairs(oList) do
					if p == a then return true end
				end
			end
			local aDef = a.questID and deferred[a.questID]
			local bDef = b.questID and deferred[b.questID]
			if (not aDef) and bDef then return true end
			return false
		end

		local function SegTime(p1, p2)
			if not (p1 and p2) then return 0 end
			return QRP.Travel.Time(p1, p2)
		end

		local minIdx = #prepTasks + 1
		for _ = 1, 8 do
			local improved = false
			local n = #orderedTasks
			for i = minIdx, n do
				local ti = orderedTasks[i]
				if ti.pos and ti.pos.map then
					local mapID = ti.pos.map
					local bestJ, bestDelta = nil, -2.0
					local pPrevI
					if i == 1 then pPrevI = startPt else pPrevI = orderedTasks[i - 1].pos end
					local pNextI = (i < n) and orderedTasks[i + 1].pos or nil

					-- Try moving i earlier (j < i)
					for j = i - 1, minIdx, -1 do
						local tk = orderedTasks[j]
						if not (tk.pos and tk.pos.map == mapID) then break end
						if MustPrecede(tk, ti) then break end
						local pPrevJ
						if j == 1 then pPrevJ = startPt else pPrevJ = orderedTasks[j - 1].pos end
						local oldCost, newCost
						if j == i - 1 then
							oldCost = SegTime(pPrevJ, tk.pos) + SegTime(tk.pos, ti.pos) + SegTime(ti.pos, pNextI)
							newCost = SegTime(pPrevJ, ti.pos) + SegTime(ti.pos, tk.pos) + SegTime(tk.pos, pNextI)
						else
							oldCost = SegTime(pPrevJ, tk.pos) + SegTime(pPrevI, ti.pos) + SegTime(ti.pos, pNextI)
							newCost = SegTime(pPrevJ, ti.pos) + SegTime(ti.pos, tk.pos) + SegTime(pPrevI, pNextI)
						end
						local delta = newCost - oldCost
						if delta < bestDelta then
							bestDelta = delta
							bestJ = j
						end
					end

					-- Try moving i later (j > i)
					for j = i + 1, n do
						local tk = orderedTasks[j]
						if not (tk.pos and tk.pos.map == mapID) then break end
						if MustPrecede(ti, tk) then break end
						local pNextJ = (j < n) and orderedTasks[j + 1].pos or nil
						local oldCost, newCost
						if j == i + 1 then
							oldCost = SegTime(pPrevI, ti.pos) + SegTime(ti.pos, tk.pos) + SegTime(tk.pos, pNextJ)
							newCost = SegTime(pPrevI, tk.pos) + SegTime(tk.pos, ti.pos) + SegTime(ti.pos, pNextJ)
						else
							oldCost = SegTime(pPrevI, ti.pos) + SegTime(ti.pos, pNextI) + SegTime(tk.pos, pNextJ)
							newCost = SegTime(pPrevI, pNextI) + SegTime(tk.pos, ti.pos) + SegTime(ti.pos, pNextJ)
						end
						local delta = newCost - oldCost
						if delta < bestDelta then
							bestDelta = delta
							bestJ = j
						end
					end

					if bestJ then
						table.remove(orderedTasks, i)
						table.insert(orderedTasks, bestJ, ti)
						improved = true
						break
					end
				end
			end
			if not improved then break end
		end
	end

	-- Post-ordering same-zone spawn refinement: now that each task's prev/next stops are known,
	-- re-pick the spawn candidate that minimizes travel(prev -> spawn) + travel(spawn -> next).
	for i = #prepTasks + 1, #orderedTasks do
		local ti = orderedTasks[i]
		if ti.kind == "objective" and ti.candidates and #ti.candidates > 1 and ti.map then
			local prevPos
			if i == 1 then prevPos = startPt else prevPos = orderedTasks[i - 1].pos end
			local nextPos = (i < #orderedTasks) and orderedTasks[i + 1].pos or nil
			if prevPos or nextPos then
				local bestC = nil
				local bestCost = math.huge
				for _, c in ipairs(ti.candidates) do
					if c.pos and c.map == ti.map then
						local cost = (prevPos and QRP.Travel.Time(prevPos, c.pos) or 0)
							+ (nextPos and QRP.Travel.Time(c.pos, nextPos) or 0)
						if cost < bestCost then
							bestCost = cost
							bestC = c
						end
					end
				end
				if bestC then
					ti.map = bestC.map
					ti.x = bestC.x
					ti.y = bestC.y
					ti.pos = bestC.pos
					ti.zoneName = QRP.MapName(bestC.map)
					ti.npcName = bestC.npcName or bestC.label or ti.npcName
				end
			end
		end
	end

	-- Check if grabbing any unknown flight point along the way strictly saves total route time.
	-- Skip on large dungeon prep routes (25+ steps) to avoid UI lag spikes.
	if #orderedTasks >= 2 and #orderedTasks <= 25 and not (QRP.db and QRP.db.assumeAllFlights) then
		local function SimRouteTime(taskList, tempSet)
			local t = 0
			local p = startPt
			local simUsed = {}
			QRP.Travel.SetTempKnownFlights(nil)
			for _, tk in ipairs(taskList) do
				if tk.kind == "flightPickup" and tk.fpID then
					tempSet[tk.fpID] = true
					QRP.Travel.SetTempKnownFlights(tempSet)
				end
				if p and tk.pos then
					local lt, tp = BestLegTime(p, tk.pos, teleports, simUsed)
					if tp and (tp.cd or 0) > 0 and tp.key then simUsed[tp.key] = true end
					t = t + lt
				end
				t = t + (tk.workSecs or 15)
				if tk.pos then p = tk.pos end
			end
			QRP.Travel.SetTempKnownFlights(nil)
			return t
		end

		local zoneSet = {}
		if startPt and startPt.map then zoneSet[startPt.map] = true end
		for _, tk in ipairs(orderedTasks) do
			if tk.map then zoneSet[tk.map] = true end
		end

		local unknownFlights = QRP.Travel.UnknownFactionFlights()
		local candidates = {}
		for _, fp in ipairs(unknownFlights) do
			if not skippedOpt["fp:" .. tostring(fp.fpID)] then
				if zoneSet[fp.map] then
					candidates[#candidates + 1] = fp
				else
					for _, tk in ipairs(orderedTasks) do
						if tk.pos and tk.pos.inst == fp.pos.inst and QRP.Travel.Time(tk.pos, fp.pos) <= 180 then
							candidates[#candidates + 1] = fp
							break
						end
					end
				end
			end
		end

		local activeTemp = {}
		local baseTime = SimRouteTime(orderedTasks, {})
		for _, fp in ipairs(candidates) do
			local bestPos, bestNewTime = nil, baseTime
			local bestNearbyPos, bestDetour = nil, 241
			for ins = 1, #orderedTasks + 1 do
				local prevPt
				if ins == 1 then prevPt = startPt else prevPt = orderedTasks[ins - 1].pos end
				if prevPt and prevPt.inst == fp.pos.inst then
					local nextTk = orderedTasks[ins]
					local toFp = QRP.Travel.Time(prevPt, fp.pos)
					if (prevPt.map == fp.map) or (nextTk and nextTk.map == fp.map) or (toFp <= 180) then
						local testList = {}
						for k = 1, ins - 1 do testList[#testList + 1] = orderedTasks[k] end
						testList[#testList + 1] = {
							kind = "flightPickup",
							fpID = fp.fpID,
							title = fp.name,
							map = fp.map,
							x = fp.x,
							y = fp.y,
							pos = fp.pos,
							zoneName = QRP.MapName(fp.map),
							workSecs = 10,
						}
						for k = ins, #orderedTasks do testList[#testList + 1] = orderedTasks[k] end

						local testTemp = {}
						for k, v in pairs(activeTemp) do testTemp[k] = v end
						local nt = SimRouteTime(testList, testTemp)
						if nt + 15 < bestNewTime then
							bestNewTime = nt
							bestPos = ins
						elseif toFp <= 180 then
							-- Also grab if it's a reasonable detour (<= 240s) right next to a stop (including cross-border)
							local nextPt = nextTk and nextTk.pos
							local baseLeg = nextPt and QRP.Travel.Time(prevPt, nextPt) or 0
							local viaFp = toFp + (nextPt and QRP.Travel.Time(fp.pos, nextPt) or toFp)
							local detour = viaFp - baseLeg
							if detour <= 240 and detour < bestDetour then
								bestDetour = detour
								bestNearbyPos = ins
							end
						end
					end
				end
			end
			if bestPos then
				local saved = math.floor(baseTime - bestNewTime + 0.5)
				table.insert(orderedTasks, bestPos, {
					kind = "flightPickup",
					fpID = fp.fpID,
					title = fp.name,
					savedSecs = saved,
					map = fp.map,
					x = fp.x,
					y = fp.y,
					pos = fp.pos,
					zoneName = QRP.MapName(fp.map),
					workSecs = 10,
				})
				activeTemp[fp.fpID] = true
				baseTime = bestNewTime
			elseif bestNearbyPos and (QRP.db == nil or QRP.db.includeNearbyFlights ~= false) then
				table.insert(orderedTasks, bestNearbyPos, {
					kind = "flightPickup",
					fpID = fp.fpID,
					title = fp.name,
					nearby = true,
					detourSecs = math.max(5, math.floor(bestDetour + 10 + 0.5)),
					map = fp.map,
					x = fp.x,
					y = fp.y,
					pos = fp.pos,
					zoneName = QRP.MapName(fp.map),
					workSecs = 10,
				})
				activeTemp[fp.fpID] = true
			end
		end
	end

	-- Expand orderedTasks into concrete navigation + action steps
	local steps = {}
	local totalTravel = 0
	local totalWork = 0
	local navPt = startPt
	if activeFlight and activeFlight.pos then
		local curPlayerPt = QRP.Travel.PlayerPoint and QRP.Travel.PlayerPoint() or nil
		local remDist = (curPlayerPt and QRP.Travel.Distance and QRP.Travel.Distance(curPlayerPt, activeFlight.pos)) or 0
		local remSecs = (remDist and remDist < math.huge and remDist > 0) and math.max(5, math.floor(remDist / 20.5 + 0.5)) or 10
		steps[#steps + 1] = {
			kind = "fly",
			map = activeFlight.map,
			x = activeFlight.x,
			y = activeFlight.y,
			destMap = activeFlight.map,
			destX = activeFlight.x,
			destY = activeFlight.y,
			destName = activeFlight.name,
			zoneName = QRP.MapName(activeFlight.map),
			label = "Flying to " .. (activeFlight.name or "Destination"),
			secs = remSecs,
			inFlight = true,
		}
		totalTravel = totalTravel + remSecs
	end
	local expandTemp = {}
	local expandUsed = {}
	QRP.Travel.SetTempKnownFlights(nil)

	for _, task in ipairs(orderedTasks) do
		local isSkippableRef = task.isCompletedByPlayer or task.isOptionalLong or task.isOtherFaction
		if navPt and task.pos and not viewingOtherFactionDungeon and not isSkippableRef then
			local legTime, tp = BestLegTime(navPt, task.pos, teleports, expandUsed)
			if tp then
				if (tp.cd or 0) > 0 and tp.key then expandUsed[tp.key] = true end
				steps[#steps + 1] = {
					kind = tp.kind,
					map = tp.dest.map,
					x = tp.dest.x,
					y = tp.dest.y,
					label = tp.name,
					secs = tp.cast or 15,
				}
				totalTravel = totalTravel + (tp.cast or 15)
				navPt = tp.dest
			end

			local travelSteps, segSecs = QRP.Travel.Steps(navPt, task.pos)
			for _, ts in ipairs(travelSteps or {}) do
				ts.label = ts.label or (ts.kind == "fly" and ("Fly to " .. (ts.destName or ""))) or "Travel"
				steps[#steps + 1] = ts
			end
			totalTravel = totalTravel + (segSecs or 0)
		end

		if task.kind == "flightPickup" and task.fpID then
			expandTemp[task.fpID] = true
			QRP.Travel.SetTempKnownFlights(expandTemp)
		end

		local fTag = QRP.FormatFactionTag and QRP.FormatFactionTag(task.factionTag) or ""
		local label
		if task.kind == "pickup" then
			if task.isCompletedByPlayer then
				label = string.format("[Done] %s%s%s", task.title, fTag, task.npcName and (" (" .. task.npcName .. ")") or "")
			elseif task.isOptionalLong then
				label = string.format("[Optional] %s%s%s", task.title, fTag, task.npcName and (" (" .. task.npcName .. ")") or "")
			else
				label = string.format("Pick up: %s%s%s", task.title, fTag, task.npcName and (" (" .. task.npcName .. ")") or "")
			end
		elseif task.kind == "buy" then
			label = string.format("Buy %s x%d (%s)", task.itemName or "Item", task.rem or 1, task.npcName or "Vendor")
		elseif task.kind == "objective" then
			label = string.format("%s%s: %s", task.title, fTag, task.objText or "Complete objective")
		elseif task.kind == "turnin" then
			label = string.format("Turn in: %s%s%s", task.title, fTag, task.npcName and (" (" .. task.npcName .. ")") or "")
		elseif task.kind == "book" then
			label = string.format("[Book] %s", task.title or "Library Book")
		elseif task.kind == "flightPickup" then
			if task.nearby then
				label = string.format("[Optional] Grab Flight Point: %s (+%s)", task.title or "Flight Master", QRP.FormatTime(task.detourSecs or 10))
			else
				label = string.format("Grab Flight Point: %s (saves %s)", task.title or "Flight Master", QRP.FormatTime(task.savedSecs or 0))
			end
		elseif task.kind == "chainPickup" then
			label = string.format("[Chain +%d] Pick up: %s%s", task.chainDepth or 1, task.title, fTag)
		elseif task.kind == "chainBuy" then
			label = string.format("[Chain +%d] Buy %s (%s)", task.chainDepth or 1, task.itemName or "Item", task.npcName or "Vendor")
		elseif task.kind == "chainObjective" then
			label = string.format("[Chain +%d] %s%s: %s", task.chainDepth or 1, task.title, fTag, task.objText or "Objective")
		elseif task.kind == "chainTurnin" then
			label = string.format("[Chain +%d] Turn in: %s%s", task.chainDepth or 1, task.title, fTag)
		elseif task.kind == "bank" then
			label = string.format("Grab from Bank: %s", task.summary or "Quest items")
		elseif task.kind == "craft" then
			label = string.format("Craft before leaving: %s", task.summary or "Quest items")
		elseif task.kind == "ah" then
			label = string.format("AH Buy: %s", task.summary or "Quest items")
		end

		if task.isOptionalChain and (task.kind == "turnin" or task.kind == "objective" or task.kind == "buy" or task.kind == "pickup") then
			label = "[Optional] " .. label
		end

		local wSecs = task.workSecs or 15
		totalWork = totalWork + wSecs

		steps[#steps + 1] = {
			kind = task.kind,
			questID = task.questID,
			bookID = task.bookID,
			bookRef = task.bookRef,
			fpID = task.fpID,
			title = task.title,
			map = task.map,
			x = task.x,
			y = task.y,
			zoneName = task.zoneName or QRP.MapName(task.map),
			npcName = task.npcName,
			itemID = task.itemID,
			items = task.items,
			tip = task.tip,
			label = label,
			secs = wSecs,
			isChain = (task.chainDepth ~= nil),
			chainDepth = task.chainDepth,
			isCompletedByPlayer = task.isCompletedByPlayer,
			isOptionalLong = task.isOptionalLong,
			isOptionalChain = task.isOptionalChain,
			isOtherFaction = task.isOtherFaction,
		}
		if task.pos and not isSkippableRef then navPt = task.pos end
	end

	QRP.Travel.SetTempKnownFlights(nil)

	if QRP.charDB then
		QRP.charDB.route = steps
	end

	lastPlan = {
		steps = steps,
		travelTime = math.floor(totalTravel + 0.5),
		workTime = math.floor(totalWork + 0.5),
		totalTime = math.floor(totalTravel + totalWork + 0.5),
		questCount = selectedCount,
		chainCount = chainCount,
		bookCount = bookCount,
		craftItemCount = #craftItems,
		ahItemCount = #ahItems,
		targetZone = targetZone,
		speed = speed,
		speedLabel = speedLabel,
	}
	planDirty = false
	return lastPlan
end

function Planner.CurrentPlan()
	return Planner.Recompute(false)
end
