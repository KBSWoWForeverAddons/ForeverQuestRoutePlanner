-- Quest Route Planner: Main Planner Window (Quest Log selector + Planned Route view).
local _, QRP = ...

local UI = {}
QRP.PlannerWindow = UI

local WIN_W, WIN_H = 480, 520
local MIN_W, MIN_H = 430, 380
local MAX_W, MAX_H = 900, 900
local ROW_H = 36
local MAX_ROWS_POOL = 24

local frame
local listBoxFrame
local zoneMenuFrame
local dungeonMenuFrame
local exportFrame
local activeTab = "quests" -- "quests" or "route"
local searchQuery = ""
local scrollOffset = 0
local visibleRows = 7
local rowFrames = {}
local currentRows = {}

local function CreateBackdrop(f, bgAlpha)
	if not f.SetBackdrop then return end
	f:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	f:SetBackdropColor(0.06, 0.07, 0.10, bgAlpha or 0.94)
	f:SetBackdropBorderColor(0.35, 0.42, 0.55, 0.9)
end

local function BuildQuestRows(quests, isLogTab)
	local rows = {}
	local excl = QRP.db and QRP.db.excludeInstances
	local qLower = searchQuery:lower():gsub("^%s+", ""):gsub("%s+$", "")
	local playerPt = QRP.Travel.PlayerPoint()
	local shownIds = {}

	if isLogTab and QRP.charDB and QRP.charDB.manualQuests and next(QRP.charDB.manualQuests) and QRP.QuestAnalyzer and QRP.QuestAnalyzer.BuildQuestByID then
		local logSet = {}
		for _, q in ipairs(quests) do logSet[q.questID] = true end
		local manualList = {}
		for qid in pairs(QRP.charDB.manualQuests) do
			if not logSet[qid] then
				local desc = QRP.QuestAnalyzer.BuildQuestByID(qid)
				if desc then
					local matchesSearch = (qLower == "")
						or desc.title:lower():find(qLower, 1, true)
						or (desc.header and desc.header:lower():find(qLower, 1, true))
					if matchesSearch then
						manualList[#manualList + 1] = desc
					end
				end
			end
		end
		if #manualList > 0 then
			table.sort(manualList, function(a, b) return (a.title or "") < (b.title or "") end)
			rows[#rows + 1] = { mode = "header", title = "Added Quests (Not in Log)" }
			for _, mq in ipairs(manualList) do
				shownIds[mq.questID] = true
				rows[#rows + 1] = {
					mode = "quest",
					quest = mq,
					estSecs = QRP.RoutePlanner.EstimateQuestTime(mq, playerPt),
				}
			end
		end
	end

	local lastHeader = nil
	for _, q in ipairs(quests) do
		local hiddenByInstance = excl and (q.isDungeon or q.isRaid)
		local matchesSearch = (qLower == "")
			or q.title:lower():find(qLower, 1, true)
			or (q.header and q.header:lower():find(qLower, 1, true))

		if not hiddenByInstance and matchesSearch then
			shownIds[q.questID] = true
			if q.header ~= lastHeader then
				lastHeader = q.header
				rows[#rows + 1] = { mode = "header", title = q.header or "General" }
			end
			rows[#rows + 1] = {
				mode = "quest",
				quest = q,
				estSecs = QRP.RoutePlanner.EstimateQuestTime(q, playerPt),
			}
		end
	end

	if qLower ~= "" and QRP.QuestAnalyzer and QRP.QuestAnalyzer.SearchQuests then
		local dbResults, status = QRP.QuestAnalyzer.SearchQuests(qLower, 25)
		if status == "no_questie" then
			rows[#rows + 1] = { mode = "notice", title = "Questie is required to search quests outside your quest log." }
		elseif status == "loading" then
			rows[#rows + 1] = { mode = "notice", title = "Questie database is still loading..." }
		elseif status == "ok" and dbResults and #dbResults > 0 then
			local extra = {}
			for _, r in ipairs(dbResults) do
				if not shownIds[r.questID] then
					extra[#extra + 1] = r
				end
			end
			if #extra > 0 then
				rows[#rows + 1] = { mode = "header", title = "Not in Quest Log (Click to Add)" }
				for _, r in ipairs(extra) do
					rows[#rows + 1] = {
						mode = "quest",
						quest = r,
						estSecs = nil,
					}
				end
			end
		end
	end

	if qLower ~= "" and QRP.Data and QRP.Data.LibraryBooks then
		local bookMatches = {}
		for _, book in ipairs(QRP.Data.LibraryBooks) do
			local matched = (tostring(book.id) == qLower)
				or (book.name and book.name:lower():find(qLower, 1, true) ~= nil)
			if not matched and book.aliases then
				for _, alias in ipairs(book.aliases) do
					if alias:lower():find(qLower, 1, true) then
						matched = true
						break
					end
				end
			end
			if matched then
				bookMatches[#bookMatches + 1] = book
			end
		end
		if #bookMatches > 0 then
			rows[#rows + 1] = { mode = "header", title = "Library Books (Click to Add)" }
			for _, book in ipairs(bookMatches) do
				rows[#rows + 1] = { mode = "book", book = book }
			end
		end
	end

	return rows
end

local function BuildRouteRows(plan)
	local rows = {}
	local cum = 0
	for i, s in ipairs(plan.steps or {}) do
		cum = cum + (s.secs or 0)
		rows[#rows + 1] = {
			mode = "step",
			index = i,
			step = s,
			cumSecs = cum,
		}
	end
	return rows
end

local function ClearSearch()
	searchQuery = ""
	scrollOffset = 0
	if frame and frame.searchBox then
		frame.searchBox:SetText("")
		frame.searchBox:ClearFocus()
		if frame.searchBox.placeholder then
			frame.searchBox.placeholder:Show()
		end
	end
	if frame and frame.searchClearBtn then
		frame.searchClearBtn:Hide()
	end
end

local function PauseActiveRoute()
	if QRP.charDB then QRP.charDB.routeStarted = false end
	if QRP.RouteGuide and QRP.RouteGuide.Hide then QRP.RouteGuide.Hide() end
end

local function UpdateTabButtons()
	if not frame then return end
	frame.tabQuests:UnlockHighlight()
	if frame.tabAvail then frame.tabAvail:UnlockHighlight() end
	frame.tabRoute:UnlockHighlight()
	if activeTab == "quests" then
		frame.tabQuests:LockHighlight()
	elseif activeTab == "avail" and frame.tabAvail then
		frame.tabAvail:LockHighlight()
	else
		frame.tabRoute:LockHighlight()
	end
end

local function EnsureRowFrame(i)
	if rowFrames[i] then return rowFrames[i] end
	local rf = CreateFrame("Button", nil, listBoxFrame)
	rf:SetHeight(ROW_H)

	rf.bg = rf:CreateTexture(nil, "BACKGROUND")
	rf.bg:SetAllPoints()

	local function ToggleQuestRow(rfData, desiredState)
		if not (rfData and rfData.mode == "quest" and rfData.quest) then return true end
		local q = rfData.quest
		local qid = q.questID
		if desiredState and q.isDbResult then
			local ok, info = QRP.RoutePlanner.AddManualQuest(qid)
			if not ok then
				QRP.Print("Could not add \"%s\": %s", q.title or ("Quest #" .. tostring(qid)), tostring(info or "unknown error"))
				return false
			end
			PauseActiveRoute()
			ClearSearch()
			QRP.ScheduleRecompute(0.01)
			return true
		end
		PauseActiveRoute()
		QRP.RoutePlanner.SetSelected(qid, desiredState)
		QRP.ScheduleRecompute(0.01)
		return true
	end

	local function ToggleBookRow(rfData, desiredState)
		if not (rfData and rfData.mode == "book" and rfData.book) then return true end
		local book = rfData.book
		if desiredState then
			local ok, info = QRP.RoutePlanner.AddManualBook(book.id)
			if not ok then
				QRP.Print("Could not add \"%s\": %s", book.name or ("Book #" .. tostring(book.id)), tostring(info or "unknown error"))
				return false
			end
			PauseActiveRoute()
			ClearSearch()
			QRP.ScheduleRecompute(0.01)
			return true
		end
		if QRP.charDB and QRP.charDB.manualBooks then
			QRP.charDB.manualBooks[book.id] = nil
		end
		if QRP.RoutePlanner and QRP.RoutePlanner.InvalidateCache then
			QRP.RoutePlanner.InvalidateCache()
		end
		PauseActiveRoute()
		QRP.ScheduleRecompute(0.01)
		return true
	end

	rf.check = CreateFrame("CheckButton", nil, rf, "UICheckButtonTemplate")
	rf.check:SetSize(22, 22)
	rf.check:SetPoint("LEFT", rf, "LEFT", 6, 0)
	rf.check:SetScript("OnClick", function(self)
		if rf.data and rf.data.mode == "quest" then
			local ok = ToggleQuestRow(rf.data, self:GetChecked() and true or false)
			if not ok then
				self:SetChecked(false)
			end
		elseif rf.data and rf.data.mode == "book" then
			local ok = ToggleBookRow(rf.data, self:GetChecked() and true or false)
			if not ok then
				self:SetChecked(false)
			end
		end
	end)

	rf.title = rf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	rf.title:SetJustifyH("LEFT")
	rf.title:SetWordWrap(true)
	rf.title:SetPoint("RIGHT", rf, "RIGHT", -130, 0)

	rf.sub = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	rf.sub:SetJustifyH("LEFT")
	rf.sub:SetWordWrap(false)
	rf.sub:SetPoint("TOPLEFT", rf.title, "BOTTOMLEFT", 0, -2)
	rf.sub:SetPoint("RIGHT", rf, "RIGHT", -130, 0)

	rf.badge = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	rf.badge:SetPoint("RIGHT", rf, "RIGHT", -72, 6)
	rf.badge:SetJustifyH("RIGHT")

	rf.rightText = rf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	rf.rightText:SetPoint("RIGHT", rf, "RIGHT", -8, 0)
	rf.rightText:SetJustifyH("RIGHT")

	rf:SetScript("OnClick", function()
		if rf.data and rf.data.mode == "quest" then
			local qid = rf.data.quest.questID
			local desired = not QRP.RoutePlanner.IsSelected(qid)
			local ok = ToggleQuestRow(rf.data, desired)
			if not ok and rf.check then
				rf.check:SetChecked(false)
			end
		elseif rf.data and rf.data.mode == "book" then
			local bid = rf.data.book.id
			local selected = QRP.charDB and QRP.charDB.manualBooks and QRP.charDB.manualBooks[bid] == true
			local ok = ToggleBookRow(rf.data, not selected)
			if not ok and rf.check then
				rf.check:SetChecked(false)
			end
		end
	end)

	rf:SetScript("OnEnter", function(self)
		if rf.data and rf.data.mode == "step" and rf.data.step and rf.data.step.tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(rf.data.step.label or "Step Details", 1, 0.82, 0)
			for line in (rf.data.step.tip .. "\n"):gmatch("([^\n]*)\n") do
				if line ~= "" then
					GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true)
				end
			end
			GameTooltip:Show()
		end
	end)
	rf:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	rowFrames[i] = rf
	return rf
end

local function UpdateVisibleRowCount()
	if not listBoxFrame then return end
	local h = listBoxFrame:GetHeight() or 260
	visibleRows = math.max(1, math.min(MAX_ROWS_POOL, math.floor((h - 10) / (ROW_H + 2))))
end

local function RenderRows()
	if not frame then return end
	UpdateVisibleRowCount()
	local total = #currentRows
	local maxOff = math.max(0, total - math.max(1, visibleRows))
	if scrollOffset > maxOff then scrollOffset = maxOff end
	if scrollOffset < 0 then scrollOffset = 0 end

	local availH = math.max(ROW_H, (listBoxFrame:GetHeight() or 260) - 12)
	local rowW = math.max(200, (listBoxFrame:GetWidth() or 456) - 12)
	local usedH = 0
	local shownCount = 0

	for i = 1, MAX_ROWS_POOL do
		local rf = rowFrames[i]
		local data = currentRows[scrollOffset + i]
		if not data then
			if rf then rf:Hide() end
		else
			rf = EnsureRowFrame(i)
			rf:ClearAllPoints()
			rf:SetPoint("TOPLEFT", listBoxFrame, "TOPLEFT", 6, -6 - usedH)
			rf:SetPoint("TOPRIGHT", listBoxFrame, "TOPRIGHT", -6, -6 - usedH)
			rf:Show()
			rf.data = data

			local rowH = ROW_H
			local subText = ""
			if data.mode == "header" then
				rf.check:Hide()
				rf.bg:SetColorTexture(0.14, 0.18, 0.26, 0.75)
				rf.title:ClearAllPoints()
				rf.title:SetPoint("LEFT", rf, "LEFT", 10, 0)
				rf.title:SetPoint("RIGHT", rf, "RIGHT", -10, 0)
				rf.title:SetText("|cff88ccff" .. data.title .. "|r")
				rf.sub:SetText("")
				rf.rightText:SetText("")
				rf.badge:SetText("")
			elseif data.mode == "notice" then
				rf.check:Hide()
				rf.bg:SetColorTexture(0.10, 0.11, 0.14, 0.55)
				rf.title:ClearAllPoints()
				rf.title:SetPoint("LEFT", rf, "LEFT", 10, 0)
				rf.title:SetPoint("RIGHT", rf, "RIGHT", -10, 0)
				rf.title:SetText("|cffaaaaaa" .. (data.title or "") .. "|r")
				rf.sub:SetText("")
				rf.rightText:SetText("")
				rf.badge:SetText("")
			elseif data.mode == "quest" then
				local q = data.quest
				local selected = QRP.RoutePlanner.IsSelected(q.questID)
				rf.check:Show()
				rf.check:SetChecked(selected)
				rf.bg:SetColorTexture(selected and 0.10 or 0.08, selected and 0.22 or 0.09, selected and 0.16 or 0.12, 0.75)
				rf.title:ClearAllPoints()
				rf.title:SetPoint("TOPLEFT", rf, "TOPLEFT", 34, -5)
				rf.title:SetPoint("TOPRIGHT", rf, "TOPRIGHT", -155, -5)
				rf.title:SetWidth(math.max(80, rowW - 189))
				rf.sub:ClearAllPoints()
				rf.sub:SetPoint("TOPLEFT", rf.title, "BOTTOMLEFT", 0, -2)
				rf.sub:SetPoint("RIGHT", rf, "RIGHT", -155, 0)

				local lvlStr = (q.level and q.level > 0) and ("|cffaaaaaa[" .. q.level .. "]|r ") or ""
				local fTag = (QRP.FormatFactionTag and QRP.FormatFactionTag(q.factionTag)) or ""
				rf.title:SetText(lvlStr .. q.title .. fTag)

				-- Status subtitle & badge
				local badge = ""
				local sub = ""
				if q.isComplete then
					badge = "|cff33ff66Ready|r"
					sub = q.turnIn and ("Turn in: " .. (q.turnIn.zoneName or "")) or "Ready to turn in"
				elseif q.isManual then
					badge = "|cff33ffaaAdded|r"
					sub = q.starterName and ("Pick up: " .. q.starterName) or (q.header or "Added from Quest DB")
				elseif q.isDbResult then
					if q.isCompleted then
						badge = "|cff888888Completed|r"
						sub = (q.header or "Quest Database") .. " - Already completed"
					elseif q.isAvailable then
						badge = "|cff66ccffAvailable|r"
						sub = (q.header or "Quest Database") .. " - Click to add to route"
					elseif q.isDungeon or q.isRaid then
						badge = "|cffcc66ff" .. (q.isRaid and "Raid" or "Dungeon") .. "|r"
						sub = (q.header or "Quest Database") .. " - Click to add to route"
					else
						badge = "|cffaaaaaaNot in Log|r"
						sub = (q.header or "Quest Database") .. " - Click to add to route"
					end
				elseif q.isAvailable then
					badge = "|cff66ccffAvailable|r"
					sub = q.starterName and ("Pick up: " .. q.starterName) or "Pick up from map"
				elseif q.vendorReady then
					badge = "|cff33ddffVendor Buy|r"
					local obj = q.objectives and q.objectives[1]
					sub = obj and ("Buy " .. (obj.itemName or "item") .. " x" .. (obj.rem or 1)) or "Buy from vendor"
				elseif q.isDungeon or q.isRaid then
					badge = "|cffcc66ff" .. (q.isRaid and "Raid" or "Dungeon") .. "|r"
					sub = (q.objectives and q.objectives[1] and q.objectives[1].text) or ""
				else
					badge = "|cffffcc33In Progress|r"
					if q.objectives and #q.objectives > 0 then
						sub = q.objectives[1].text or ""
						if #q.objectives > 1 then
							sub = sub .. string.format(" (+%d more)", #q.objectives - 1)
						end
					end
				end

				if q.hasChain then
					badge = badge .. " |cffffaa33+Chain|r"
				end

				subText = sub
				rf.sub:SetText("|cffbbbbbb" .. sub .. "|r")
				rf.badge:SetText(badge)
				rf.rightText:SetText(data.estSecs and ("~" .. QRP.FormatTime(data.estSecs)) or "--")
				local titleH = rf.title:GetStringHeight() or 12
				local subH = (subText ~= "") and (rf.sub:GetStringHeight() or 10) or 0
				rowH = math.max(ROW_H, math.ceil(titleH + subH + 14))
			elseif data.mode == "book" then
				local book = data.book
				local selected = QRP.charDB and QRP.charDB.manualBooks and QRP.charDB.manualBooks[book.id] == true
				local collected = QRP.LibraryBooks and QRP.LibraryBooks.IsBookCollectedOrTurnedIn and QRP.LibraryBooks.IsBookCollectedOrTurnedIn(book)
				rf.check:Show()
				rf.check:SetChecked(selected and true or false)
				rf.bg:SetColorTexture(selected and 0.10 or 0.08, selected and 0.22 or 0.09, selected and 0.16 or 0.12, 0.75)
				rf.title:ClearAllPoints()
				rf.title:SetPoint("TOPLEFT", rf, "TOPLEFT", 34, -5)
				rf.title:SetPoint("TOPRIGHT", rf, "TOPRIGHT", -155, -5)
				rf.title:SetWidth(math.max(80, rowW - 189))
				rf.sub:ClearAllPoints()
				rf.sub:SetPoint("TOPLEFT", rf.title, "BOTTOMLEFT", 0, -2)
				rf.sub:SetPoint("RIGHT", rf, "RIGHT", -155, 0)

				rf.title:SetText("|cffe099ff[Book]|r " .. (book.name or ("Book #" .. tostring(book.id))))
				local zone = book.zone or QRP.MapName(book.mapID)
				local badge, sub
				if selected then
					badge = "|cff33ffaaAdded|r"
					sub = zone .. " - In route"
				elseif collected then
					badge = "|cff888888Collected|r"
					sub = zone .. " - Already collected"
				else
					badge = "|cffe099ffBook|r"
					sub = zone .. " - Click to add to route"
				end
				subText = sub
				rf.sub:SetText("|cffbbbbbb" .. sub .. "|r")
				rf.badge:SetText(badge)
				rf.rightText:SetText("--")
				local titleH = rf.title:GetStringHeight() or 12
				local subH = (subText ~= "") and (rf.sub:GetStringHeight() or 10) or 0
				rowH = math.max(ROW_H, math.ceil(titleH + subH + 14))
			elseif data.mode == "step" then
				local s = data.step
				rf.check:Hide()
				local isChain = s.isChain
				rf.bg:SetColorTexture(isChain and 0.16 or 0.09, isChain and 0.14 or 0.10, isChain and 0.08 or 0.14, 0.75)
				rf.title:ClearAllPoints()
				rf.title:SetPoint("TOPLEFT", rf, "TOPLEFT", 10, -5)
				rf.title:SetPoint("TOPRIGHT", rf, "TOPRIGHT", -130, -5)
				rf.title:SetWidth(math.max(80, rowW - 140))
				rf.sub:ClearAllPoints()
				rf.sub:SetPoint("TOPLEFT", rf.title, "BOTTOMLEFT", 0, -2)
				rf.sub:SetPoint("RIGHT", rf, "RIGHT", -130, 0)

				local kindColor = "|cffffffff"
				if s.isCompletedByPlayer then
					kindColor = "|cff777777"
				elseif s.isOptionalLong then
					kindColor = "|cffffaa55"
				elseif s.kind == "fly" or s.kind == "boat" or s.kind == "zeppelin" or s.kind == "road" then
					kindColor = "|cff99bbff"
				elseif s.kind == "hearth" or s.kind == "teleport" then
					kindColor = "|cffcc88ff"
				elseif s.kind == "buy" or s.kind == "chainBuy" then
					kindColor = "|cff33ddff"
				elseif s.kind == "ah" then
					kindColor = "|cffff9933"
				elseif s.kind == "bank" then
					kindColor = "|cff66ddff"
				elseif s.kind == "craft" then
					kindColor = "|cff66ff99"
				elseif s.kind == "turnin" or s.kind == "chainTurnin" then
					kindColor = "|cff33ff66"
				elseif s.kind == "pickup" then
					kindColor = "|cffffdd44"
				elseif s.kind == "book" then
					kindColor = "|cffe099ff"
				elseif s.kind == "flightPickup" then
					kindColor = "|cff66ddff"
				elseif s.kind == "chainPickup" or s.kind == "chainObjective" then
					kindColor = "|cffffcc44"
				end

				rf.title:SetText(string.format("%d. %s%s|r", data.index, kindColor, s.label or s.kind))
				local coordStr = (s.x and s.y) and string.format(" (%.1f, %.1f)", s.x, s.y) or ""
				local zLabel = (s.map == 1416 and s.x and s.y) and QRP.MapName(s.map, s.x, s.y) or (s.zoneName or QRP.MapName(s.map))
				subText = zLabel .. coordStr
				rf.sub:SetText("|cff999999" .. subText .. "|r")
				rf.badge:SetText("")
				rf.rightText:SetText(string.format("%s  |cff888888[%s]|r", QRP.FormatTime(s.secs), QRP.FormatTime(data.cumSecs)))
				local titleH = rf.title:GetStringHeight() or 12
				local subH = (subText ~= "") and (rf.sub:GetStringHeight() or 10) or 0
				rowH = math.max(ROW_H, math.ceil(titleH + subH + 14))
			end

			if shownCount > 0 and (usedH + rowH) > availH then
				rf:Hide()
				for j = i + 1, #rowFrames do
					rowFrames[j]:Hide()
				end
				break
			end
			rf:SetHeight(rowH)
			usedH = usedH + rowH + 2
			shownCount = shownCount + 1
		end
	end

	if frame.scrollLabel then
		if total > shownCount or scrollOffset > 0 then
			frame.scrollLabel:SetText(string.format("Showing %d-%d of %d", scrollOffset + 1, math.min(total, scrollOffset + shownCount), total))
		else
			frame.scrollLabel:SetText(string.format("%d items", total))
		end
	end
end

function UI.Refresh()
	if not (frame and frame:IsShown()) then return end

	local quests = QRP.QuestAnalyzer.ScanQuestLog()
	local plan = QRP.RoutePlanner.CurrentPlan()

	local speedStr = plan.speedLabel or "On foot"
	local chainStr = (plan.chainCount and plan.chainCount > 0) and string.format(" (+%d chain)", plan.chainCount) or ""
	local bookStr = (plan.bookCount and plan.bookCount > 0) and string.format(" (+%d books)", plan.bookCount) or ""
	frame.summaryText:SetText(string.format(
		"Selected: |cffffffff%d|r%s%s   |   Est. Total: |cff33ff66%s|r",
		plan.questCount or 0, chainStr, bookStr, QRP.FormatTime(plan.totalTime)
	))
	if frame.speedText then
		local freshTag = QRP.freshPreview and "   |cff66ddff[Fresh Preview]|r" or ""
		frame.speedText:SetText(string.format(
			"Speed: |cff66ccff%s (%.1f yd/s)|r%s",
			speedStr, plan.speed or 7.0, freshTag
		))
	end

	if frame.chkChains then frame.chkChains:SetChecked(QRP.db == nil or QRP.db.includeChains ~= false) end
	if frame.chkOptChains then frame.chkOptChains:SetChecked(QRP.db ~= nil and QRP.db.includeOptionalChains == true) end
	if frame.chkFresh then frame.chkFresh:SetChecked(QRP.freshPreview == true) end
	if frame.chkBooks then frame.chkBooks:SetChecked(QRP.db == nil or QRP.db.includeLibraryBooks ~= false) end
	if frame.chkInstances then frame.chkInstances:SetChecked(QRP.db == nil or QRP.db.excludeInstances ~= false) end
	if frame.chkTownPrep then frame.chkTownPrep:SetChecked(QRP.db == nil or QRP.db.includeTownPrep ~= false) end
	if frame.btnZone then
		local tz = QRP.charDB and QRP.charDB.targetZone
		if tz then
			frame.btnZone:SetText("Zone: " .. QRP.MapName(tz))
		else
			frame.btnZone:SetText("Zone Plan...")
		end
		local zw = (frame.btnZone:GetTextWidth() or 100) + 26
		frame.btnZone:SetWidth(math.max(130, math.min(200, zw)))
	end
	if frame.btnDungeon then
		local td = QRP.charDB and QRP.charDB.targetDungeon
		local dEntry = td and QRP.Data and QRP.Data.GetDungeonByAreaId and QRP.Data.GetDungeonByAreaId(td)
		if dEntry then
			frame.btnDungeon:SetText("Dungeon: " .. dEntry.name)
		else
			frame.btnDungeon:SetText("Dungeons...")
		end
		local dw = (frame.btnDungeon:GetTextWidth() or 120) + 26
		frame.btnDungeon:SetWidth(math.max(150, math.min(260, dw)))
	end

	UpdateTabButtons()
	if activeTab == "quests" then
		currentRows = BuildQuestRows(quests, true)
	elseif activeTab == "avail" then
		local avail = QRP.QuestAnalyzer.ScanAvailableQuests and QRP.QuestAnalyzer.ScanAvailableQuests() or {}
		currentRows = BuildQuestRows(avail, false)
	else
		currentRows = BuildRouteRows(plan)
	end
	RenderRows()
end

local function ToggleZoneMenu(anchor)
	if dungeonMenuFrame and dungeonMenuFrame:IsShown() then dungeonMenuFrame:Hide() end
	if zoneMenuFrame and zoneMenuFrame:IsShown() then
		zoneMenuFrame:Hide()
		return
	end

	if not zoneMenuFrame then
		local mf = CreateFrame("Frame", "QRP_ZoneMenuFrame", UIParent, "BackdropTemplate")
		mf:SetFrameStrata("DIALOG")
		mf:EnableMouse(true)
		mf:SetClampedToScreen(true)
		CreateBackdrop(mf, 0.97)
		table.insert(UISpecialFrames, "QRP_ZoneMenuFrame")
		mf.buttons = {}
		mf.headers = {}
		zoneMenuFrame = mf
	end

	local mf = zoneMenuFrame
	for _, b in ipairs(mf.buttons) do b:Hide() end
	for _, h in ipairs(mf.headers) do h:Hide() end

	local continents = (QRP.Data and QRP.Data.GetContinentZones and QRP.Data.GetContinentZones()) or {}
	local colW = 168
	local btnH = 19
	local maxRows = 0
	for _, cont in ipairs(continents) do
		if #cont.zones > maxRows then maxRows = #cont.zones end
	end
	if maxRows < 1 then maxRows = 1 end

	local totalW = math.max(1, #continents) * colW + 20
	local totalH = 38 + maxRows * btnH + 34
	mf:SetSize(totalW, totalH)
	mf:ClearAllPoints()
	mf:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)

	local hIdx, bIdx = 0, 0
	for cIdx, cont in ipairs(continents) do
		local xOff = 10 + (cIdx - 1) * colW
		hIdx = hIdx + 1
		local hdr = mf.headers[hIdx]
		if not hdr then
			hdr = mf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			mf.headers[hIdx] = hdr
		end
		hdr:ClearAllPoints()
		hdr:SetPoint("TOPLEFT", mf, "TOPLEFT", xOff + 4, -10)
		hdr:SetText("|cff66ccff" .. cont.name .. "|r")
		hdr:Show()

		for zIdx, z in ipairs(cont.zones) do
			bIdx = bIdx + 1
			local btn = mf.buttons[bIdx]
			if not btn then
				btn = CreateFrame("Button", nil, mf)
				btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
				btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				btn.text:SetPoint("LEFT", btn, "LEFT", 6, 0)
				btn.text:SetJustifyH("LEFT")
				mf.buttons[bIdx] = btn
			end
			btn:SetSize(colW - 6, btnH)
			btn:ClearAllPoints()
			btn:SetPoint("TOPLEFT", mf, "TOPLEFT", xOff, -28 - (zIdx - 1) * btnH)
			local isTarget = (QRP.charDB and QRP.charDB.targetZone == z.mapID)
			btn.text:SetText((isTarget and "|cff33ff66" or "|cffffffff") .. z.name .. "|r")
			btn:SetScript("OnClick", function()
				mf:Hide()
				PauseActiveRoute()
				QRP.RoutePlanner.PlanForZone(z.mapID)
				activeTab = "route"
				scrollOffset = 0
				UI.Refresh()
			end)
			btn:Show()
		end
	end

	-- Footer clear/close button
	if not mf.clearBtn then
		local cb = CreateFrame("Button", nil, mf, "UIPanelButtonTemplate")
		cb:SetSize(96, 20)
		cb:SetPoint("BOTTOMLEFT", mf, "BOTTOMLEFT", 10, 8)
		cb:SetText("Clear Zone")
		cb:SetScript("OnClick", function()
			mf:Hide()
			QRP.RoutePlanner.SelectNone()
			QRP.ScheduleRecompute(0.01)
		end)
		mf.clearBtn = cb
	end
	if not mf.closeBtn then
		local xb = CreateFrame("Button", nil, mf, "UIPanelButtonTemplate")
		xb:SetSize(64, 20)
		xb:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT", -10, 8)
		xb:SetText("Close")
		xb:SetScript("OnClick", function() mf:Hide() end)
		mf.closeBtn = xb
	end

	mf:Show()
end

local function ToggleDungeonMenu(anchor)
	if zoneMenuFrame and zoneMenuFrame:IsShown() then zoneMenuFrame:Hide() end
	if dungeonMenuFrame and dungeonMenuFrame:IsShown() then
		dungeonMenuFrame:Hide()
		return
	end

	if not dungeonMenuFrame then
		local mf = CreateFrame("Frame", "QRP_DungeonMenuFrame", UIParent, "BackdropTemplate")
		mf:SetFrameStrata("DIALOG")
		mf:EnableMouse(true)
		mf:SetClampedToScreen(true)
		CreateBackdrop(mf, 0.97)
		table.insert(UISpecialFrames, "QRP_DungeonMenuFrame")
		mf.buttons = {}
		dungeonMenuFrame = mf
	end

	local mf = dungeonMenuFrame
	for _, b in ipairs(mf.buttons) do b:Hide() end

	local dungeons = (QRP.Data and QRP.Data.GetDungeons and QRP.Data.GetDungeons()) or {}
	local btnW = 290
	local btnH = 19
	local totalW = btnW + 20
	local totalH = 34 + math.max(1, #dungeons) * btnH + 34
	mf:SetSize(totalW, totalH)
	mf:ClearAllPoints()
	mf:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)

	if not mf.hdr then
		mf.hdr = mf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		mf.hdr:SetPoint("TOPLEFT", mf, "TOPLEFT", 14, -10)
		mf.hdr:SetText("|cffcc88ffDungeons (All Quests & Pre-Quests)|r")
	end

	for i, d in ipairs(dungeons) do
		local btn = mf.buttons[i]
		if not btn then
			btn = CreateFrame("Button", nil, mf)
			btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
			btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			btn.text:SetPoint("LEFT", btn, "LEFT", 6, 0)
			btn.text:SetJustifyH("LEFT")
			mf.buttons[i] = btn
		end
		btn:SetSize(btnW, btnH)
		btn:ClearAllPoints()
		btn:SetPoint("TOPLEFT", mf, "TOPLEFT", 10, -28 - (i - 1) * btnH)
		local isTarget = (QRP.charDB and QRP.charDB.targetDungeon == (d.key or d.areaId))
		local lvlStr = string.format("|cffaaaaaa[%d-%d]|r ", d.minLevel or 1, d.maxLevel or 60)
		local fTag = ""
		if d.side == "A" then
			fTag = " |cff4499ff(Alliance only)|r"
		elseif d.side == "H" then
			fTag = " |cffff8833(Horde only)|r"
		end
		btn.text:SetText(lvlStr .. (isTarget and "|cff33ff66" or "|cffffffff") .. d.name .. "|r" .. fTag)
		btn:SetScript("OnClick", function()
			mf:Hide()
			PauseActiveRoute()
			QRP.RoutePlanner.PlanForDungeon(d)
			activeTab = "route"
			scrollOffset = 0
			UI.Refresh()
		end)
		btn:Show()
	end

	if not mf.clearBtn then
		local cb = CreateFrame("Button", nil, mf, "UIPanelButtonTemplate")
		cb:SetSize(104, 20)
		cb:SetPoint("BOTTOMLEFT", mf, "BOTTOMLEFT", 10, 8)
		cb:SetText("Clear Dungeon")
		cb:SetScript("OnClick", function()
			mf:Hide()
			QRP.RoutePlanner.SelectNone()
			QRP.ScheduleRecompute(0.01)
		end)
		mf.clearBtn = cb
	end
	if not mf.closeBtn then
		local xb = CreateFrame("Button", nil, mf, "UIPanelButtonTemplate")
		xb:SetSize(64, 20)
		xb:SetPoint("BOTTOMRIGHT", mf, "BOTTOMRIGHT", -10, 8)
		xb:SetText("Close")
		xb:SetScript("OnClick", function() mf:Hide() end)
		mf.closeBtn = xb
	end

	mf:Show()
end

local function StripColors(str)
	if type(str) ~= "string" then return "" end
	str = str:gsub("|c%x%x%x%x%x%x%x%x", "")
	str = str:gsub("|r", "")
	return str
end

local function FormatRouteForExport(plan)
	local lines = {}
	local title = "Quest Route"
	if QRP.charDB and QRP.charDB.targetZone then
		title = "Zone Plan: " .. QRP.MapName(QRP.charDB.targetZone)
	elseif QRP.charDB and QRP.charDB.targetDungeon then
		local dEntry = QRP.Data and QRP.Data.GetDungeonByAreaId and QRP.Data.GetDungeonByAreaId(QRP.charDB.targetDungeon)
		title = "Dungeon Prep: " .. (dEntry and dEntry.name or tostring(QRP.charDB.targetDungeon))
	end
	if QRP.freshPreview then
		title = title .. " (Fresh Start)"
	end
	lines[#lines + 1] = title
	lines[#lines + 1] = string.format("Quests: %d | Est. Total: %s", plan.questCount or 0, QRP.FormatTime(plan.totalTime))
	lines[#lines + 1] = ""

	local prepLines = {}
	for _, s in ipairs(plan.steps or {}) do
		if (s.kind == "ah" or s.kind == "bank" or s.kind == "craft") and type(s.items) == "table" then
			for _, it in ipairs(s.items) do
				local pStr = it.profession and (" [" .. it.profession .. "]") or ""
				local qStr = (it.quests and #it.quests > 0) and (" — for " .. table.concat(it.quests, ", ")) or ""
				prepLines[#prepLines + 1] = string.format("- %s x%d%s%s", it.itemName or "Item", it.needed or 1, pStr, qStr)
			end
		end
	end
	if #prepLines > 0 then
		lines[#lines + 1] = "Before Leaving Town (Prep)"
		for _, pl in ipairs(prepLines) do
			lines[#lines + 1] = pl
		end
		lines[#lines + 1] = ""
	end

	lines[#lines + 1] = "Route Steps"
	for i, s in ipairs(plan.steps or {}) do
		local label = StripColors(s.label or s.kind)
		local zLabel = (s.map == 1416 and s.x and s.y) and QRP.MapName(s.map, s.x, s.y) or (s.zoneName or QRP.MapName(s.map))
		local coordStr = (s.x and s.y) and string.format(" (%.1f, %.1f)", s.x, s.y) or ""
		local locStr = (zLabel and zLabel ~= "") and (" — " .. zLabel .. coordStr) or coordStr
		lines[#lines + 1] = string.format("%d. %s%s", i, label, locStr)
	end

	return table.concat(lines, "\n")
end

local function ShowExportFrame()
	if not exportFrame then
		local ef = CreateFrame("Frame", "QRP_ExportFrame", UIParent, "BackdropTemplate")
		ef:SetSize(460, 420)
		ef:SetPoint("CENTER")
		ef:SetFrameStrata("DIALOG")
		ef:SetMovable(true)
		ef:EnableMouse(true)
		ef:RegisterForDrag("LeftButton")
		ef:SetScript("OnDragStart", ef.StartMoving)
		ef:SetScript("OnDragStop", ef.StopMovingOrSizing)
		ef:SetClampedToScreen(true)
		CreateBackdrop(ef, 0.97)
		table.insert(UISpecialFrames, "QRP_ExportFrame")

		local title = ef:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		title:SetPoint("TOPLEFT", 14, -12)
		title:SetText("Copy Route (Ctrl+C)")

		local close = CreateFrame("Button", nil, ef, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -4, -4)

		local scroll = CreateFrame("ScrollFrame", "QRP_ExportScrollFrame", ef, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 14, -40)
		scroll:SetPoint("BOTTOMRIGHT", -34, 44)

		local eb = CreateFrame("EditBox", nil, scroll)
		eb:SetMultiLine(true)
		eb:SetFontObject("GameFontHighlightSmall")
		eb:SetWidth(400)
		eb:SetAutoFocus(false)
		eb:SetScript("OnEscapePressed", function() ef:Hide() end)
		scroll:SetScrollChild(eb)
		ef.editBox = eb

		local btnSel = CreateFrame("Button", nil, ef, "UIPanelButtonTemplate")
		btnSel:SetSize(92, 24)
		btnSel:SetPoint("BOTTOMLEFT", 14, 12)
		btnSel:SetText("Select All")
		btnSel:SetScript("OnClick", function()
			eb:SetFocus()
			eb:HighlightText()
		end)

		local btnClose = CreateFrame("Button", nil, ef, "UIPanelButtonTemplate")
		btnClose:SetSize(80, 24)
		btnClose:SetPoint("BOTTOMRIGHT", -14, 12)
		btnClose:SetText("Close")
		btnClose:SetScript("OnClick", function()
			ef:Hide()
		end)

		exportFrame = ef
	end

	local plan = QRP.RoutePlanner and QRP.RoutePlanner.CurrentPlan and QRP.RoutePlanner.CurrentPlan() or { steps = {} }
	local text = FormatRouteForExport(plan)
	exportFrame:Show()
	exportFrame.editBox:SetText(text)
	exportFrame.editBox:SetFocus()
	exportFrame.editBox:HighlightText()
end

local function CreatePlannerFrame()
	if frame then return frame end

	local f = CreateFrame("Frame", "QRP_PlannerFrame", UIParent, "BackdropTemplate")
	local initW = (QRP.db and QRP.db.plannerSize and QRP.db.plannerSize.w) or WIN_W
	local initH = (QRP.db and QRP.db.plannerSize and QRP.db.plannerSize.h) or WIN_H
	f:SetSize(initW, initH)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:SetMovable(true)
	f:SetResizable(true)
	if f.SetResizeBounds then
		f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
	elseif f.SetMinResize then
		f:SetMinResize(MIN_W, MIN_H)
		f:SetMaxResize(MAX_W, MAX_H)
	end
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetClampedToScreen(true)
	CreateBackdrop(f, 0.95)
	table.insert(UISpecialFrames, "QRP_PlannerFrame")

	if QRP.db and QRP.db.plannerPos then
		local p = QRP.db.plannerPos
		f:ClearAllPoints()
		f:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or 0)
	end

	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if QRP.db then
			local pt, _, relPt, x, y = self:GetPoint()
			QRP.db.plannerPos = { point = pt, relPoint = relPt, x = x, y = y }
		end
	end)

	-- Title & Close
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetText("|cff33ccffQuest Route Planner|r")

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- Zone & Dungeon dropdown buttons directly below the title
	local btnZone = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnZone:SetSize(150, 22)
	btnZone:SetPoint("TOPLEFT", 14, -36)
	btnZone:SetText("Zone Plan...")
	btnZone:SetScript("OnClick", function(self)
		ToggleZoneMenu(self)
	end)
	f.btnZone = btnZone

	local btnDungeon = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnDungeon:SetSize(170, 22)
	btnDungeon:SetPoint("LEFT", btnZone, "RIGHT", 8, 0)
	btnDungeon:SetText("Dungeons...")
	btnDungeon:SetScript("OnClick", function(self)
		ToggleDungeonMenu(self)
	end)
	f.btnDungeon = btnDungeon

	-- Summary bar (2 lines so Speed stays cleanly on its own line)
	local summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	summary:SetPoint("TOPLEFT", 14, -64)
	summary:SetPoint("RIGHT", f, "RIGHT", -14, 0)
	summary:SetJustifyH("LEFT")
	summary:SetText("")
	f.summaryText = summary

	local speedText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	speedText:SetPoint("TOPLEFT", 14, -80)
	speedText:SetPoint("RIGHT", f, "RIGHT", -14, 0)
	speedText:SetJustifyH("LEFT")
	speedText:SetText("")
	f.speedText = speedText

	-- Tabs
	local tabQ = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	tabQ:SetSize(84, 24)
	tabQ:SetPoint("TOPLEFT", 14, -102)
	tabQ:SetText("Quest Log")
	tabQ:SetScript("OnClick", function()
		if activeTab == "quests" and searchQuery ~= "" then
			ClearSearch()
		end
		activeTab = "quests"
		scrollOffset = 0
		UI.Refresh()
	end)
	f.tabQuests = tabQ

	local tabA = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	tabA:SetSize(82, 24)
	tabA:SetPoint("LEFT", tabQ, "RIGHT", 4, 0)
	tabA:SetText("Available")
	tabA:SetScript("OnClick", function()
		activeTab = "avail"
		scrollOffset = 0
		UI.Refresh()
	end)
	f.tabAvail = tabA

	local tabR = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	tabR:SetSize(104, 24)
	tabR:SetPoint("LEFT", tabA, "RIGHT", 4, 0)
	tabR:SetText("Planned Route")
	tabR:SetScript("OnClick", function()
		activeTab = "route"
		scrollOffset = 0
		UI.Refresh()
	end)
	f.tabRoute = tabR

	local btnGuide = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnGuide:SetSize(92, 24)
	btnGuide:SetPoint("TOPRIGHT", -14, -102)
	btnGuide:SetText("Start Route")
	btnGuide:SetScript("OnClick", function()
		if QRP.charDB then QRP.charDB.routeStarted = true end
		if QRP.RouteGuide then QRP.RouteGuide.Show() end
		f:Hide()
	end)

	-- Toolbar: Search + Quick Select
	local search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	search:SetSize(156, 20)
	search:SetPoint("TOPLEFT", 18, -134)
	search:SetAutoFocus(false)
	local placeholder = search:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	placeholder:SetPoint("LEFT", search, "LEFT", 4, 0)
	placeholder:SetText("|cff777777Search quest or book...|r")
	search.placeholder = placeholder
	local searchClearBtn = CreateFrame("Button", nil, search)
	searchClearBtn:SetSize(16, 16)
	searchClearBtn:SetPoint("RIGHT", search, "RIGHT", -4, 0)
	searchClearBtn:SetNormalTexture("Interface\\FriendsFrame\\ClearBroadcastIcon")
	searchClearBtn:SetAlpha(0.7)
	searchClearBtn:SetScript("OnEnter", function(self) self:SetAlpha(1) end)
	searchClearBtn:SetScript("OnLeave", function(self) self:SetAlpha(0.7) end)
	searchClearBtn:SetScript("OnClick", function()
		ClearSearch()
		UI.Refresh()
	end)
	searchClearBtn:Hide()
	f.searchClearBtn = searchClearBtn

	search:SetScript("OnTextChanged", function(self, userInput)
		searchQuery = self:GetText() or ""
		if self.placeholder then
			self.placeholder:SetShown(searchQuery == "")
		end
		if f.searchClearBtn then
			f.searchClearBtn:SetShown(searchQuery ~= "")
		end
		if userInput and searchQuery ~= "" and activeTab == "route" then
			activeTab = "quests"
		end
		scrollOffset = 0
		UI.Refresh()
	end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	f.searchBox = search

	local btnAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnAll:SetSize(44, 22)
	btnAll:SetPoint("LEFT", search, "RIGHT", 6, 0)
	btnAll:SetText("All")
	btnAll:SetScript("OnClick", function()
		PauseActiveRoute()
		QRP.RoutePlanner.SelectAll()
		QRP.ScheduleRecompute(0.01)
	end)

	local btnNone = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnNone:SetSize(50, 22)
	btnNone:SetPoint("LEFT", btnAll, "RIGHT", 4, 0)
	btnNone:SetText("None")
	btnNone:SetScript("OnClick", function()
		PauseActiveRoute()
		QRP.RoutePlanner.SelectNone()
		QRP.ScheduleRecompute(0.01)
	end)

	local btnReady = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnReady:SetSize(112, 22)
	btnReady:SetPoint("LEFT", btnNone, "RIGHT", 4, 0)
	btnReady:SetText("Ready / Vendor")
	btnReady:SetScript("OnClick", function()
		PauseActiveRoute()
		QRP.RoutePlanner.SelectReady()
		QRP.ScheduleRecompute(0.01)
	end)

	-- Options row
	local chkChains = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkChains:SetSize(22, 22)
	chkChains:SetPoint("TOPLEFT", 12, -162)
	chkChains:SetScript("OnClick", function(self)
		if QRP.db then QRP.db.includeChains = self:GetChecked() and true or false end
		QRP.RoutePlanner.InvalidateCache()
		QRP.ScheduleRecompute(0.01)
	end)
	local lblChains = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblChains:SetPoint("LEFT", chkChains, "RIGHT", 2, 0)
	lblChains:SetText("Auto-chain")
	f.chkChains = chkChains

	local chkBooks = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkBooks:SetSize(22, 22)
	chkBooks:SetPoint("LEFT", lblChains, "RIGHT", 8, 0)
	chkBooks:SetScript("OnClick", function(self)
		if QRP.db then QRP.db.includeLibraryBooks = self:GetChecked() and true or false end
		QRP.RoutePlanner.InvalidateCache()
		QRP.ScheduleRecompute(0.01)
	end)
	local lblBooks = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblBooks:SetPoint("LEFT", chkBooks, "RIGHT", 2, 0)
	lblBooks:SetText("Books")
	f.chkBooks = chkBooks

	local chkInst = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkInst:SetSize(22, 22)
	chkInst:SetPoint("LEFT", lblBooks, "RIGHT", 8, 0)
	chkInst:SetScript("OnClick", function(self)
		if QRP.db then QRP.db.excludeInstances = self:GetChecked() and true or false end
		QRP.RoutePlanner.InvalidateCache()
		QRP.ScheduleRecompute(0.01)
	end)
	local lblInst = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblInst:SetPoint("LEFT", chkInst, "RIGHT", 2, 0)
	lblInst:SetText("Hide Instances")
	f.chkInstances = chkInst

	local chkPrep = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkPrep:SetSize(22, 22)
	chkPrep:SetPoint("LEFT", lblInst, "RIGHT", 8, 0)
	chkPrep:SetScript("OnClick", function(self)
		if QRP.db then QRP.db.includeTownPrep = self:GetChecked() and true or false end
		QRP.RoutePlanner.InvalidateCache()
		QRP.ScheduleRecompute(0.01)
	end)
	local lblPrep = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblPrep:SetPoint("LEFT", chkPrep, "RIGHT", 2, 0)
	lblPrep:SetText("AH/Craft Prep")
	f.chkTownPrep = chkPrep

	-- Options row 2
	local chkOptChains = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkOptChains:SetSize(22, 22)
	chkOptChains:SetPoint("TOPLEFT", 12, -184)
	chkOptChains:SetScript("OnClick", function(self)
		if QRP.db then QRP.db.includeOptionalChains = self:GetChecked() and true or false end
		if QRP.charDB and QRP.charDB.targetZone and QRP.RoutePlanner and QRP.RoutePlanner.PlanForZone then
			QRP.RoutePlanner.PlanForZone(QRP.charDB.targetZone)
			UI.Refresh()
		else
			QRP.RoutePlanner.InvalidateCache()
			QRP.ScheduleRecompute(0.01)
		end
	end)
	local lblOptChains = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblOptChains:SetPoint("LEFT", chkOptChains, "RIGHT", 2, 0)
	lblOptChains:SetText("Optional Multi-Zone Chains")
	f.chkOptChains = chkOptChains
	chkOptChains:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Optional Multi-Zone Chains")
		GameTooltip:AddLine("Include long multi-zone chains (e.g. Pearl Diving, Myzrael).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	chkOptChains:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local chkFresh = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	chkFresh:SetSize(22, 22)
	chkFresh:SetPoint("LEFT", lblOptChains, "RIGHT", 14, 0)
	chkFresh:SetScript("OnClick", function(self)
		PauseActiveRoute()
		QRP.SetFreshPreview(self:GetChecked() and true or false)
	end)
	chkFresh:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Fresh Preview Mode")
		GameTooltip:AddLine("Ignore completed quests, quest log, bags/bank, known recipes, and player level so you can preview or screenshot a zone or dungeon from scratch.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	chkFresh:SetScript("OnLeave", function() GameTooltip:Hide() end)
	local lblFresh = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	lblFresh:SetPoint("LEFT", chkFresh, "RIGHT", 2, 0)
	lblFresh:SetText("Fresh Preview")
	f.chkFresh = chkFresh

	-- List container
	local listBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
	listBox:SetPoint("TOPLEFT", 12, -212)
	listBox:SetPoint("BOTTOMRIGHT", -12, 34)
	CreateBackdrop(listBox, 0.65)
	listBoxFrame = listBox

	listBox:EnableMouseWheel(true)
	listBox:SetScript("OnMouseWheel", function(_, delta)
		scrollOffset = scrollOffset - delta * 2
		RenderRows()
	end)

	local scrollLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	scrollLabel:SetPoint("BOTTOMLEFT", 16, 12)
	f.scrollLabel = scrollLabel

	local btnCopy = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	btnCopy:SetSize(82, 20)
	btnCopy:SetPoint("BOTTOMRIGHT", -24, 7)
	btnCopy:SetText("Copy Route")
	btnCopy:SetScript("OnClick", ShowExportFrame)

	local hintLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hintLabel:SetPoint("RIGHT", btnCopy, "LEFT", -8, 0)
	hintLabel:SetText("|cff888888Scroll / Resize|r")

	-- Resize grip (bottom-right)
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -4, 4)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			f:StartSizing("BOTTOMRIGHT")
		end
	end)
	grip:SetScript("OnMouseUp", function()
		f:StopMovingOrSizing()
		if QRP.db then
			QRP.db.plannerSize = { w = math.floor(f:GetWidth() + 0.5), h = math.floor(f:GetHeight() + 0.5) }
		end
		RenderRows()
	end)

	f:SetScript("OnSizeChanged", function()
		RenderRows()
	end)

	f:Hide()
	frame = f
	return f
end

function UI.Show()
	local f = CreatePlannerFrame()
	f:Show()
	UI.Refresh()
end

function UI.Hide()
	if frame then frame:Hide() end
end

function UI.Toggle()
	local f = CreatePlannerFrame()
	if f:IsShown() then
		f:Hide()
	else
		f:Show()
		UI.Refresh()
	end
end

function UI.SearchForQuest(query)
	local f = CreatePlannerFrame()
	f:Show()
	activeTab = "quests"
	scrollOffset = 0
	searchQuery = query or ""
	if f.searchBox then
		f.searchBox:SetText(searchQuery)
		if f.searchBox.placeholder then
			f.searchBox.placeholder:SetShown(searchQuery == "")
		end
	end
	if f.searchClearBtn then
		f.searchClearBtn:SetShown(searchQuery ~= "")
	end
	UI.Refresh()
end
