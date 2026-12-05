-- Post & Stow for WoW Forever
-- Maintained by GM / 7ni.ne | https://7ni.ne | gm@7ni.ne
-- Original implementation by kopfik. Bankbox UI inspiration by Siz. MIT license.

local COLS_MIN, COLS_MAX = 8, 16   -- items per row: starts at 8, widens up to 16 when 12 rows are not enough
local ROWS_MIN, ROWS_MAX = 4, 12   -- rows shown: at least 4, at most 12 (more = scrolling)
local DEFAULT_SIZE = 42            -- item button size; /postandstow size N changes it
local SIZE, GAP = DEFAULT_SIZE, 4
local EXPIRY_DAYS = 3              -- outline and countdown during the last 72 hours
local MAX_ATTACH = ATTACHMENTS_MAX_RECEIVE or 16

local slots = {}     -- every item in the inbox, see Scan()
local cells = {}     -- what each place of the grid shows: an entry of "slots", or false = empty place
local cellCount = 0  -- how many places were filled when the grid was last put in order
local gridCols = COLS_MIN
local sections, headings, slotGlyphs, mailOrder = {}, {}, {}, {}
local letters = {}   -- inbox order, including letters without attachments
local legacySnapshot = false
local missingInfo = {}
local coinRun, coinStatus
local totalMoney = 0 -- money in the inbox (C.O.D. mails not counted)
local buttons = {}
local filter = ""
local busy = 0       -- > 0: a take was sent to the server, waiting for the inbox to update
local takeSerial = 0 -- number of the last take sent (tells the 3 s timer of each take apart)
local takeAll        -- itemID being taken stack after stack (right click), nil = none
local charKey        -- "Name Surname-Realm" of the character you are on (Forever: first names are not unique)
local viewing        -- nil = your own inbox; "Name-Realm" = the remembered inbox of another character (view only)
local atMailbox = false   -- the mailbox is open (only then can items be taken)
local inboxLoaded = false -- the game has sent the inbox since the mailbox was opened (before that it may be empty)

local sourceButtons = {}

local function DaysText(days)
	if days <= 0 then return "0m" end
	if days >= 1 then return math.floor(days) .. "d" end
	if days >= 1/24 then return math.floor(days * 24) .. "h" end
	return math.max(1, math.floor(days * 1440)) .. "m"
end

local function AgeText(seconds)
	if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min" end
	if seconds < 86400 then return math.floor(seconds / 3600) .. " h" end
	return math.floor(seconds / 86400) .. " d"
end

-- race, sex, class, faction and ruleset of the character you are on (remembered with its inbox, for the drop-down)
local _, addon = ...
local inventory = addon.inventory
local source
local function MyDetails()
	local ruleset
	if C_GameRules and C_GameRules.IsGameRuleActive and Enum.GameRule then -- same as Baganator / Syndicator show it
		local pvp = Enum.GameRule.PvPRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset)
		local rp = Enum.GameRule.RPRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.RPRuleset)
		local hc = Enum.GameRule.HardcoreRuleset and C_GameRules.IsGameRuleActive(Enum.GameRule.HardcoreRuleset)
		ruleset = (pvp and rp and "RPPvP") or (pvp and "PvP") or (rp and "RP") or (hc and "HC") or "PvE"
	end
	return { race = select(2, UnitRace("player")), sex = UnitSex("player"), class = select(2, UnitClass("player")),
		faction = UnitFactionGroup("player"), ruleset = ruleset }
end

-- Character names use class colours, with ruleset and faction in the picker.
local function CharLabel(name, long)
	local d = (name == charKey) and MyDetails() or PostAndStowDB.chars[name] or (PostAndStowDB.inventories and PostAndStowDB.inventories[name]) or {}
	local text = name:match("^[^-]+") or name
	local color = d.class and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[d.class]
	if color and color.colorStr then text = "|c" .. color.colorStr .. text .. "|r" end
	if long then
		if d.ruleset then text = text .. "  |cffbfbfbf" .. d.ruleset .. "|r" end
		if d.faction then text = text .. "  |cffbfbfbf" .. d.faction .. "|r" end
	end
	return text
end

local function MoneyText(copper)
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper / 100) % 100
	local parts = {}
	if gold > 0 then parts[#parts + 1] = "|cffe9c47c" .. gold .. "g|r" end
	if silver > 0 then parts[#parts + 1] = "|cffc7d2db" .. silver .. "s|r" end
	if copper % 100 > 0 or #parts == 0 then parts[#parts + 1] = "|cffd49b72" .. (copper % 100) .. "c|r" end
	return table.concat(parts, " ")
end
addon.MoneyText = MoneyText

---------------------------------------------------------------------------
-- WINDOW
---------------------------------------------------------------------------
local window = CreateFrame("Frame", "PostAndStowWindow", UIParent)
window:Hide()
window:SetToplevel(true)
window:EnableMouse(true)

local function PanelFill(parent, layer, r, g, b, a)
	local texture = parent:CreateTexture(nil, layer)
	texture:SetColorTexture(r, g, b, a or 1)
	return texture
end

local function Control(name, parent, caption)
	local button = CreateFrame("Button", name, parent)
	button.fill = PanelFill(button, "BACKGROUND", 0, 0, 0, 0.54)
	button.fill:SetAllPoints()
	local hover = PanelFill(button, "HIGHLIGHT", 1, 1, 1, 0.12)
	hover:SetAllPoints()
	button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.label:SetPoint("CENTER")
	button.label:SetText(caption)
	return button
end

addon.Control = Control
addon.PanelFill = PanelFill
function addon.StyleSlot(b)
	b.edge = PanelFill(b, "BACKGROUND", 0.28, 0.33, 0.32)
	b.edge:SetAllPoints()
	local face = PanelFill(b, "BORDER", 0.055, 0.071, 0.074)
	face:SetPoint("TOPLEFT", 1, -1)
	face:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 2, -2)
	b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	b.count:SetPoint("BOTTOMRIGHT", -3, 3)
	local hover = PanelFill(b, "HIGHLIGHT", 0.93, 0.35, 0.38, 0.15)
	hover:SetAllPoints()
	b.icon:SetTexCoord(0.0625, 0.9375, 0.0625, 0.9375)
end

-- Original pictograms share one power-of-two atlas; inset UVs prevent edge bleed.
local function Glyph(texture, index)
	local x, y = index % 8 * 64, math.floor(index / 8) * 64
	texture:SetTexture("Interface\\AddOns\\PostAndStow\\PostAndStowGlyphs")
	texture:SetTexCoord((x + 1) / 512, (x + 63) / 512, (y + 1) / 256, (y + 63) / 256)
end

local function ControlGlyph(button, index, size)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetPoint("CENTER")
	Glyph(icon, index)
	return icon
end

addon.ControlGlyph = ControlGlyph

function addon.SkinPopup(frame)
	PanelFill(frame, "BACKGROUND", 0, 0, 0, .78):SetAllPoints()
	local edge = PanelFill(frame, "ARTWORK", 1, 1, 1, .28)
	edge:SetPoint("TOPLEFT")
	edge:SetPoint("TOPRIGHT")
	edge:SetHeight(1)
end

function addon.MakeConfirmation(parent, name, caption, accept, askQuantity)
	local dialog = CreateFrame("Frame", name, parent)
	dialog:Hide()
	dialog:SetWidth(350)
	dialog:SetPoint("CENTER", UIParent)
	dialog:SetClampedToScreen(true)
	dialog:SetFrameStrata("FULLSCREEN_DIALOG")
	dialog:EnableMouse(true)
	addon.SkinPopup(dialog)
	local question = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	question:SetPoint("TOP", 0, -16)
	question:SetWidth(318)
	local yes = Control(nil, dialog, caption)
	local no = Control(nil, dialog, CANCEL)
	yes:SetSize(92, 24)
	no:SetSize(92, 24)
	yes:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -3, 10)
	no:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 3, 10)
	local amount
	if askQuantity then
		amount = CreateFrame("EditBox", nil, dialog)
		amount:SetSize(82, 23)
		amount:SetPoint("BOTTOM", 0, 42)
		amount:SetFontObject(GameFontHighlight)
		amount:SetJustifyH("CENTER")
		amount:SetNumeric(true)
		amount:SetAutoFocus(false)
		PanelFill(amount, "BACKGROUND", 1, 1, 1, .13):SetAllPoints()
	end
	yes:SetScript("OnClick", function()
		local request = dialog.request
		local n = amount and amount:GetNumber()
		if amount and (not request or n < 1 or n > request.max) then
			print("Post & Stow: Enter a quantity from 1 to " .. (request and request.max or 0))
			return
		end
		dialog:Hide()
		if request then accept(request, n) end
	end)
	no:SetScript("OnClick", function() dialog:Hide() end)
	dialog:SetScript("OnHide", function() dialog.request = nil end)
	parent:HookScript("OnHide", function() dialog:Hide() end)
	table.insert(UISpecialFrames, name)
	return function(message, request)
		question:SetText(message)
		dialog:SetHeight(math.max(84, question:GetStringHeight()+64) + (amount and 30 or 0))
		dialog.request = request
		dialog:Show()
		dialog:Raise()
		if amount then amount:SetText(tostring(request.default or request.max)); amount:SetFocus(); amount:HighlightText() end
	end
end

local background = PanelFill(window, "BACKGROUND", 0, 0, 0, 0.69)
background:SetAllPoints()
local header = PanelFill(window, "BORDER", 0, 0, 0, 0.30)
header:SetPoint("TOPLEFT")
header:SetPoint("TOPRIGHT")
header:SetHeight(77)
local accent = PanelFill(window, "ARTWORK", 0.85, 0.20, 0.23)
accent:SetPoint("TOPLEFT")
accent:SetPoint("TOPRIGHT")
accent:SetHeight(2)
local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetTextColor(0.94, 0.96, 0.93)
title:SetText("Post & Stow")
title:SetPoint("BOTTOMLEFT", window, "TOPLEFT", 2, 5)
title:SetShadowOffset(1, -1)
title:SetShadowColor(0, 0, 0, 1)
local viewTitle = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
viewTitle:SetPoint("TOPLEFT", 16, -13)
local close = Control("PostAndStowClose", window, "")
close:SetSize(24, 23)
close:SetPoint("TOPRIGHT", -10, -10)
ControlGlyph(close, 25, 16)
close:SetScript("OnClick", function()
	window:Hide()
end)

local modeButtons = {}
for i, mode in ipairs({ "category", "mail" }) do
	local b = Control(i == 1 and "PostAndStowCategoryView" or "PostAndStowMailView", window, i == 1 and "Category" or "Mail")
	b:SetSize(i == 1 and 72 or 48, 23)
	b:SetPoint("TOPRIGHT", i == 1 and -90 or -40, -10)
	modeButtons[mode] = b
end

local charDropDown = Control("PostAndStowCharDropDown", window, "")
charDropDown:SetSize(160, 25)
charDropDown:SetPoint("TOPLEFT", 16, -42)
charDropDown.label:ClearAllPoints()
charDropDown.label:SetPoint("LEFT", 9, 0)
charDropDown.label:SetPoint("RIGHT", -22, 0)
charDropDown.label:SetJustifyH("LEFT")
charDropDown.label:SetWordWrap(false)
local arrow = charDropDown:CreateTexture(nil, "OVERLAY")
arrow:SetPoint("RIGHT", -5, 0)
arrow:SetSize(12, 12)
Glyph(arrow, 26)

local search = CreateFrame("EditBox", "PostAndStowSearch", window)
search:SetPoint("TOPLEFT", charDropDown, "TOPRIGHT", 8, 0)
local allChars = Control("PostAndStowSearchAllCharacters", window, "")
allChars:SetPoint("RIGHT", window, "TOPRIGHT", -16, -54)
allChars:SetSize(22, 22)
local outline = PanelFill(allChars, "BORDER", .63, .22, .25)
outline:SetSize(14, 14)
outline:SetPoint("CENTER")
local face = PanelFill(allChars, "ARTWORK", .13, .04, .05)
face:SetSize(12, 12)
face:SetPoint("CENTER")
local tick = allChars:CreateTexture(nil, "OVERLAY")
tick:SetPoint("CENTER")
tick:SetSize(16, 16)
tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
tick:SetVertexColor(.99, .42, .45)
tick:Hide()
allChars:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Search all characters")
	GameTooltip:AddLine("Search saved bags, banks, and mail for matching items.", .8, .85, .83, true)
	GameTooltip:Show()
end)
allChars:SetScript("OnLeave", function() GameTooltip:Hide() end)
search:SetPoint("TOPRIGHT", allChars, "TOPLEFT", -5, 1)
search:SetHeight(25)
search:SetAutoFocus(false)
search:SetFontObject(GameFontHighlightSmall)
search:SetTextInsets(9, 23, 0, 0)
local searchFill = PanelFill(search, "BACKGROUND", 0, 0, 0, 0.54)
searchFill:SetAllPoints()
local underline = PanelFill(search, "BORDER", 0.57, 0.16, 0.18, 0.55)
underline:SetPoint("BOTTOMLEFT")
underline:SetPoint("BOTTOMRIGHT")
underline:SetHeight(1)
local hint = search:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
hint:SetPoint("LEFT", 9, 0)
hint:SetText("Search")
local clear = Control("PostAndStowClearSearch", search, "")
ControlGlyph(clear, 25, 12)
clear:SetSize(20, 21)
clear:SetPoint("RIGHT", -2, 0)
clear:Hide()
clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus() end)
search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
search:SetScript("OnEditFocusGained", function() underline:SetColorTexture(0.96, 0.34, 0.37, 1) end)
search:SetScript("OnEditFocusLost", function() underline:SetColorTexture(0.57, 0.16, 0.18, 0.55) end)

local footer = PanelFill(window, "BORDER", 0, 0, 0, 0.30)
footer:SetPoint("BOTTOMLEFT")
footer:SetPoint("BOTTOMRIGHT")
footer:SetHeight(63)
local moneyText = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
moneyText:SetPoint("BOTTOMLEFT", 16, 15)
local countText = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
countText:SetPoint("BOTTOMLEFT", 16, 42)
local statusText = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
statusText:SetPoint("LEFT", countText, "RIGHT", 12, 0)
statusText:SetPoint("RIGHT", window, "RIGHT", -16, 0)
statusText:SetJustifyH("RIGHT")
statusText:SetTextColor(0.80, 0.80, 0.80)

local coins = CreateFrame("Button", "PostAndStowCollectCoins", window)
coins:SetSize(122, 26)
coins:SetPoint("BOTTOMRIGHT", -12, 8)
local coinFill = PanelFill(coins, "BACKGROUND", 0.32, 0.25, 0.12)
coinFill:SetAllPoints()
local coinHover = PanelFill(coins, "HIGHLIGHT", 1, 0.86, 0.54, 0.15)
coinHover:SetAllPoints()
local coinLabel = coins:CreateFontString(nil, "OVERLAY", "GameFontNormal")
coinLabel:SetPoint("CENTER")
coinLabel:SetText("Collect coins")
coins:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Collect coins")
	GameTooltip:AddLine("Collects money from this inbox and leaves attached items in the mail.", 1, 1, 1, true)
	GameTooltip:Show()
end)
coins:SetScript("OnLeave", function() GameTooltip:Hide() end)

local scroll = CreateFrame("ScrollFrame", "PostAndStowScroll", window)
local content = CreateFrame("Frame", nil, scroll)
scroll:SetScrollChild(content)

local scrollBar = CreateFrame("Slider", "PostAndStowScrollBar", window)
scrollBar:SetOrientation("VERTICAL")
scrollBar:EnableMouse(true)
scrollBar:SetWidth(12)
scrollBar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -9, -85)
scrollBar:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -9, 72)
local track = PanelFill(scrollBar, "BACKGROUND", 1, 1, 1, 0.12)
track:SetWidth(4)
track:SetPoint("TOP")
track:SetPoint("BOTTOM")
scrollBar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
local thumb = scrollBar:GetThumbTexture()
thumb:SetVertexColor(0.75, 0.28, 0.31, 0.92)
scrollBar:SetMinMaxValues(0, 0)
scrollBar:Hide()
scrollBar:SetScript("OnValueChanged", function(_, offset)
	if scroll:GetVerticalScroll() ~= offset then scroll:SetVerticalScroll(offset) end
end)
local function ScrollWheel(_, delta)
	scrollBar:SetValue(scrollBar:GetValue() - delta * (SIZE + GAP))
end
scroll:EnableMouseWheel(true)
scroll:SetScript("OnMouseWheel", ScrollWheel)
scrollBar:EnableMouseWheel(true)
scrollBar:SetScript("OnMouseWheel", ScrollWheel)

-- Section headings and partially filled rows both contribute to the scroll height.
local function Layout(cols, height)
	local shown = math.min(math.max(ROWS_MIN * (SIZE + GAP), height),
		ROWS_MAX * (SIZE + GAP), math.max(110, UIParent:GetHeight() - 170))
	local scrolling = height > shown
	local gridW = cols * (SIZE + GAP) - GAP
	local right = scrolling and 34 or 16
	window:SetSize(math.max(438, 16 + gridW + right), 85 + shown + 72)
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 16, -85)
	scroll:SetPoint("BOTTOMRIGHT", -right, 72)
	content:SetSize(math.max(gridW, 438 - 16 - right), math.max(height, shown))
	local limit = math.max(0, height - shown)
	local offset = math.min(scroll:GetVerticalScroll(), limit)
	scrollBar:SetMinMaxValues(0, limit)
	if scrolling then thumb:SetSize(6, math.max(20, math.floor(shown * shown / height))) end
	scrollBar:SetValue(offset)
	scroll:SetVerticalScroll(offset)
	scrollBar:SetShown(scrolling)
end

-- Dock beside the mailbox until the player chooses a position for that view.
local draggedPosition
local function Anchor()
	if draggedPosition then return end
	window:ClearAllPoints()
	tDeleteItem(UISpecialFrames, "PostAndStowWindow")
	if not atMailbox then table.insert(UISpecialFrames, "PostAndStowWindow") end
	local pos = PostAndStowDB[atMailbox and "mailboxPos" or "pos"]
	if pos then
		window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	elseif atMailbox then
		local left = (OpenMailFrame and OpenMailFrame:IsShown()) and OpenMailFrame or MailFrame
		window:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	else
		window:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
	end
end

window:SetMovable(true)
window:SetClampedToScreen(true)
local dragHandle = CreateFrame("Frame", "PostAndStowTitleBar", window)
dragHandle:SetPoint("TOPLEFT", 4, -3)
dragHandle:SetPoint("BOTTOMRIGHT", modeButtons.category, "BOTTOMLEFT", -4, -4)
dragHandle:EnableMouse(true)
dragHandle:RegisterForDrag("LeftButton")
dragHandle:SetScript("OnDragStart", function()
	draggedPosition = atMailbox and "mailboxPos" or "pos"
	window:StartMoving()
end)
local function FinishDrag()
	if not draggedPosition then return end
	window:StopMovingOrSizing()
	window:SetUserPlaced(false)
	local x, y = window:GetLeft(), window:GetTop()
	if x and y then
		y = y - UIParent:GetTop()
		x = x - UIParent:GetLeft()
		PostAndStowDB[draggedPosition] = { "TOPLEFT", "TOPLEFT", x, y }
		window:ClearAllPoints()
		window:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
	end
	draggedPosition = nil
end
dragHandle:SetScript("OnDragStop", FinishDrag)

---------------------------------------------------------------------------
-- READING THE INBOX
---------------------------------------------------------------------------
-- slots[n] = { mail, attach, itemID, name, link, texture, count, quality,
--              sender, daysLeft, wasReturned, cod (copper, nil = none), isGM }
-- While another character is chosen in the drop-down, its remembered items are put there instead.
local function EligibleMoney(money, cod, isGM)
	return money and money > 0 and (not cod or cod == 0) and not isGM
end

local function Scan(forceMail)
	wipe(slots)
	wipe(letters)
	legacySnapshot = false
	totalMoney = 0
	if source and not forceMail then
		local record = PostAndStowDB.inventories[viewing or charKey]
		local snapshot = record and record[source]
		for i, item in ipairs(snapshot and snapshot.items or {}) do slots[i] = item end
		return
	end
	if viewing or not atMailbox then
		local saved = PostAndStowDB.chars[viewing or charKey]
		local age = saved and math.max(0, time() - saved.time) / 86400 or 0
		for i, letter in ipairs(saved and saved.letters or {}) do
			letters[i] = { subject = letter.subject, sender = letter.sender, money = letter.money,
				cod = letter.cod, isGM = letter.isGM, daysLeft = letter.daysLeft and math.max(0, letter.daysLeft - age) }
		end
		legacySnapshot = saved and not saved.letters
		for i, item in ipairs(saved and saved.items or {}) do
			local slot = {}
			for k, v in pairs(item) do slot[k] = v end
			slot.saved = true -- cannot be taken
			slot.daysLeft = item.daysLeft and math.max(0, item.daysLeft - age)
			slots[i] = slot
		end
		totalMoney = saved and saved.money or 0
		return
	end
	for mail = 1, GetInboxNumItems() do
		local _, _, sender, subject, money, cod, daysLeft, itemCount, _, wasReturned, _, _, isGM = GetInboxHeaderInfo(mail)
		local isCOD = cod and cod > 0
		letters[mail] = { subject = subject, sender = sender, money = money, cod = isCOD and cod or nil,
			isGM = isGM, daysLeft = daysLeft }
		if EligibleMoney(money, cod, isGM) then totalMoney = totalMoney + money end
		if itemCount and itemCount > 0 then
			for attach = 1, MAX_ATTACH do
				local name, itemID, texture, count, quality = GetInboxItem(mail, attach)
				if texture then
					slots[#slots + 1] = { mail = mail, attach = attach, itemID = itemID, name = name or "",
						link = GetInboxItemLink(mail, attach), texture = texture, count = count, quality = quality,
						sender = sender, daysLeft = daysLeft, wasReturned = wasReturned,
						cod = isCOD and cod or nil, isGM = isGM }
					-- what tells this stack from the others (its place in the inbox changes when mails above are deleted)
					local slot = slots[#slots]
					slot.sig = table.concat({ slot.link or slot.name, count or 0, sender or "", slot.cod or 0,
						wasReturned and 1 or 0, isGM and 1 or 0 }, "|")
				end
			end
		end
	end
	-- remember it, so that other characters can look at it
	if inboxLoaded and charKey and PostAndStowDB then
		local items = {}
		for i, slot in ipairs(slots) do
			items[i] = { mail = slot.mail, itemID = slot.itemID, name = slot.name, link = slot.link, texture = slot.texture,
				count = slot.count, quality = slot.quality, sender = slot.sender, daysLeft = slot.daysLeft,
				wasReturned = slot.wasReturned, cod = slot.cod, isGM = slot.isGM, sig = slot.sig }
		end
		local saved = MyDetails()
		saved.time, saved.money, saved.items = time(), totalMoney, items
		saved.letters = {}
		for i, letter in ipairs(letters) do saved.letters[i] = letter end
		PostAndStowDB.chars[charKey] = saved
	end
end

local Refresh -- defined below

-- SEARCH. Everything that can be searched about an item, in lower case: its name, its type
-- (Trade Goods, Cloth, Head...) and the whole text of its tooltip ("Crafting Reagent", "Use: ...").
-- Remembered per item, so the tooltip is read only once.
local searchText = {}
local function SearchText(slot)
	local key = slot.link or slot.name
	if searchText[key] then return searchText[key] end
	local parts, complete = { slot.name }, true
	if slot.link and C_Item and C_Item.GetItemInfo then
		local _, _, _, _, _, itemType, itemSubType, _, equipLoc = C_Item.GetItemInfo(slot.link)
		if itemType then
			parts[#parts + 1] = itemType
			parts[#parts + 1] = itemSubType or ""
			local where = equipLoc and equipLoc ~= "" and _G[equipLoc] -- "Head", "Two-Hand"...
			if type(where) == "string" then parts[#parts + 1] = where end
		else
			complete = false -- the game has not loaded this item yet; try again next time
		end
	end
	if slot.link and C_TooltipInfo and C_TooltipInfo.GetHyperlink then
		local ok, data = pcall(C_TooltipInfo.GetHyperlink, slot.link)
		if ok and data and data.lines then
			for _, line in ipairs(data.lines) do
				if type(line.leftText) == "string" then parts[#parts + 1] = line.leftText end
				if type(line.rightText) == "string" then parts[#parts + 1] = line.rightText end
			end
		else
			complete = false
		end
	end
	-- without colour codes
	local text = table.concat(parts, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
	if complete then searchText[key] = text end
	return text
end

-- Multi-word queries narrow the item name as the player types. Single words
-- also support the existing item-type and tooltip search.
local function Matches(slot, letter)
	if filter == "" then return true end
	if slot then
		local name = slot.name
		if not name or name == "" then name = slot.link and slot.link:match("%[(.-)%]") or "" end
		if name:lower():find(filter, 1, true) then return true end
		if filter:find(" ", 1, true) then return false end
		if SearchText(slot):find(filter, 1, true) then return true end
	end
	return letter and ((letter.subject or ""):lower():find(filter, 1, true)
		or (letter.sender or ""):lower():find(filter, 1, true)) or false
end

-- Keep the inbox order in cells for Sync. Sections store indices into cells,
-- so a resort never changes which mail or attachment a click takes.
-- Some Classic item records put the original tailoring materials in generic Trade Goods.
local classicCloth = {
	[2589] = true, [2592] = true, [4306] = true, [4338] = true, [14047] = true,
	[14256] = true, [14342] = true, [2996] = true, [2997] = true, [4305] = true,
	[4339] = true, [14048] = true,
}
local weaponGlyph = { [0]=7, [1]=7, [2]=8, [3]=5, [4]=10, [5]=10, [6]=9,
	[7]=3, [8]=3, [10]=9, [13]=29, [15]=3, [16]=3, [18]=8, [19]=4, [20]=6 }
local armorGlyph = { INVTYPE_HEAD=28, INVTYPE_FEET=14, INVTYPE_HAND=29, INVTYPE_LEGS=30,
	INVTYPE_SHIELD=11, INVTYPE_FINGER=15, INVTYPE_NECK=27, INVTYPE_ROBE=13, INVTYPE_CLOAK=13 }
local materialGlyph = { [4]=1, [5]=0, [6]=18, [7]=17, [8]=19, [9]=16 }
local classGlyph = { [0]=2, [1]=21, [3]=1, [5]=16, [6]=8, [9]=22, [11]=21, [12]=20, [13]=31 }
-- Classic quest gems and several generic materials share these inventory textures.
local knownGlyph = { [134128]=1, [132911]=0, [135327]=3, [135469]=4, [135610]=5,
	[134830]=2, [132932]=6, [133916]=19, [133849]=17, [134306]=18 }
local function ItemGroup(slot)
	if classicCloth[slot.itemID] then return "Cloth", 0 end
	local key = slot.itemID or slot.link
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if key and instant then
		local _, class, subclass, equip, _, classID, subID = instant(key)
		local glyph = knownGlyph[slot.texture]
		if classID == 2 then return "Gear", glyph or weaponGlyph[subID] or 3 end
		if classID == 4 then return "Gear", glyph or armorGlyph[equip] or 12 end
		if classID == 7 then
			if subID == 5 then return "Cloth", 0 end
			return subclass or class or "Trade goods", glyph or materialGlyph[subID] or 23
		end
		if class and class ~= "" then
			if classID == 0 and subID == 5 then glyph = glyph or 19 end
			return class, glyph or classGlyph[classID] or 23
		end
		if slot.itemID and not missingInfo[slot.itemID] then
			missingInfo[slot.itemID] = true
			if C_Item and C_Item.RequestLoadItemDataByID then
				C_Item.RequestLoadItemDataByID(slot.itemID)
			end
		end
	end
	return "Other", knownGlyph[slot.texture] or 23
end

-- Materials, consumables, weapons, armor, then other objects.
local glyphOrder = {}
for rank, glyph in ipairs({0, 18, 16, 17, 1, 19, 2, 3, 7, 10, 9, 4, 5, 8, 6,
	11, 12, 13, 28, 29, 30, 14, 15, 27, 21, 22, 20, 31, 23}) do
	glyphOrder[glyph] = rank
end

local function GroupCells()
	wipe(sections)
	wipe(slotGlyphs)
	wipe(mailOrder)
	wipe(missingInfo)
	local groups = {}
	for index = 1, cellCount do
		local slot = cells[index]
		if slot then
			local label, glyph = ItemGroup(slot)
			slotGlyphs[index] = glyph
			mailOrder[#mailOrder + 1] = index
			local group = groups[label]
			if not group then
				group = { label = label }
				groups[label] = group
				sections[#sections + 1] = group
			end
			group[#group + 1] = index
		end
	end
	table.sort(sections, function(a, b)
		if a.label == b.label then return false end
		if a.label == "Other" then return false end
		if b.label == "Other" then return true end
		return a.label < b.label
	end)
	for _, group in ipairs(sections) do
		table.sort(group, function(a, b)
			local first, second = cells[a].name or "", cells[b].name or ""
			if first ~= second then return first < second end
			return a < b
		end)
	end
	-- Flat mail view sorts across every letter. Preserve inbox indices for pickup.
	table.sort(mailOrder, function(a, b)
		if slotGlyphs[a] ~= slotGlyphs[b] then return glyphOrder[slotGlyphs[a]] < glyphOrder[slotGlyphs[b]] end
		local left, right = cells[a], cells[b]
		local nameA, nameB = left.name or "", right.name or ""
		if nameA ~= nameB then return nameA < nameB end
		local idA, idB = left.itemID or 0, right.itemID or 0
		if idA ~= idB then return idA < idB end
		return a < b
	end)
end

local function Arrange()
	wipe(cells)
	for i, slot in ipairs(slots) do cells[i] = slot end
	local n = #slots
	cellCount = n
	-- 8 wide while 12 rows are enough, then wider (up to 16), then more rows that scroll
	gridCols = COLS_MIN
	if n > COLS_MIN * ROWS_MAX then gridCols = math.min(COLS_MAX, math.ceil(n / ROWS_MAX)) end
	GroupCells()
end

-- After the inbox changed while the window is open: every item stays in its place and
-- an item that is gone leaves its place empty. (Run after Scan.)
local function Sync()
	local used, from, waiting = {}, 1, {}
	for i = 1, cellCount do
		local old = cells[i]
		if old and old.taking then
			waiting[#waiting + 1] = i -- being taken right now: decided below
		elseif old then
			-- the inbox keeps its order, so the same item is further on in the new list
			local found
			for j = from, #slots do
				if slots[j].sig == old.sig then found = j break end
			end
			if found then
				cells[i] = slots[found]
				used[found] = true
				from = found + 1
			else
				cells[i] = false
			end
		end
	end
	for j, slot in ipairs(slots) do
		if not used[j] then
			-- still in the inbox: it is an item whose take has not gone through yet ...
			local placed = false
			for k, i in ipairs(waiting) do
				if i and cells[i].sig == slot.sig then
					slot.taking = true
					cells[i] = slot
					waiting[k] = false
					placed = true
					break
				end
			end
			-- ... or something new (a mail arrived): put everything in order again
			if not placed then
				Arrange()
				return
			end
		end
	end
	for _, i in ipairs(waiting) do
		if i then cells[i] = false end -- taken
	end
end

-- reads the inbox again and redraws; stopTaking = a take failed or timed out, nothing is on its way
local function Reread(stopTaking)
	if stopTaking then
		for i = 1, cellCount do
			if cells[i] then cells[i].taking = nil end
		end
	end
	Scan()
	Sync()
	Refresh()
end

-- the game is still busy with the last mail command (a take, the deletion of an emptied mail)
local function MailPending()
	return C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
end

-- Only count matching, still-funded letters. Inbox indices can change and
-- auction proceeds can produce several identical headers.
local function CoinLetters(pendingKey)
	local target, targetKey, matching = nil, pendingKey, 0
	for mail = GetInboxNumItems(), 1, -1 do
		local _, _, sender, subject, money, cod, _, _, _, _, _, _, gm = GetInboxHeaderInfo(mail)
		if EligibleMoney(money, cod, gm) then
			local key = (sender or "") .. "\031" .. (subject or "") .. "\031" .. money
			if not targetKey then target, targetKey = mail, key end
			if key == targetKey then matching = matching + 1 end
		end
	end
	return target, targetKey, matching
end

local function StopCoins(message)
	coinRun = nil
	coinStatus = message
	Refresh()
end

local function CollectNext(run)
	if coinRun ~= run then return end
	if not atMailbox or viewing or not window:IsShown() or not inboxLoaded then
		StopCoins()
		return
	end
	-- Wait for the previous letter's money to disappear before issuing another command.
	local waiting = MailPending()
	if not waiting and run.key then
		local _, _, remaining = CoinLetters(run.key)
		waiting = remaining >= run.count
	end
	if not waiting then
		local mail, key, count = CoinLetters()
		if not mail then
			Scan()
			Sync()
			StopCoins("Coins collected")
			return
		end
		run.key, run.count, run.deadline = key, count, GetTime() + 5
		TakeInboxMoney(mail)
	elseif GetTime() >= run.deadline then
		StopCoins("Mailbox busy. Try again.")
		return
	end
	C_Timer.After(0.25, function() CollectNext(run) end)
end

coins:SetScript("OnClick", function()
	if coinRun or busy > 0 or takeAll or not atMailbox or viewing or not inboxLoaded
		or totalMoney <= 0 or not TakeInboxMoney then return end
	coinStatus = nil
	coinRun = { deadline = GetTime() + 5 }
	Refresh()
	CollectNext(coinRun)
end)

-- a take is on its way; if the inbox does not update in 3 s, stop waiting
local function Take(slot)
	coinStatus = nil
	if not inboxLoaded then return end -- the inbox has not come from the server yet: places may be wrong
	-- mails move up when one above is emptied and deleted: make sure this place still holds this item
	if GetInboxItemLink(slot.mail, slot.attach) ~= slot.link then
		takeAll = nil
		Reread(true)
		return
	end
	-- and never from a C.O.D. or GM mail, checked again right now (taking from a C.O.D. mail pays for it)
	local _, _, _, _, _, cod, _, _, _, _, _, _, isGM = GetInboxHeaderInfo(slot.mail)
	if (cod and cod > 0) or isGM then
		takeAll = nil
		Reread(true)
		return
	end
	takeSerial = takeSerial + 1
	local mine = takeSerial
	busy = 1
	slot.taking = true
	TakeInboxItem(slot.mail, slot.attach)
	C_Timer.After(3, function()
		-- still waiting for THIS take (no inbox update since, no newer take): give up
		if busy > 0 and takeSerial == mine then
			busy, takeAll = 0, nil
			Reread(true)
		end
	end)
end

-- right click: take the next stack of the same item, until there is none
local function ContinueTakeAll()
	if not takeAll or busy > 0 or not window:IsShown() then return end
	if MailPending() then
		C_Timer.After(0.2, ContinueTakeAll)
		return
	end
	Scan()
	Sync()
	-- take from the LAST mail first: a mail that is emptied gets deleted and the mails below it
	-- move up, which would make the next take point at the wrong mail
	local best
	for i = 1, cellCount do
		local slot = cells[i]
		local matches = slot and slot.itemID == takeAll
		if slot and type(takeAll) == "table" then
			matches = takeAll.remaining > 0 and (takeAll.allowed[slot.sig] or 0) > 0
				and (takeAll.includeUrgent or not slot.daysLeft or slot.daysLeft > EXPIRY_DAYS)
		end
		if matches and not slot.cod and not slot.isGM and not slot.taking then
			if not best or slot.mail > best.mail or (slot.mail == best.mail and slot.attach > best.attach) then
				best = slot
			end
		end
	end
	if best then
		if type(takeAll) == "table" then
			takeAll.remaining = takeAll.remaining - 1
			takeAll.allowed[best.sig] = takeAll.allowed[best.sig] - 1
		end
		Refresh()
		Take(best)
		return
	end
	takeAll = nil
	Refresh()
end

---------------------------------------------------------------------------
-- ITEM BUTTONS
---------------------------------------------------------------------------
local function SenderKey(name)
	return strtrim(name):lower()
end

local function ApprovedSender(name)
	return name and PostAndStowDB and PostAndStowDB.returnSenders and PostAndStowDB.returnSenders[SenderKey(name)]
end

local function ManageReturnSenders(args)
	local action, name = args:match("^(%S*)%s*(.-)%s*$")
	local senders = PostAndStowDB.returnSenders or {}
	PostAndStowDB.returnSenders = senders
	if action == "" or action == "list" then
		local names = {}
		for _, value in pairs(senders) do names[#names + 1] = value end
		table.sort(names)
		print("Post & Stow approved return senders: " .. (#names > 0 and table.concat(names, ", ") or "(empty)"))
	elseif action == "add" and name ~= "" then
		senders[SenderKey(name)] = name
		print("Post & Stow: Returns allowed to " .. name)
	elseif action == "remove" and name ~= "" then
		senders[SenderKey(name)] = nil
		print("Post & Stow: Returns disabled for " .. name)
	else
		print("Use /postandstow returns add NAME, remove NAME, or list.")
	end
end

local function Returnable(slot)
	if slot.saved or viewing or not atMailbox or not inboxLoaded or busy > 0 or takeAll or coinRun or MailPending() then return end
	local _, _, sender, subject, money, cod, _, count, _, returned, _, canReply, gm = GetInboxHeaderInfo(slot.mail)
	if not ApprovedSender(sender) or sender ~= slot.sender or returned or gm or not canReply or InboxItemCanDelete(slot.mail) then return end
	if count ~= 1 or money ~= 0 or cod ~= 0 then return end
	local _, _, _, quantity = GetInboxItem(slot.mail, slot.attach)
	if quantity ~= slot.count or not slot.link or GetInboxItemLink(slot.mail, slot.attach) ~= slot.link then return end
	return sender, subject
end

local confirmReturn = addon.MakeConfirmation(window, "PostAndStowReturnConfirmation", "Return", function(data)
	local sender, subject = Returnable(data.slot)
	if sender and sender == data.sender and subject == data.subject and letters[data.slot.mail] == data.letter then
		busy = 1
		ReturnInboxItem(data.slot.mail)
	else
		print("Post & Stow: Inbox changed. Select the item again.")
	end
end)

local function StartCombined(request, count)
	if not atMailbox or viewing or source or not inboxLoaded or busy > 0 or takeAll or coinRun
		or MailPending() or not PostAndStowDB.combineMail
		or not window:IsShown() or cells[request.index] ~= request.first then return end
	takeAll = { remaining = count or request.max, allowed = request.allowed }
	ContinueTakeAll()
end
local chooseCombined = addon.MakeConfirmation(window, "PostAndStowTakeQuantity", "Take", StartCombined, true)

local confirmMatching = addon.MakeConfirmation(window, "PostAndStowConfirmMatching", "Take all", function(request)
	if not atMailbox or not inboxLoaded or viewing or source or not window:IsShown()
		or busy > 0 or takeAll or coinRun or MailPending() then return end
	takeAll = request
	ContinueTakeAll()
end)

local function OnClick(self, mouseButton)
	local slot = self.slot
	if not slot then return end
	if slot.inventory then return end
	if self.combined then
		if slot.saved then return end
		if mouseButton == "LeftButton" and not IsControlKeyDown() and not IsAltKeyDown() then
			local group = self.combined
			local request = { max = #group, first = slot, index = group[1], allowed = {} }
			for _, index in ipairs(group) do
				local entry = cells[index]
				if not entry or not entry.sig then return end
				request.allowed[entry.sig] = (request.allowed[entry.sig] or 0) + 1
			end
			if IsShiftKeyDown() then
				chooseCombined("How many attachments of " .. slot.link .. " would you like to take? (1-" .. #group .. ")", request)
			else
				StartCombined(request)
			end
		end
		return
	end
	if mouseButton == "RightButton" and IsControlKeyDown() then
		local sender, subject = Returnable(slot)
		if sender then
			confirmReturn("Return " .. slot.link .. " x" .. slot.count .. " to " .. sender .. "?",
				{ slot = slot, sender = sender, subject = subject, letter = letters[slot.mail] })
		else
			if not ApprovedSender(slot.sender) then
				print("Post & Stow: Sender is outside your return list. Use /postandstow returns add NAME to allow returns.")
				return
			end
			print("Post & Stow: Return requires a returnable player letter with only this stack and no money or C.O.D.")
		end
		return
	end
	if IsModifiedClick() then
		HandleModifiedItemClick(slot.link)
		return
	end
	if slot.saved then
		if viewing then
			UIErrorsFrame:AddMessage("This is the remembered inbox of " .. viewing .. ": log in with it to take this.", 1, 0.5, 0.25)
		else
			UIErrorsFrame:AddMessage("Open a mailbox to take this.", 1, 0.5, 0.25)
		end
		return
	end
	if slot.isGM then
		UIErrorsFrame:AddMessage("GM mail: open it in the inbox to take this.", 1, 0.5, 0.25)
		return
	end
	if slot.cod then
		UIErrorsFrame:AddMessage("Cash on delivery: open the mail in the inbox to pay and take it.", 1, 0.5, 0.25)
		return
	end
	if busy > 0 or takeAll or coinRun or MailPending() then return end
	if mouseButton == "RightButton" then
		if not slot.itemID or not slot.link then return end
		local request = { remaining = 0, allowed = {}, includeUrgent = true }
		local total = 0
		for _, entry in ipairs(slots) do
			if entry.itemID == slot.itemID and entry.sig and not entry.cod and not entry.isGM and not entry.taking then
				request.allowed[entry.sig] = (request.allowed[entry.sig] or 0) + 1
				request.remaining = request.remaining + 1
				total = total + entry.count
			end
		end
		if request.remaining > 0 then
			confirmMatching(("Take all matching stacks of %s? %d items across %d attachments."):format(slot.link, total, request.remaining), request)
		end
		return
	end
	Take(slot)
end

local actionStrip = CreateFrame("Frame", nil, GameTooltip)
actionStrip:Hide()
actionStrip:EnableMouse(false)
addon.SkinPopup(actionStrip)
local actionText = actionStrip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
actionText:SetPoint("TOPLEFT", 9, -6)
actionText:SetJustifyH("LEFT")
GameTooltip:HookScript("OnHide", function() actionStrip:Hide() end)
actionStrip:SetScript("OnUpdate", function(self)
	if not GameTooltip:IsOwned(self.itemOwner) then self:Hide() end
end)

local function ShowActions(owner, text)
	GameTooltip:Show()
	actionText:SetText(text)
	actionStrip:SetSize(math.max(GameTooltip:GetWidth(), actionText:GetStringWidth()+18), actionText:GetStringHeight()+12)
	actionStrip:ClearAllPoints()
	local bottom = GameTooltip:GetBottom()
	if bottom and bottom < actionStrip:GetHeight()+4 then
		actionStrip:SetPoint("BOTTOMLEFT", GameTooltip, "TOPLEFT", 0, 2)
	else
		actionStrip:SetPoint("TOPLEFT", GameTooltip, "BOTTOMLEFT", 0, -2)
	end
	actionStrip:SetClampedToScreen(true)
	actionStrip.itemOwner = owner
	actionStrip:Show()
end

local function OnEnter(self)
	actionStrip:Hide()
	local slot = self.slot
	if not slot then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if not slot.saved then
		GameTooltip:SetInboxItem(slot.mail, slot.attach)
	elseif slot.link then
		GameTooltip:SetHyperlink(slot.link)
	else
		GameTooltip:SetText(slot.name)
	end
	GameTooltip:AddLine(" ")
	if slot.inventory then GameTooltip:Show(); return end
	if self.combined then
		GameTooltip:AddLine(#self.combined .. " mail attachments", 1, 1, 1)
		if slot.saved then GameTooltip:Show()
		else ShowActions(self, "|cffff9191Left-click|r   Take all grouped attachments\n|cffff9191Shift-left-click|r   Choose how many") end
		return
	end
	if slot.sender then GameTooltip:AddDoubleLine("From", slot.sender, 0.6, 0.6, 0.6, 1, 1, 1) end
	local r, g, b = 1, 1, 1
	if slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS then r, g, b = 1, 0.25, 0.25 end
	GameTooltip:AddDoubleLine(slot.wasReturned and "Deleted in" or "Expires in", slot.daysLeft and DaysText(slot.daysLeft) or "Unknown", 0.6, 0.6, 0.6, r, g, b)
	if slot.isGM then
		GameTooltip:AddLine("GM mail: open it in the inbox to take this.", 1, 0.5, 0.25, true)
	elseif slot.cod then
		GameTooltip:AddLine("Cash on delivery: " .. MoneyText(slot.cod), 1, 0.5, 0.25)
		GameTooltip:AddLine("Open the mail in the inbox to pay and take it.", 1, 0.5, 0.25, true)
	elseif slot.saved then
		GameTooltip:AddLine("Remembered inbox: log in with this character to take it.", 0.6, 0.6, 0.6, true)
	else
		local actions = "|cffff9191Left-click|r   Take this stack\n|cffff9191Right-click|r   Confirm taking all matching stacks"
		if Returnable(slot) then actions = actions .. "\n|cffff9191Ctrl-right-click|r   Return to " .. slot.sender end
		ShowActions(self, actions)
		return
	end
	GameTooltip:Show()
end

local function GetButton(i)
	local b = buttons[i]
	if b then return b end
	b = CreateFrame("Button", "PostAndStowItem" .. i, content)
	addon.StyleSlot(b)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", OnClick)
	b:SetScript("OnEnter", OnEnter)
	b:SetScript("OnLeave", function() actionStrip:Hide(); GameTooltip:Hide() end)

	-- red frame: the mail expires soon
	b.expiryFrame = CreateFrame("Frame", nil, b)
	b.expiryFrame:SetAllPoints()
	for i, edge in ipairs({ {"TOPLEFT", "TOPRIGHT"}, {"BOTTOMLEFT", "BOTTOMRIGHT"},
		{"TOPLEFT", "BOTTOMLEFT"}, {"TOPRIGHT", "BOTTOMRIGHT"} }) do
		local strip = PanelFill(b.expiryFrame, "OVERLAY", 1, 0.15, 0.12)
		strip:SetPoint(edge[1])
		strip:SetPoint(edge[2])
		if i <= 2 then
			strip:SetHeight(2)
		else
			strip:SetWidth(2)
		end
	end
	b.expiryFrame:Hide()
	b.expiry = b.expiryFrame:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	b.expiry:SetPoint("TOPLEFT", 2, -2)
	b.expiry:SetTextColor(1, 0.25, 0.25)
	b.searchOverlay = b:CreateTexture(nil, "OVERLAY", nil, 4)
	b.searchOverlay:SetAllPoints()
	b.searchOverlay:SetColorTexture(0, 0, 0, 0.70)
	b.searchOverlay:Hide()
	buttons[i] = b
	return b
end

local function GroupHeading(index)
	if headings[index] then return headings[index] end
	local h = Control("PostAndStowHeading" .. index, content, "")
	h.fill:SetColorTexture(1, 1, 1, 0.06)
	h.label:ClearAllPoints()
	h.label:SetPoint("TOPLEFT", 19, -4)
	h.label:SetPoint("TOPRIGHT", -6, -4)
	h.label:SetHeight(15)
	h.label:SetJustifyH("LEFT")
	h.label:SetWordWrap(false)
	h.mark = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	h.mark:SetPoint("TOPLEFT", 5, -4)
	h:SetScript("OnClick", function(self)
		if not self.category then return end
		local folded = PostAndStowDB.collapsed
		folded[self.category] = not folded[self.category] or nil
		Refresh()
	end)
	headings[index] = h
	return h
end

local function DrawStack(number, index, position, y, matches, result)
	local slot = result or cells[index]
	local b = GetButton(number)
	local col, row = (position - 1) % gridCols, math.floor((position - 1) / gridCols)
	b:SetSize(SIZE, SIZE)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", col * (SIZE + GAP), -y - row * (SIZE + GAP))
	b.slot = slot
	b.combined = nil
	local texture = slot.texture
	if not texture and slot.itemID and C_Item and C_Item.GetItemIconByID then
		texture = C_Item.GetItemIconByID(slot.itemID)
	end
	b.icon:SetTexture(texture or 134400)
	b.icon:SetTexCoord(0.0625, 0.9375, 0.0625, 0.9375)
	b.icon:SetDesaturated(not not (slot.cod or slot.isGM))
	b.count:SetText((slot.count or 0) > 1 and slot.count or "")
	local quality = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[slot.quality]
	if quality and slot.quality ~= 1 then
		b.edge:SetColorTexture(quality.r, quality.g, quality.b, 0.85)
	else
		b.edge:SetColorTexture(0.28, 0.33, 0.32, 1)
	end
	local urgent = slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS
	b.expiry:SetText(urgent and DaysText(slot.daysLeft) or "")
	b.expiryFrame:SetShown(not not urgent)
	b.searchOverlay:SetShown(not matches)
	b:Show()
end

local warnedThisVisit = false
local function LetterRow(titles, i, letter, y)
	local h = GroupHeading(titles)
	local parts = { letter.subject ~= "" and letter.subject or ("Mail " .. i) }
	if letter.cod then
		parts[#parts + 1] = "C.O.D. " .. MoneyText(letter.cod)
	elseif (letter.money or 0) > 0 then
		parts[#parts + 1] = MoneyText(letter.money)
	end
	if letter.isGM then parts[#parts + 1] = "GM mail" end
	if letter.daysLeft and letter.daysLeft <= EXPIRY_DAYS then
		parts[#parts + 1] = "|cffff655d" .. DaysText(letter.daysLeft) .. " left|r"
	end
	h.category = nil
	h:EnableMouse(false)
	h.mark:SetText("")
	h.label:SetText(table.concat(parts, "   "))
	h:ClearAllPoints()
	h:SetPoint("TOPLEFT", 0, -y)
	h:SetPoint("TOPRIGHT", 0, -y)
	h:SetHeight(22)
	h:Show()
	return y + 26
end

local function RenderUrgent()
	local order, byMail = {}, {}
	for i, letter in ipairs(letters) do
		if letter.daysLeft and letter.daysLeft <= EXPIRY_DAYS then
			order[#order + 1] = i
			byMail[i] = {}
		end
	end
	table.sort(order, function(a, b)
		if letters[a].daysLeft == letters[b].daysLeft then return a < b end
		return letters[a].daysLeft < letters[b].daysLeft
	end)
	for _, index in ipairs(mailOrder) do
		local slot = cells[index]
		local stacks = slot and byMail[slot.mail]
		if stacks then stacks[#stacks + 1] = index end
	end
	local y, used, titles = 0, 0, 0
	for _, i in ipairs(order) do
		local letter, stacks = letters[i], byMail[i]
		local position = 0
		for _, index in ipairs(stacks) do
			if Matches(cells[index], letter) then
				if position == 0 then
					titles = titles + 1
					y = LetterRow(titles, i, letter, y)
				end
				position = position + 1
				used = used + 1
				DrawStack(used, index, position, y, true)
			end
		end
		if #stacks == 0 and Matches(nil, letter) then
			titles = titles + 1
			y = LetterRow(titles, i, letter, y)
		end
		y = y + math.ceil(position / gridCols) * (SIZE + GAP)
	end
	return y, used, titles, byMail
end

local function DrawMailStack(combined, index, used, position, y)
	local slot = cells[index]
	local key = PostAndStowDB.combineMail and not source and not slot.cod and not slot.isGM and slot.link
	local pile = key and combined[key]
	if pile then
		pile.indices[#pile.indices+1] = index
		pile.count = pile.count + (slot.count or 1)
		pile.button.combined = pile.indices
		pile.button.count:SetText(pile.count)
	else
		position = position + 1
		used = used + 1
		DrawStack(used, index, position, y, true)
		if key then combined[key] = {indices={index}, count=slot.count or 1, button=buttons[used]} end
	end
	return used, position
end

local function RenderMail(y, used, titles, urgent)
	local occupied, combined, position, matches = {}, {}, 0, used
	for _, index in ipairs(mailOrder) do
		local slot = cells[index]
		if slot and slot.mail then occupied[slot.mail] = true end
		if slot and not urgent[slot.mail] and Matches(slot, letters[slot.mail]) then
			matches = matches + 1
			used, position = DrawMailStack(combined, index, used, position, y)
		end
	end
	y = y + math.ceil(position / gridCols) * (SIZE + GAP)
	for i, letter in ipairs(letters) do
		if not occupied[i] and not urgent[i] and Matches(nil, letter) then
			titles = titles + 1
			y = LetterRow(titles, i, letter, y)
		end
	end
	return y, used, titles, matches
end

local empty = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
empty:SetPoint("CENTER")
empty:SetTextColor(0.75, 0.75, 0.75)

local function DrawAccountResults()
	local names, seen = {}, {}
	for _, records in ipairs({PostAndStowDB.chars, PostAndStowDB.inventories}) do
		for name in pairs(records) do
			if not seen[name] then names[#names+1] = name; seen[name] = true end
		end
	end
	table.sort(names)
	local used, titles, y = 0, 0, 0
	for _, owner in ipairs(names) do
		local inv = PostAndStowDB.inventories[owner] or {}
		for _, location in ipairs({"Bags", "Bank", "Mail"}) do
			local record = location == "Mail" and PostAndStowDB.chars[owner] or inv[location]
			local count = 0
			for _, item in ipairs(record and record.items or {}) do
				if Matches(item) then
					if count == 0 then
						titles = titles + 1
						local h = GroupHeading(titles)
						h.category = nil
						h:EnableMouse(false)
						h.mark:SetText("")
						h.label:SetText(CharLabel(owner) .. "   " .. location)
						h:ClearAllPoints()
						h:SetPoint("TOPLEFT", 0, -y)
						h:SetPoint("TOPRIGHT", 0, -y)
						h:SetHeight(22)
						h:Show()
						y = y + 25
					end
					used, count = used+1, count+1
					local result = {saved=true, inventory=true, name=item.name, link=item.link, itemID=item.itemID,
						texture=item.texture, count=item.count, quality=item.quality}
					DrawStack(used, nil, count, y, true, result)
				end
			end
			y = y + math.ceil(count / gridCols) * (SIZE + GAP)
		end
	end
	return y, used, titles, used
end

function Refresh()
	if not window:IsShown() then return end
	local n = #slots
	local layout = source and (PostAndStowDB.inventoryLayout or "category") or PostAndStowDB.viewMode
	local mailView = layout == "mail"
	modeButtons.mail.label:SetText(source and "Grid" or "Mail")
	viewTitle:SetText(source or "Mail Box")
	for kind, button in pairs(sourceButtons) do
		local active = kind == source
		button.returnIcon:SetShown(active)
		for _, pixel in ipairs(button.pixels) do pixel:SetShown(not active) end
		if GameTooltip:IsOwned(button) then GameTooltip:SetText(active and "Back to Post & Stow" or kind) end
	end
	for mode, b in pairs(modeButtons) do
		local active = mode == (mailView and "mail" or "category")
		b.fill:SetColorTexture(0.60, 0.09, 0.12, active and 0.62 or 0.18)
		b.label:SetTextColor(active and 1 or 0.78, active and 1 or 0.78, active and 1 or 0.78)
	end
	local accountSearch = PostAndStowDB.searchAllCharacters and filter ~= ""
	tick:SetShown(not not PostAndStowDB.searchAllCharacters)
	local y, used, titles, urgentMail = 0, 0, 0, {}
	if not accountSearch then y, used, titles, urgentMail = RenderUrgent() end
	local matching = used
	if accountSearch then
		y, used, titles, matching = DrawAccountResults()
	elseif mailView then
		y, used, titles, matching = RenderMail(y, used, titles, urgentMail)
	else
		for _, group in ipairs(sections) do
			local live, hits, urgent = 0, 0, 0
			local matched = {}
			for _, index in ipairs(group) do
				local slot = cells[index]
				if slot and not urgentMail[slot.mail] then
					live = live + 1
					matched[index] = Matches(slot)
					if matched[index] then hits = hits + 1 end
					if slot.daysLeft and slot.daysLeft <= EXPIRY_DAYS then urgent = urgent + 1 end
				end
			end
			matching = matching + hits
			if hits > 0 then
				titles = titles + 1
				local h = GroupHeading(titles)
				local collapsed = PostAndStowDB.collapsed[group.label]
				local quantity = (filter ~= "" and hits .. "/" or "") .. live
				local label = group.label .. "  |cffafbab6" .. quantity .. "|r"
				if urgent > 0 then label = label .. "   |cffff766b" .. urgent .. " expiring|r" end
				h.category = group.label
				h:EnableMouse(true)
				h.label:SetText(label)
				h.mark:SetText(collapsed and "+" or "-")
				h:ClearAllPoints()
				h:SetPoint("TOPLEFT", 0, -y)
				h:SetPoint("TOPRIGHT", 0, -y)
				h:SetHeight(22)
				h:Show()
				y = y + 25
				if not collapsed then
					local position, combined = 0, {}
					for _, index in ipairs(group) do
						if matched[index] then
							used, position = DrawMailStack(combined, index, used, position, y)
						end
					end
					y = y + math.ceil(position / gridCols) * (SIZE + GAP)
				end
				y = y + 4
			end
		end
	end
	for i = used + 1, #buttons do
		buttons[i].slot = nil
		buttons[i]:Hide()
	end
	for i = titles + 1, #headings do
		headings[i]:Hide()
	end
	Layout(gridCols, y)
	local saved = (viewing or not atMailbox) and PostAndStowDB.chars[viewing or charKey]
	local message
	if not atMailbox and not saved then message = "Open this character's mailbox once to save its inbox."
	elseif atMailbox and not viewing and not inboxLoaded then message = "Loading inbox..."
	elseif filter ~= "" and (n > 0 or #letters > 0) then message = "No matching items"
	elseif mailView and legacySnapshot then message = "Visit this character's mailbox to refresh the saved mail."
	else message = mailView and "No mail" or "No item attachments" end
	local record = source and PostAndStowDB.inventories[viewing or charKey]
	local snapshot = record and record[source]
	if source then
		message = not snapshot and ("Open this character's " .. source:lower() .. " once to save its contents.")
			or (n > 0 and "No matching items" or "Empty " .. source:lower())
	end
	empty:SetText(accountSearch and "No matching items across saved characters" or message)
	empty:SetShown(titles == 0 and used == 0)

	local countLabel = n == 1 and " stack" or " stacks"
	local countSummary = (filter == "" and "" or matching .. " / ") .. n .. countLabel
	if source and not accountSearch then
		local free = snapshot and snapshot.freeSlots
		countSummary = countSummary .. "   /   " .. (free and (free .. (free == 1 and " open slot" or " open slots")) or "Open slots unknown")
	end
	countText:SetText(countSummary)
	if totalMoney > 0 and coinStatus == "Coins collected" then coinStatus = nil end
	coins:SetShown(not source and not accountSearch)
	moneyText:SetShown(not source and not accountSearch)
	if accountSearch then
		countText:SetText(matching .. (matching == 1 and " matching stack" or " matching stacks"))
		statusText:SetText("All characters")
	elseif source then
		statusText:SetText(snapshot and ("Last seen " .. AgeText(time() - snapshot.time) .. " ago") or "No saved inventory")
	elseif saved then
		statusText:SetText("as of " .. AgeText(time() - saved.time) .. " ago, view only")
	elseif viewing then
		statusText:SetText("No saved inbox")
	else
		statusText:SetText(coinRun and "Collecting coins..." or takeAll and "Taking items..." or coinStatus or "")
	end
	moneyText:SetText(MoneyText(totalMoney))
	local canCollect = atMailbox and inboxLoaded and not viewing and totalMoney > 0
		and not coinRun and not takeAll and busy == 0 and TakeInboxMoney ~= nil
	coins:SetEnabled(not not canCollect)
	coins:SetAlpha(canCollect and 1 or 0.48)

	if GameTooltip:IsShown() then
		local owner = GameTooltip:GetOwner()
		if owner and owner.slot and owner:IsMouseOver() then OnEnter(owner) end
	end
end

allChars:SetScript("OnClick", function()
	PostAndStowDB.searchAllCharacters = not PostAndStowDB.searchAllCharacters
	scrollBar:SetValue(0)
	Refresh()
end)
addon.RefreshMailView = Refresh
search:HookScript("OnTextChanged", function(self)
	local value = self:GetText() or ""
	hint:SetShown(value == "")
	clear:SetShown(value ~= "")
	filter = strtrim(value):lower():gsub("%s+", " ")
	scrollBar:SetValue(0)
	Refresh()
end)

-- shows the inbox of the chosen character: your own (live) or a remembered one
local function View(name)
	coinRun, coinStatus = nil, nil
	viewing = (name ~= charKey) and name or nil
	takeAll = nil
	charDropDown.label:SetText(CharLabel(name))
	Scan()
	Arrange()
	Refresh()
end

local picker = CreateFrame("Frame", "PostAndStowCharacterMenu", window)
picker:Hide()
picker:SetFrameStrata("FULLSCREEN_DIALOG")
picker:SetPoint("TOPLEFT", charDropDown, "BOTTOMLEFT", 0, -2)
picker:SetWidth(240)
picker:EnableMouse(true)
picker:EnableMouseWheel(true)
addon.SkinPopup(picker)
local choices, names, first = {}, {}, 1
local PAGE = 8
local previous = Control(nil, picker, "Previous")
local nextPage = Control(nil, picker, "Next")
previous:SetSize(96, 21)
nextPage:SetSize(96, 21)
previous:SetPoint("BOTTOMLEFT", 4, 3)
nextPage:SetPoint("BOTTOMRIGHT", -4, 3)

local function NextMailExpiry(saved, now)
	if not saved or not saved.time then return false end
	local age = math.max(0, now - saved.time) / 86400
	local soonest
	for _, letter in ipairs(saved.letters or saved.items or {}) do
		if letter.daysLeft then
			local left = letter.daysLeft - age
			if left > 0 and left <= EXPIRY_DAYS and (not soonest or left < soonest) then soonest = left end
		end
	end
	return soonest
end

local function PickerTooltip(row)
	local saved = PostAndStowDB.chars[row.character]
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(saved and saved.time and ("Mailbox last checked: " .. date("%b %d, %Y %H:%M", saved.time))
		or "Mailbox has not been checked yet.")
	GameTooltip:Show()
end

local function DrawPicker()
	local visible = math.min(PAGE, #names - first + 1)
	for i = 1, visible do
		local row = choices[i]
		if not row then
			row = Control("PostAndStowCharacterChoice" .. i, picker, "")
			row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 24)
			row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 24)
			row:SetHeight(23)
			row.label:ClearAllPoints()
			row.label:SetPoint("LEFT", 7, 0)
			row.label:SetPoint("RIGHT", -7, 0)
			row.label:SetJustifyH("LEFT")
			row.label:SetWordWrap(false)
			row:SetScript("OnClick", function(self)
				picker:Hide()
				View(self.character)
			end)
			row.expiring = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			row.expiring:SetPoint("RIGHT", -7, 0)
			row.expiring:SetTextColor(1, .46, .42)
			row.expiring:SetText("Expiring")
			row:SetScript("OnEnter", PickerTooltip)
			row:SetScript("OnLeave", function() GameTooltip:Hide() end)
			choices[i] = row
		end
		row.character = names[first + i - 1]
		local expiring = NextMailExpiry(PostAndStowDB.chars[row.character], time())
		row.expiring:SetShown(expiring)
		row.label:ClearAllPoints()
		row.label:SetPoint("LEFT", 7, 0)
		if expiring then row.label:SetPoint("RIGHT", row.expiring, "LEFT", -8, 0)
		else row.label:SetPoint("RIGHT", -7, 0) end
		row.label:SetText(CharLabel(row.character, true))
		if GameTooltip:IsOwned(row) then PickerTooltip(row) end
		local selected = row.character == (viewing or charKey)
		row.fill:SetColorTexture(1, 1, 1, selected and .16 or 0)
		row:Show()
	end
	for i = visible + 1, #choices do choices[i]:Hide() end
	local pages = #names > PAGE
	picker:SetHeight(8 + visible * 24 + (pages and 25 or 0))
	previous:SetShown(pages)
	nextPage:SetShown(pages)
	previous:SetEnabled(first > 1)
	nextPage:SetEnabled(first + PAGE <= #names)
end

local function ChangePage(direction)
	first = math.max(1, math.min(1 + math.floor((#names - 1) / PAGE) * PAGE, first + direction * PAGE))
	DrawPicker()
end
previous:SetScript("OnClick", function() ChangePage(-1) end)
nextPage:SetScript("OnClick", function() ChangePage(1) end)
picker:SetScript("OnMouseWheel", function(_, delta) ChangePage(delta > 0 and -1 or 1) end)
picker:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
picker:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
picker:SetScript("OnEvent", function(self)
	if not self:IsMouseOver() and not charDropDown:IsMouseOver() then self:Hide() end
end)
charDropDown:SetScript("OnClick", function()
	if picker:IsShown() then picker:Hide(); return end
	wipe(names)
	for name in pairs(PostAndStowDB.chars) do
		if name ~= charKey then names[#names + 1] = name end
	end
	for name in pairs(PostAndStowDB.inventories) do
		if name ~= charKey and not PostAndStowDB.chars[name] then names[#names+1] = name end
	end
	table.sort(names)
	table.insert(names, 1, charKey)
	first = 1
	for i, name in ipairs(names) do
		if name == viewing then first = 1 + math.floor((i - 1) / PAGE) * PAGE end
	end
	DrawPicker()
	picker:Show()
end)

for mode, b in pairs(modeButtons) do
	b:SetScript("OnClick", function()
		if source then PostAndStowDB.inventoryLayout = mode else PostAndStowDB.viewMode = mode end
		picker:Hide()
		scrollBar:SetValue(0)
		Refresh()
	end)
end

-- White pixel pictograms on the standard control background.
local sourceArt = {
	Bags = {"  ####  ", " ##  ## ", "########", "#      #", "########", "#  ##  #", "#      #", " ###### "},
	Bank = {"  ####  ", " ###### ", "########", " # ## # ", " # ## # ", " # ## # ", "########", "########"},
}
window:SetClampRectInsets(-30, 0, 30, 0)
for i, kind in ipairs({"Bags", "Bank"}) do
	local button = Control(nil, window, "")
	sourceButtons[kind] = button
	button:SetSize(26, 26)
	button.pixels = {}
	local r, g, b, alpha = button.label:GetTextColor()
	button.returnIcon = ControlGlyph(button, 25, 16)
	button.returnIcon:SetVertexColor(1, .35, .33)
	button.returnIcon:Hide()
	button:SetPoint("TOPRIGHT", window, "TOPLEFT", -4, -(i-1)*29)
	for y, line in ipairs(sourceArt[kind]) do
		for x = 1, #line do
			if line:sub(x,x) == "#" then
				local pixel = PanelFill(button, "ARTWORK", r, g, b, (alpha or 1) * .78)
				button.pixels[#button.pixels+1] = pixel
				pixel:SetSize(2, 2)
				pixel:SetPoint("TOPLEFT", 5+(x-1)*2, -5-(y-1)*2)
			end
		end
	end
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(source == kind and "Back to Post & Stow" or kind)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	button:SetScript("OnClick", function()
		source = source ~= kind and kind or nil
		scrollBar:SetValue(0)
		View(viewing or charKey)
	end)
end

function inventory.save(kind)
	if not charKey or not PostAndStowDB or not PostAndStowDB.inventories then return end
	local snapshot = inventory.capture(kind)
	if not snapshot then return end
	local record = PostAndStowDB.inventories[charKey] or MyDetails()
	PostAndStowDB.inventories[charKey] = record
	record[kind] = snapshot
	if source == kind and not viewing and window:IsShown() then Scan(); Arrange(); Refresh() end
end

window:SetScript("OnShow", function()
	Anchor()
	source = nil
	viewing = nil -- always starts on your own inbox
	charDropDown.label:SetText(charKey and CharLabel(charKey) or "")
	Scan()
	Arrange() -- opening the window puts the items in order
	Refresh()
end)
window:SetScript("OnHide", function()
	FinishDrag()
	picker:Hide()
	search:ClearFocus()
	coinRun, coinStatus, takeAll = nil, nil, nil
end)

-- shows / hides the window (the tab, the Baganator button and /postandstow)
local function Toggle()
	local open = not window:IsShown()
	window:SetShown(open)
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
end

---------------------------------------------------------------------------
-- BUTTON IN BAGANATOR'S BAG WINDOW (only when Baganator is installed)
---------------------------------------------------------------------------
local bagButton
local function MakeBaganatorButton()
	if bagButton or not (Baganator and Baganator.API and Baganator.API.RegisterRegion) then return end
	-- same template as Baganator's own buttons at the top of the bag window
	bagButton = CreateFrame("Button", "PostAndStowBaganatorButton", UIParent, "BaganatorTooltipIconButtonTemplate")
	bagButton.tooltipHeader = "Post & Stow"
	bagButton.tooltipText = "Items in your mailbox"
	bagButton.Icon = bagButton:CreateTexture(nil, "ARTWORK")
	bagButton.Icon:SetSize(18, 18)
	bagButton.Icon:SetPoint("CENTER")
	Glyph(bagButton.Icon, 24)
	bagButton:SetScript("OnClick", Toggle)
	-- Baganator moves the button into its window; keep it above the window's border like its own buttons
	hooksecurefunc(bagButton, "SetParent", function(self) self:SetFrameLevel(700) end)
	if Baganator.Skins and Baganator.Skins.AddFrame then
		Baganator.Skins.AddFrame("IconButton", bagButton, { "postAndStow" }) -- follows Baganator's skin
	end
	-- "bottom_left" = the row of buttons at the bottom left (Baganator 864 no longer shows "top_left" regions)
	Baganator.API.RegisterRegion("Post & Stow", "PostAndStow", "backpack", "bottom_left", bagButton)
	-- choosing a character in Baganator's "All Characters" list shows that character's inbox here too (only while open)
	if Baganator.CallbackRegistry then
		Baganator.CallbackRegistry:RegisterCallback("CharacterSelect", function(_, character)
			if not window:IsShown() or type(character) ~= "string" then return end
			local who = character:match("^[^-]+") -- "Name Surname", without the realm (Baganator writes it differently)
			if who == charKey:match("^[^-]+") then View(charKey) return end
			for name in pairs(PostAndStowDB.chars) do
				if name:match("^[^-]+") == who then View(name) return end
			end
			View(who .. "-" .. (GetRealmName() or "")) -- not remembered: shows an empty inbox with a note
		end, window)
	end
	if Baganator.API.RequestLayoutUpdate then Baganator.API.RequestLayoutUpdate() end
end

---------------------------------------------------------------------------
-- TAB UNDER THE MAILBOX (shows / hides the window)
---------------------------------------------------------------------------
local tab
local function MakeTab()
	if tab or not MailFrame or not MailFrameTab2 then return end
	tab = Control("PostAndStowTab", MailFrame, "Post & Stow")
	tab:SetSize(114, 25)
	tab:SetPoint("LEFT", MailFrameTab2, "RIGHT", 4, 0)
	local icon = ControlGlyph(tab, 24, 15)
	icon:ClearAllPoints()
	icon:SetPoint("LEFT", 7, 0)
	tab.label:ClearAllPoints()
	tab.label:SetPoint("LEFT", icon, "RIGHT", 5, 0)
	local indicator = PanelFill(tab, "ARTWORK", 0.85, 0.20, 0.23)
	indicator:SetPoint("TOPLEFT")
	indicator:SetPoint("TOPRIGHT")
	indicator:SetHeight(2)
	local function UpdateTab()
		local selected = atMailbox and window:IsShown()
		indicator:SetShown(selected)
		tab.fill:SetColorTexture(0, 0, 0, 0.54)
		tab.label:SetTextColor(0.92, 0.92, 0.92)
	end
	window:HookScript("OnShow", UpdateTab)
	window:HookScript("OnHide", UpdateTab)
	UpdateTab()
	tab:SetScript("OnClick", Toggle)
	MailFrame:HookScript("OnHide", function()
		atMailbox = false -- the game does not always send MAIL_CLOSED when the mailbox closes
		window:Hide()
	end)
	if OpenMailFrame then
		OpenMailFrame:HookScript("OnShow", Anchor)
		OpenMailFrame:HookScript("OnHide", Anchor)
	end
end

---------------------------------------------------------------------------
-- EVENTS
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("MAIL_SHOW")
events:RegisterEvent("MAIL_CLOSED")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("MAIL_FAILED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("UI_ERROR_MESSAGE")
-- error messages that mean a take failed (the texts of the game, in its language)
local TAKE_ERRORS = {}
for _, name in ipairs({ "ERR_INV_FULL", "ERR_ITEM_MAX_COUNT", "ERR_MAIL_DATABASE_ERROR", "ERR_ITEM_UNIQUE_EQUIPPABLE",
	"ERR_ITEM_MAX_LIMIT_CATEGORY_COUNT_EXCEEDED_IS", "ERR_ITEM_MAX_LIMIT_CATEGORY_SOCKETED_EXCEEDED_IS" }) do
	if _G[name] then TAKE_ERRORS[_G[name]] = true end
end
events:SetScript("OnEvent", function(self, event, arg1, ...)
	if event == "ADDON_LOADED" then
		if arg1 == "PostAndStow" then
			PostAndStowDB = PostAndStowDB or {}
			if PostAndStowDB.openWithMailbox == nil then PostAndStowDB.openWithMailbox = not PostAndStowDB.closed end
			if PostAndStowDB.closeWithMailbox == nil then PostAndStowDB.closeWithMailbox = true end
			PostAndStowDB.chars = PostAndStowDB.chars or {} -- "Name-Realm" -> { time, money, items } as last seen in its mailbox
			local name, surname = UnitName("player")
			local sep = Constants and Constants.CharacterNameSeparatorConsts and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
			local fullName = (surname and surname ~= "") and (name .. sep .. surname) or name
			addon.playerName = fullName
			local realm = GetRealmName() or ""
			charKey = fullName .. "-" .. realm
			if realm == "" then
				-- since the game update of 2026-11-22 the realm name is empty: take the remembered inbox
				-- with the same name and surname (whatever realm it was saved with)
				for key in pairs(PostAndStowDB.chars) do
					if key:sub(1, #fullName + 1) == fullName .. "-" and key ~= fullName .. "-" then charKey = key break end
				end
				if charKey ~= fullName .. "-" then PostAndStowDB.chars[fullName .. "-"] = nil end -- a copy saved without the realm
			else
				-- older versions remembered the inbox under the first name only; drop that (saved again at the next mailbox)
				local old = name .. "-" .. realm
				if old ~= charKey then PostAndStowDB.chars[old] = nil end
			end
			PostAndStowDB.inventories = PostAndStowDB.inventories or {}
			PostAndStowDB.collapsed = PostAndStowDB.collapsed or {}
			SIZE = PostAndStowDB.size or DEFAULT_SIZE
			MakeBaganatorButton() -- Baganator is loaded before this addon (OptionalDeps in the .toc)
		end
		MakeTab() -- the mailbox may load before or after this addon
		return
	end
	if event == "PLAYER_LOGIN" then
		print("Post & Stow: Type /ps to open the main window.")
		local warnings, now = {}, time()
		for character, saved in pairs(PostAndStowDB.chars) do
			local left = NextMailExpiry(saved, now)
			if left then warnings[#warnings + 1] = { character = character, left = left } end
		end
		table.sort(warnings, function(a, b)
			if a.left == b.left then return a.character < b.character end
			return a.left < b.left
		end)
		for _, warning in ipairs(warnings) do
			print(("Post & Stow: %s has mail expiring in about %s (last mailbox check)."):format(warning.character:gsub("%-$", ""), DaysText(warning.left)))
		end
	elseif event == "GET_ITEM_INFO_RECEIVED" then
		if window:IsShown() and missingInfo[arg1] and (...) then
			GroupCells()
			Refresh()
		end
	elseif event == "MAIL_SHOW" then
		warnedThisVisit = false
		MakeTab()
		busy, takeAll = 0, nil
		inboxLoaded = false
		atMailbox = true
		if window:IsShown() then
			Anchor()
			View(viewing or charKey)
		elseif PostAndStowDB.openWithMailbox then
			window:Show()
		end
	elseif event == "MAIL_CLOSED" then
		atMailbox, inboxLoaded = false, false
		busy, takeAll, coinRun, coinStatus = 0, nil, nil, nil
		if PostAndStowDB.closeWithMailbox then
			window:Hide()
		elseif window:IsShown() then
			Anchor()
			View(viewing or charKey)
		end
	elseif event == "MAIL_INBOX_UPDATE" then
		if not atMailbox then return end
		busy = 0
		inboxLoaded = true
		-- read your own inbox (this also remembers it), even when the window is closed or shows another character
		local other = viewing
		viewing = nil
		Scan(true)
		if not warnedThisVisit then
			local count, soonest = 0, math.huge
			for _, letter in ipairs(letters) do
				if letter.daysLeft and letter.daysLeft <= EXPIRY_DAYS then
					count = count + 1
					soonest = math.min(soonest, letter.daysLeft)
				end
			end
			if count > 0 then
				warnedThisVisit = true
				print("|cffff766bPost & Stow:|r " .. count .. (count == 1 and " letter expires" or " letters expire")
					.. " within 72 hours. Earliest: " .. DaysText(soonest) .. ".")
			end
		end
		viewing = other
		if not window:IsShown() or not atMailbox then return end
		if viewing or source then Scan() end
		if source then Arrange(); Refresh(); return end
		Sync()
		Refresh()
		if takeAll then C_Timer.After(0.2, ContinueTakeAll) end
	elseif event == "MAIL_FAILED" or (event == "UI_ERROR_MESSAGE" and busy > 0 and TAKE_ERRORS[(...)]) then
		-- bags full, item unique, ... : stop taking (other error messages of the game are left alone;
		-- UI_ERROR_MESSAGE gives the error type first, its text second)
		if coinRun then StopCoins("Collection stopped. Try again.") end
		if takeAll or busy > 0 then
			busy, takeAll = 0, nil
			Reread(true)
		end
	end
end)

SLASH_POSTANDSTOW1 = "/postandstow"
SLASH_POSTANDSTOW2 = "/ps"
SlashCmdList.POSTANDSTOW = function(msg)
	local command, args = strtrim(msg or ""):match("^(%S*)%s*(.*)$")
	if command:lower() == "returns" then
		ManageReturnSenders(args)
		return
	end
	if (msg or ""):match("^%s*text") then
		-- for finding out why the search does not find something: what is searched in for each item
		print("Post & Stow: tooltip reading " .. ((C_TooltipInfo and C_TooltipInfo.GetHyperlink) and "available" or "NOT available in this client"))
		for i = 1, math.min(#slots, 3) do
			print(i .. ": " .. SearchText(slots[i]):gsub("\n", " / "))
		end
		return
	end
	if (msg or ""):match("^%s*bag") then
		-- for finding out why the button in Baganator's bag window cannot be seen
		if not bagButton then
			print("Post & Stow: no Baganator button (Baganator " .. ((Baganator and Baganator.API and Baganator.API.RegisterRegion) and "found" or "NOT found") .. ")")
		else
			local parent = bagButton:GetParent()
			print("Post & Stow: Baganator button - in " .. tostring(parent and parent:GetName()) .. ", shown " .. tostring(bagButton:IsVisible())
				.. ", level " .. bagButton:GetFrameLevel() .. ", width " .. math.floor(bagButton:GetWidth()) .. ", placed " .. tostring(bagButton:GetNumPoints() > 0))
		end
		return
	end
	if (msg or ""):match("^%s*forget") then
		if viewing then
			local name = viewing
			PostAndStowDB.chars[name] = nil
			View(charKey)
			print("Post & Stow: forgot the remembered inbox of " .. name)
		else
			print("Post & Stow: first choose another character in the window's drop-down.")
		end
		return
	end
	if strtrim(msg or "") == "" then
		Toggle()
		return
	end
	local size = tonumber((msg or ""):match("^%s*size%s+(%d+)"))
	if size and size >= 24 and size <= 80 then
		SIZE = size
		PostAndStowDB.size = size
		if window:IsShown() then Anchor() Refresh() end
		print("Post & Stow: icon size " .. size)
	else
		print("Post & Stow: /postandstow   opens / closes the window (away from a mailbox: view only)")
		print("Post & Stow: /postandstow size N   (24-80, now " .. SIZE .. ", default " .. DEFAULT_SIZE .. ")")
		print("Post & Stow: /postandstow forget   forgets the remembered inbox of the character chosen in the drop-down")
	end
end

---------------------------------------------------------------------------
-- NEW VERSION NOTICE (the same in all of these addons). Every copy of this addon in your guild and
-- in your group (party, raid) tells its version in a hidden addon message (players do not see
-- these). Who hears a newer one than its own gets ONE line in the chat. Who has a newer one and hears an older one tells its
-- version back, so the news reaches also those who log in later. Nothing is downloaded or run:
-- the message is read only as a version number, and the line in the chat is our own text.
-- The version is "## Version" in the .toc: raise it with every release.
---------------------------------------------------------------------------
do
	local ADDON_NAME, TITLE = "PostAndStow", "Post & Stow"
	local PREFIX = "7niPostAndStow"  -- addon message prefix (at most 16 characters)
	local WEBSITE = "https://7ni.ne"
	local MY_VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "0"
	local toldNewer          -- the newer version was already told in this session
	local lastSameHeard = {} -- channel -> when someone there last told the same version as ours (then we need not tell it)
	local replyQueued = {}   -- channel -> we are about to tell our version back there

	local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

	-- "1.10" -> { 1, 10 }; nil when it is not a version number
	local function ParseVersion(v)
		if type(v) ~= "string" or Secret(v) or #v > 15 or not v:match("^%d+[%.%d]*$") then return nil end
		local parts = {}
		for n in v:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
		return parts
	end

	-- -1 = a older than b, 0 = the same, 1 = newer
	local function CompareVersions(a, b)
		for i = 1, math.max(#a, #b) do
			local x, y = a[i] or 0, b[i] or 0
			if x ~= y then return x > y and 1 or -1 end
		end
		return 0
	end

	-- the group you are in: an instance group (dungeon finder, battleground), a raid or a party
	local function GroupChannel()
		if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
		if IsInRaid() then return "RAID" end
		if IsInGroup() then return "PARTY" end
	end

	local CHANNELS = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true } -- where we tell our version
	local lastSent = {} -- channel -> when we last told our version there (at most once a minute)
	local function SendVersion(channel)
		if not CHANNELS[channel] or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
		if lastSent[channel] and GetTime() - lastSent[channel] < 60 then return end
		lastSent[channel] = GetTime()
		pcall(C_ChatInfo.SendAddonMessage, PREFIX, "v:" .. MY_VERSION, channel)
	end

	local function OnVersionMessage(text, channel)
		if type(text) ~= "string" or Secret(text) or Secret(channel) then return end
		local theirs, mine = ParseVersion(text:match("^v:(.+)$")), ParseVersion(MY_VERSION)
		if not theirs or not mine then return end
		local cmp = CompareVersions(theirs, mine)
		if cmp > 0 and not toldNewer then
			toldNewer = true
			print(TITLE .. ": a newer version " .. table.concat(theirs, ".") .. " is out (you have " .. MY_VERSION
				.. "). Project website: " .. WEBSITE)
		elseif cmp == 0 then
			lastSameHeard[channel] = GetTime()
		elseif cmp < 0 and CHANNELS[channel] and not replyQueued[channel] and GetTime() - (lastSameHeard[channel] or 0) > 60 then
			-- they have an older one: tell ours back, after a random moment, and only when nobody
			-- else with our version has told it meanwhile (so ten players do not all answer at once)
			replyQueued[channel] = true
			local asked = GetTime()
			C_Timer.After(2 + math.random() * 8, function()
				replyQueued[channel] = nil
				if (lastSameHeard[channel] or 0) < asked then SendVersion(channel) end
			end)
		end
	end

	local versionWatch = CreateFrame("Frame")
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
		versionWatch:RegisterEvent("CHAT_MSG_ADDON")
		versionWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
		versionWatch:RegisterEvent("GROUP_JOINED")
	end
	versionWatch:SetScript("OnEvent", function(self, event, prefix, text, channel)
		if event == "PLAYER_ENTERING_WORLD" then
			-- once after login, when the guild is known
			self:UnregisterEvent("PLAYER_ENTERING_WORLD")
			C_Timer.After(15, function() if IsInGuild() then SendVersion("GUILD") end end)
		elseif event == "GROUP_JOINED" then
			-- joined a party or a raid: tell those in it, a moment later (when the group is known)
			C_Timer.After(5, function() SendVersion(GroupChannel()) end)
		elseif not Secret(prefix) and prefix == PREFIX then
			OnVersionMessage(text, channel)
		end
	end)
end
