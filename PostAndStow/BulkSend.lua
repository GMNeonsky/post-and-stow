local _, addon = ...
-- Each click sends at most one letter. The queue is local to this mailbox visit.
local panel = CreateFrame("Frame", nil, PostAndStowWindow)
panel:SetSize(390, 365)
panel:SetPoint("CENTER", UIParent)
panel:SetFrameStrata("DIALOG")
panel:EnableMouse(true)
panel:Hide()

local function label(parent, text, x, y)
    local f = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f:SetPoint("TOPLEFT", x, y)
    f:SetText(text)
    return f
end
local function button(parent, caption, width)
    local b = addon.Control(nil, parent, caption)
    b:SetSize(width, 24)
    b:SetScript("OnDisable", function(self) self:SetAlpha(.45) end)
    b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    return b
end
local function field(parent)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetFontObject(GameFontHighlightSmall)
    box:SetTextInsets(9, 9, 0, 0)
    addon.PanelFill(box, "BACKGROUND", 0, 0, 0, .54):SetAllPoints()
    local line = addon.PanelFill(box, "BORDER", 1, 1, 1, .35)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    box:SetScript("OnEditFocusGained", function() line:SetColorTexture(1, 1, 1, .85) end)
    box:SetScript("OnEditFocusLost", function() line:SetColorTexture(1, 1, 1, .35) end)
    return box
end
addon.SkinPopup(panel)
local open = button(PostAndStowWindow, "Bulk send", 80)
open:SetPoint("TOPLEFT", PostAndStowWindow, "BOTTOMLEFT", 0, -2)
label(panel, "Bulk send", 12, -12)
label(panel, "To", 12, -47)
local recipient = field(panel)
recipient:SetSize(235, 24)
recipient:SetPoint("TOPLEFT", 47, -39)
recipient:SetAutoFocus(false)
local queueHint = label(panel, "Right-click or drag to add. Right-click here to remove.", 12, -70)
queueHint:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -12, -70)
queueHint:SetJustifyH("LEFT")
queueHint:SetWordWrap(true)
local status = label(panel, "", 12, -289)
local postage = label(panel, "", 12, -311)
local send = button(panel, "Send", 140)
send:SetPoint("BOTTOMRIGHT", -12, 12)
local prev = button(panel, "<", 32)
prev:SetPoint("BOTTOMLEFT", 12, 12)
local nextPage = button(panel, ">", 32)
nextPage:SetPoint("LEFT", prev, "RIGHT", 3, 0)
local close = button(panel, "", 24)
addon.ControlGlyph(close, 25, 16)
close:SetPoint("TOPRIGHT", -6, -5)

local queue, cells = {}, {}
local page, pending, sent, target = 1, nil, 0, nil
local settings = button(PostAndStowWindow, "Settings", 72)
settings:SetPoint("RIGHT", PostAndStowCategoryView, "LEFT", -3, 0)
settings:SetFrameLevel(PostAndStowTitleBar:GetFrameLevel() + 1)
local favorites = button(panel, "Favorites", 84)
favorites:SetPoint("LEFT", recipient, "RIGHT", 12, 0)

local namesPanel = CreateFrame("Frame", nil, PostAndStowWindow)
namesPanel:SetSize(340, 282)
namesPanel:SetPoint("CENTER", UIParent)
namesPanel:SetFrameStrata("FULLSCREEN_DIALOG")
namesPanel:SetClampedToScreen(true)
namesPanel:EnableMouse(true)
addon.SkinPopup(namesPanel)
namesPanel:Hide()
local heading = label(namesPanel, "", 12, -12)
local hint = label(namesPanel, "", 12, -42)
hint:SetPoint("TOPRIGHT", namesPanel, "TOPRIGHT", -12, -42)
hint:SetJustifyH("LEFT")
hint:SetWordWrap(true)
local nameBox = field(namesPanel)
nameBox:SetSize(218, 24)
nameBox:SetPoint("TOPLEFT", 16, -68)
nameBox:SetAutoFocus(false)
local add = button(namesPanel, "Add", 80)
add:SetPoint("LEFT", nameBox, "RIGHT", 10, 0)
local done = button(namesPanel, "", 24)
addon.ControlGlyph(done, 25, 16)
done:SetPoint("TOPRIGHT", -8, -6)
done:SetScript("OnClick", function() namesPanel:Hide() end)
local back = button(namesPanel, "<", 32)
back:SetPoint("BOTTOMLEFT", 12, 8)
local forward = button(namesPanel, ">", 32)
forward:SetPoint("LEFT", back, "RIGHT", 4, 0)
local pages = label(namesPanel, "", 98, -255)
local rows, listPage, choosing = {}, 1, false
local function refreshNames()
    local names = {}
    local me = addon.playerName and addon.playerName:lower()
    for _, value in pairs(PostAndStowDB.returnSenders or {}) do
        local targetName = choosing and Ambiguate and Ambiguate(value, "mail") or value
        if not choosing or targetName:lower() ~= me then names[#names+1] = value end
    end
    table.sort(names)
    local total = math.max(1, math.ceil(#names / #rows))
    listPage = math.min(total, math.max(1, listPage))
    for i, row in ipairs(rows) do
        row.name = names[(listPage-1)*#rows+i]
        row:SetShown(row.name ~= nil)
        if row.name then
            row.caption:SetText(row.name)
            row.action.label:SetText(choosing and "Select" or "Remove")
        end
    end
    pages:SetText(#names == 0 and "No saved characters" or listPage .. " / " .. total)
    back:SetEnabled(listPage > 1)
    forward:SetEnabled(listPage < total)
end
for i = 1, 5 do
    local row = CreateFrame("Frame", nil, namesPanel)
    row:SetPoint("TOPLEFT", 12, -100-(i-1)*28)
    row:SetSize(312, 25)
    row.caption = label(row, "", 0, -5)
    row.action = button(row, "", 80)
    row.action:SetPoint("RIGHT")
    row.caption:SetPoint("TOPRIGHT", row.action, "TOPLEFT", -8, -5)
    row.caption:SetJustifyH("LEFT")
    row.caption:SetWordWrap(false)
    row.action:SetScript("OnClick", function()
        if choosing then
            if not target and not pending then recipient:SetText(row.name) end
            namesPanel:Hide()
        else
            SlashCmdList.POSTANDSTOW("returns remove " .. row.name)
            refreshNames()
        end
    end)
    rows[i] = row
end
local function addName()
    local name = strtrim(nameBox:GetText())
    if name == "" then return end
    SlashCmdList.POSTANDSTOW("returns add " .. name)
    nameBox:SetText("")
    refreshNames()
end
add:SetScript("OnClick", addName)
nameBox:SetScript("OnEnterPressed", addName)
nameBox:SetScript("OnEscapePressed", function() namesPanel:Hide() end)
back:SetScript("OnClick", function() listPage = listPage-1; refreshNames() end)
forward:SetScript("OnClick", function() listPage = listPage+1; refreshNames() end)
local function preference(key, caption, y)
    local b = addon.Control(nil, namesPanel, caption)
    b:SetSize(312, 23)
    b:SetPoint("TOPLEFT", 12, y)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 26, 0)
    local box = addon.PanelFill(b, "BORDER", .58, .58, .58)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 4, 0)
    local inside = addon.PanelFill(b, "ARTWORK", 0, 0, 0)
    inside:SetSize(12, 12)
    inside:SetPoint("CENTER", box)
    local tick = b:CreateTexture(nil, "OVERLAY")
    tick:SetAllPoints(box)
    tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    tick:SetVertexColor(1, 1, 1)
    b:SetScript("OnShow", function() tick:SetShown(PostAndStowDB[key]) end)
    b:SetScript("OnClick", function()
        PostAndStowDB[key] = not PostAndStowDB[key]
        tick:SetShown(PostAndStowDB[key])
        if key == "combineMail" then addon.RefreshMailView() end
    end)
    return b
end
local openPref = preference("openWithMailbox", "Open Post & Stow when the mailbox opens", -282)
local closePref = preference("closeWithMailbox", "Close Post & Stow when the mailbox closes", -308)

local combinePref = preference("combineMail", "Combine matching mail stacks", -334)

local suggestions = CreateFrame("Frame", nil, namesPanel)
suggestions:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", 0, -2)
suggestions:SetWidth(312)
suggestions:SetFrameLevel(namesPanel:GetFrameLevel()+8)
addon.SkinPopup(suggestions)
suggestions:EnableMouse(true)
suggestions:Hide()
local contacts, options = {}, {}
local function remember(name, origin)
    if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return end
    name = strtrim(name)
    if name ~= "" and not contacts[name:lower()] then contacts[name:lower()] = {name=name, origin=origin} end
end
local function rebuildContacts()
    wipe(contacts)
    for _, records in ipairs({PostAndStowDB.chars, PostAndStowDB.inventories}) do
        for key in pairs(records) do remember(key:match("^(.-)%-") or key, "Alt") end
    end
    local function contact(name, origin)
        if type(name) == "string" and not (issecretvalue and issecretvalue(name)) then
            remember(Ambiguate and Ambiguate(name, "mail") or name, origin)
        end
    end
    if IsInGuild() then
        for i = 1, GetNumGuildMembers() do contact(GetGuildRosterInfo(i), "Guild") end
    end
    if C_FriendList then
        for i = 1, C_FriendList.GetNumFriends() do
            local friend = C_FriendList.GetFriendInfoByIndex(i)
            if friend then contact(friend.name, "Friend") end
        end
    end
end
local function fillName(name)
    nameBox:SetText(name)
    nameBox:SetCursorPosition(#name)
    suggestions:Hide()
end
for i = 1, 5 do
    local row = addon.Control(nil, suggestions, "")
    row:SetSize(312, 23)
    row:SetPoint("TOPLEFT", 0, -(i-1)*23)
    row.label:ClearAllPoints()
    row.label:SetPoint("LEFT", 6, 0)
    row.label:SetPoint("RIGHT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetScript("OnClick", function(self) fillName(self.name) end)
    options[i] = row
end
local function suggest()
    local query = strtrim(nameBox:GetText()):lower()
    if query == "" or choosing or not nameBox:HasFocus() then suggestions:Hide(); return end
    local matches = {}
    for key, entry in pairs(contacts) do
        if key:sub(1,#query) == query then matches[#matches+1] = entry end
    end
    table.sort(matches, function(a,b) return a.name < b.name end)
    local n = math.min(#matches, #options)
    for i, row in ipairs(options) do
        row:SetShown(i <= n)
        if i <= n then
            row.name = matches[i].name
            row.label:SetText(row.name .. "   |cffbbbbbb" .. matches[i].origin .. "|r")
        end
    end
    suggestions:SetHeight(math.max(1,n*23))
    suggestions:SetShown(n > 0)
end
nameBox:HookScript("OnTextChanged", function(_, user) if user then suggest() else suggestions:Hide() end end)
nameBox:HookScript("OnEditFocusGained", suggest)
nameBox:SetScript("OnTabPressed", function()
    if suggestions:IsShown() then fillName(options[1].name) end
end)
namesPanel:HookScript("OnHide", function() suggestions:Hide(); nameBox:ClearFocus() end)
namesPanel:RegisterEvent("GUILD_ROSTER_UPDATE")
namesPanel:RegisterEvent("FRIENDLIST_UPDATE")
namesPanel:SetScript("OnEvent", function()
    if namesPanel:IsVisible() and not choosing then rebuildContacts(); suggest() end
end)
local replay = button(namesPanel, "Replay tutorial", 130)
replay:SetPoint("BOTTOMLEFT", 12, 10)

do
    local steps = {
        {"Your mailbox", "Type /ps to open Post & Stow anywhere. Visit a mailbox to refresh your inbox or collect items."},
        {"Taking items", "Left-click a mail stack to take it. Right-click to review and confirm taking all matching stacks. With matching stacks combined, Shift-left-click a group to choose how many attachments to take."},
        {"Finding items on alts", "Check the box beside Search to look across characters. Open each character's bags and visit their bank to update what you can find. Use the Bags and Bank icons to browse their saved items."},
        {"Bulk send", "At a mailbox, open Bulk send and right-click or drag in stacks from your bags. Enter a recipient and check the queue postage. Send the first letter, then click Continue for each batch of up to 12 stacks."},
    }
    local guide = CreateFrame("Frame", nil, PostAndStowWindow)
    guide:Hide()
    guide:SetSize(350, 184)
    guide:SetPoint("CENTER", PostAndStowWindow)
    guide:SetClampedToScreen(true)
    guide:SetFrameStrata("FULLSCREEN_DIALOG")
    guide:EnableMouse(true)
    addon.SkinPopup(guide)
    local title = label(guide, "", 14, -14)
    local body = label(guide, "", 14, -45)
    body:SetPoint("TOPRIGHT", guide, "TOPRIGHT", -14, -45)
    body:SetJustifyH("LEFT")
    body:SetWordWrap(true)
    local skip = button(guide, "Close", 64)
    skip:SetPoint("BOTTOMLEFT", 12, 12)
    local nextStep = button(guide, "Next", 70)
    nextStep:SetPoint("BOTTOMRIGHT", -12, 12)
    local previous = button(guide, "Back", 64)
    previous:SetPoint("RIGHT", nextStep, "LEFT", -5, 0)
    local current
    local function showStep(index)
        current = index
        title:SetText(("Tutorial %d/%d   %s"):format(index, #steps, steps[index][1]))
        body:SetText(steps[index][2])
        previous:SetEnabled(index > 1)
        nextStep.label:SetText(index == #steps and "Done" or "Next")
        guide:Show()
    end
    previous:SetScript("OnClick", function() showStep(current - 1) end)
    nextStep:SetScript("OnClick", function()
        if current == #steps then guide:Hide() else showStep(current + 1) end
    end)
    skip:SetScript("OnClick", function() guide:Hide() end)
    replay:SetScript("OnClick", function()
        namesPanel:Hide()
        showStep(1)
    end)
    PostAndStowWindow:HookScript("OnShow", function()
        if PostAndStowDB and not PostAndStowDB.tutorialSeen then
            showStep(1)
            PostAndStowDB.tutorialSeen = true
        end
    end)
    PostAndStowWindow:HookScript("OnHide", function() guide:Hide() end)
end

local function showNames(selecting)
    choosing, listPage = selecting, 1
    namesPanel:SetHeight(selecting and 282 or 404)
    back:ClearAllPoints()
    back:SetPoint("TOPLEFT", 12, -250)
    openPref:SetShown(not selecting)
    closePref:SetShown(not selecting)
    replay:SetShown(not selecting)
    combinePref:SetShown(not selecting)
    if not selecting then
        rebuildContacts()
        if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        if C_FriendList and C_FriendList.ShowFriends then C_FriendList.ShowFriends() end
    end
    heading:SetText(selecting and "Favorite recipients" or "Post & Stow settings")
    hint:SetText(selecting and "Choose a saved character for this batch." or "Trusted characters and favorite recipients")
    nameBox:SetShown(not selecting)
    add:SetShown(not selecting)
    nameBox:SetText("")
    namesPanel:Show()
    refreshNames()
end
settings:SetScript("OnClick", function() showNames(false) end)
favorites:SetScript("OnClick", function() if not target and not pending then showNames(true) end end)
PostAndStowWindow:HookScript("OnHide", function() namesPanel:Hide() end)
panel:HookScript("OnHide", function() if choosing then namesPanel:Hide() end end)

local function info(bag, slot)
    local item = C_Container.GetContainerItemInfo(bag, slot)
    if not item then return end
    local guid = C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot))
    if guid then return item, guid end
end
local function selected(guid)
    for i, entry in ipairs(queue) do
        if entry.guid == guid then return i end
    end
end
local overlays, queuedSlots = {}, {}
local function markBagSlot(button, overlay)
    local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
    local slot = button:GetID()
    local entry = queuedSlots[bag] and queuedSlots[bag][slot]
    local marked = false
    if entry and button:IsVisible() and slot <= C_Container.GetContainerNumSlots(bag) then
        local item, guid = info(bag, slot)
        marked = guid == entry.guid and item.stackCount == entry.count
    end
    overlay.shade:SetShown(marked)
    overlay.check:SetShown(marked)
end

local function queuePostage(stackCount)
    if stackCount == 0 then return "0c" end
    local price = GetSendMailPrice and GetSendMailPrice()
    if not price then return "unavailable" end
    local attached = 0
    for slot = 1, ATTACHMENTS_MAX_SEND or 12 do
        if GetSendMailItem(slot) then attached = attached + 1 end
    end
    local total = math.floor(price * stackCount / math.max(1, attached) + 0.5)
    return addon.MoneyText(total)
end

local function render()
    if not panel:IsVisible() then return end
    wipe(queuedSlots)
    for _, entry in ipairs(queue) do
        queuedSlots[entry.bag] = queuedSlots[entry.bag] or {}
        queuedSlots[entry.bag][entry.slot] = entry
    end
    for button, overlay in pairs(overlays) do markBagSlot(button, overlay) end
    page = math.min(page, math.max(1, math.ceil(#queue / 40)))
    for i, cell in ipairs(cells) do
        local entry = queue[(page-1)*40+i]
        cell.entry = entry
        cell:SetShown(entry ~= nil)
        if entry then
            cell.icon:SetTexture(entry.icon)
            cell.count:SetText(entry.count > 1 and entry.count or "")
            local quality = entry.quality and ITEM_QUALITY_COLORS[entry.quality]
            if quality and entry.quality ~= 1 then cell.edge:SetColorTexture(quality.r, quality.g, quality.b, .85)
            else cell.edge:SetColorTexture(.28, .33, .32, 1) end
        end
    end
    prev:SetEnabled(page > 1)
    nextPage:SetEnabled(page*40 < #queue)
    postage:SetText("Estimated queue postage: " .. queuePostage(#queue))
    status:SetText(pending and "Waiting for mail confirmation..." or
        string.format("%d stacks queued   /   %d letters sent", #queue, sent))
    send.label:SetText((sent > 0 and "Continue" or "Send") .. " (" .. math.min(#queue, 12) .. ")")
    send:SetEnabled(not pending and #queue > 0)
    favorites:SetEnabled(not target and not pending)
end
for i = 1, 40 do
    local cell = CreateFrame("Button", nil, panel)
    cell:SetSize(32, 32)
    cell:SetPoint("TOPLEFT", 12 + (i-1)%10*36, -108-math.floor((i-1)/10)*42)
    addon.StyleSlot(cell)
    cell:RegisterForClicks("RightButtonUp")
    cell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.entry.link)
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cell:SetScript("OnClick", function(self)
        if pending then return end
        local entry = self.entry
        local index = selected(entry.guid)
        if index then table.remove(queue, index) end
        render()
    end)
    cells[i] = cell
end
-- An overlay consumes the right-click before the secure item button can use
-- or attach the stack. Its lifetime follows the live bag slot and this panel.
local dragOrigin
local function stackAt(button)
    if pending or not panel:IsVisible() or not MailFrame:IsShown() then return end
    local slot = button:GetID()
    local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
    if not bag or bag < 0 or bag > (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS)
        or slot < 1 or slot > C_Container.GetContainerNumSlots(bag) then return end
    local item, guid = info(bag, slot)
    if not item then return end
    if item.isBound or item.isLocked or not item.hyperlink then
        print("Post & Stow: This stack is bound, locked, or still loading.")
        return
    end
    return {bag=bag, slot=slot, guid=guid, link=item.hyperlink, count=item.stackCount,
        icon=item.iconFileID, quality=item.quality}
end
local function enqueue(entry)
    if not entry or pending or not panel:IsVisible() or not MailFrame:IsShown() or selected(entry.guid) then return end
    local item, guid = info(entry.bag, entry.slot)
    if not item or guid ~= entry.guid or item.stackCount ~= entry.count or item.isLocked or item.isBound then return end
    queue[#queue+1] = entry
    page = math.ceil(#queue / 40)
    render()
end

-- Native bag buttons own movement, splitting and placement. Observe the
-- original slot on mouse-down without performing a pickup ourselves.
local function bagOwnsLeftClick()
    return not IsControlKeyDown() or IsShiftKeyDown() or GetCursorInfo() ~= nil
end
local function rememberOrigin(button, mouse)
    if mouse ~= "LeftButton" then return end
    dragOrigin = nil
    if not panel:IsVisible() or pending or GetCursorInfo() or IsShiftKeyDown() or IsControlKeyDown() then return end
    local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
    local slot = button:GetID()
    if not bag or bag < 0 or bag > (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS) or slot < 1 then return end
    local item, guid = info(bag, slot)
    if item and not item.isBound and not item.isLocked and item.hyperlink then
        dragOrigin = {bag=bag, slot=slot, guid=guid, link=item.hyperlink, count=item.stackCount,
            icon=item.iconFileID, quality=item.quality}
    end
end
local function dropIntoQueue()
    local entry = dragOrigin
    local kind, id, link = GetCursorInfo()
    if not entry or kind ~= "item" or link ~= entry.link then return end
    dragOrigin = nil
    ClearCursor()
    -- The native pickup returns to its source before we record the stack.
    C_Timer.After(0, function() enqueue(entry) end)
end
panel:SetScript("OnReceiveDrag", dropIntoQueue)
panel:SetScript("OnMouseUp", function(_, mouse) if mouse == "LeftButton" then dropIntoQueue() end end)
for _, cell in ipairs(cells) do cell:SetScript("OnReceiveDrag", dropIntoQueue) end
local function routeLeftClick(overlay, pass)
    local outside = not panel:IsVisible()
    if overlay.passLeft == pass and overlay.outside == outside then return end
    overlay.outside = outside
    overlay.passLeft = pass
    if outside then
        overlay:SetPassThroughButtons("RightButton", "MiddleButton")
    elseif pass then
        overlay:SetPassThroughButtons("LeftButton", "MiddleButton")
    else
        overlay:SetPassThroughButtons("MiddleButton")
    end
end
panel:SetScript("OnEvent", function()
    local pass = bagOwnsLeftClick()
    for _, overlay in pairs(overlays) do routeLeftClick(overlay, pass) end
end)

local splitting
local function splitIntoStacks(request, size)
    if splitting or pending or InCombatLockdown() or GetCursorInfo() then return end
    local bag, slot, guid = request.bag, request.slot, request.guid
    local item, current = info(bag, slot)
    if not item or current ~= guid or item.stackCount ~= request.count or item.isLocked or selected(guid) then
        print("Post & Stow: Stack changed or is queued. Select it again.")
        return
    end
    if size < 1 or size >= item.stackCount or size ~= math.floor(size) then return end
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS
    local targets = {}
    local family = C_Item.GetItemFamily(item.itemID) or 0
    for id = 0, lastBag do
        local _, accepts = C_Container.GetContainerNumFreeSlots(id)
        if accepts == 0 or (accepts and bit.band(accepts, family) ~= 0) then
            for _, dest in ipairs(C_Container.GetContainerFreeSlots(id) or {}) do
                targets[#targets+1] = {bag=id, slot=dest}
            end
        end
    end
    local remaining = item.stackCount
    local needed = math.ceil(remaining / size) - 1
    if #targets < needed then
        print(("Post & Stow: Splitting %d into stacks of %d needs %d free slots. You have %d."):format(remaining, size, needed, #targets))
        return
    end
    if EUI_MainBagFrame and item.hyperlink then
        local key = item.hyperlink:gsub("(|Hitem:[^|]-):Player%-%d+%-%x+([:|])", "%1:%2", 1)
        EUI_MainBagFrame._unmergedLinks = EUI_MainBagFrame._unmergedLinks or {}
        EUI_MainBagFrame._unmergedLinks[key] = true
    end
    splitting = true
    local index, waiting, deadline = 1, false, 0
    local function stopSplit()
        splitting = nil
        print("Post & Stow: Split stopped. Check the remaining stack and free slots.")
    end
    local function step()
        if InCombatLockdown() or GetCursorInfo() then return stopSplit() end
        local src, current = info(bag, slot)
        if current ~= guid then return stopSplit() end
        local dest = targets[index]
        local placed = C_Container.GetContainerItemInfo(dest.bag, dest.slot)
        if waiting then
            if not src.isLocked and src.stackCount == remaining-size and placed and placed.itemID == item.itemID and placed.stackCount == size then
                remaining, index, waiting = remaining-size, index+1, false
                if remaining <= size then splitting = nil; return end
            elseif GetTime() >= deadline then return stopSplit() end
        else
            if src.isLocked or src.stackCount ~= remaining or placed then return stopSplit() end
            C_Container.SplitContainerItem(bag, slot, size)
            local kind, id = GetCursorInfo()
            if kind ~= "item" or id ~= item.itemID then return stopSplit() end
            C_Container.PickupContainerItem(dest.bag, dest.slot)
            waiting, deadline = true, GetTime()+3
        end
        C_Timer.After(.08, step)
    end
    step()
end

local chooseSplitSize = addon.MakeConfirmation(UIParent, "PostAndStowBagSplitSize", "Split stack", splitIntoStacks, true)
local function requestSplit(button)
    if splitting or pending or InCombatLockdown() or GetCursorInfo() then return end
    local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
    local slot = button:GetID()
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS
    if not bag or bag < 0 or bag > lastBag or slot < 1 then return end
    local item, guid = info(bag, slot)
    if not item or item.isLocked or item.stackCount < 2 then return end
    if selected(guid) then print("Post & Stow: Remove this stack from Bulk Send before splitting it."); return end
    chooseSplitSize(("Split all %d %s. How many items per new stack?"):format(item.stackCount, item.hyperlink or "items"),
        { bag=bag, slot=slot, guid=guid, count=item.stackCount, max=item.stackCount-1, default=1 })
end

local function visit(frame)
    if not frame or frame:IsForbidden() then return end
    -- Ellesmere grid and list slots store the bag on the parent and the
    -- slot on the ItemButton. Blizzard container buttons expose GetBagID.
    if frame:IsObjectType("Button") and (frame.GetBagID or frame:GetObjectType() == "ItemButton") then
        local overlay = overlays[frame]
        if not overlay then
            overlay = CreateFrame("Button", nil, frame)
            overlays[frame] = overlay
            overlay:SetAllPoints(frame)
            overlay.shade = addon.PanelFill(overlay, "ARTWORK", 0, 0, 0, .62)
            overlay.shade:SetAllPoints()
            overlay.check = overlay:CreateTexture(nil, "OVERLAY")
            overlay.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            overlay.check:SetSize(16, 16)
            overlay.check:SetPoint("TOPRIGHT", -1, -1)
            overlay:EnableMouse(true)
            overlay:RegisterForClicks("RightButtonUp", "LeftButtonUp")
            frame:HookScript("OnMouseDown", rememberOrigin)
            overlay:SetScript("OnClick", function(_, mouse)
                if mouse == "LeftButton" and IsControlKeyDown() and not IsShiftKeyDown() then
                    requestSplit(frame)
                elseif mouse == "RightButton" and panel:IsVisible() then
                    enqueue(stackAt(frame))
                end
            end)
            overlay:SetScript("OnEnter", function(self)
                local bag = frame.GetBagID and frame:GetBagID() or frame:GetParent():GetID()
                if bag and bag >= 0 and bag <= (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS) and frame:GetID() > 0 then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetBagItem(bag, frame:GetID())
                end
            end)
            overlay:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        routeLeftClick(overlay, bagOwnsLeftClick())
        overlay:SetFrameLevel(frame:GetFrameLevel()+8)
        overlay:Show()
        markBagSlot(frame, overlay)
        return
    end
    for _, child in ipairs({frame:GetChildren()}) do visit(child) end
end
local function connectBags()
    if InCombatLockdown() then panel:Hide(); return end
    visit(EUI_MainBagFrame)
    visit(EUI_ReagentBagFrame)
    visit(EUI_BagsWindowFrame)
    visit(ContainerFrameCombinedBags)
    for i = 1, NUM_CONTAINER_FRAMES or 13 do visit(_G["ContainerFrame"..i]) end
end
-- Outside Bulk Send, briefly enable only the Ctrl-left shortcut.
local modifiers = CreateFrame("Frame")
modifiers:RegisterEvent("MODIFIER_STATE_CHANGED")
modifiers:RegisterEvent("PLAYER_REGEN_DISABLED")
local function updateShortcut()
    if panel:IsVisible() then return end
    if IsControlKeyDown() and not IsShiftKeyDown() and not InCombatLockdown() and not GetCursorInfo() then
        connectBags()
        for _, overlay in pairs(overlays) do overlay.shade:Hide(); overlay.check:Hide() end
    else
        for _, overlay in pairs(overlays) do overlay:Hide() end
    end
end
modifiers:RegisterEvent("CURSOR_CHANGED")
modifiers:SetScript("OnEvent", updateShortcut)
local bagTicker
panel:HookScript("OnShow", function()
    panel:RegisterEvent("MODIFIER_STATE_CHANGED")
    panel:RegisterEvent("CURSOR_CHANGED")
    if OpenAllBags then OpenAllBags() end
    connectBags()
    if panel:IsVisible() then bagTicker = C_Timer.NewTicker(.3, connectBags) end
end)
panel:HookScript("OnHide", function()
    panel:UnregisterEvent("MODIFIER_STATE_CHANGED")
    panel:UnregisterEvent("CURSOR_CHANGED")
    dragOrigin = nil
    if bagTicker then bagTicker:Cancel(); bagTicker = nil end
    for _, overlay in pairs(overlays) do overlay:Hide() end
end)
prev:SetScript("OnClick", function() page = page-1; render() end)
nextPage:SetScript("OnClick", function() page = page+1; render() end)
close:SetScript("OnClick", function() panel:Hide() end)
open:SetScript("OnClick", function()
    if not MailFrame or not MailFrame:IsShown() then print("Post & Stow: Open a mailbox first."); return end
    panel:Show()
    if not target and recipient:GetText() == "" and SendMailNameEditBox then recipient:SetText(SendMailNameEditBox:GetText()) end
    render()
end)
local function stop(message)
    print("Post & Stow: " .. message)
    render()
end
local function sendConfirmed(request)
    if pending or #queue == 0 or not MailFrame:IsShown() then return end
    local name = strtrim(recipient:GetText())
    if name == "" or (target and name ~= target) then return stop("Enter the recipient before sending.") end
    if not panel:IsVisible() or name ~= request.recipient or #request.stacks ~= math.min(12, ATTACHMENTS_MAX_SEND or 12, #queue) then
        return stop("Recipient or batch changed. Review it and click Send again.")
    end
    for index, entry in ipairs(request.stacks) do
        if queue[index] ~= entry then return stop("Batch changed. Review it and click Send again.") end
    end
    if GetCursorInfo() or (C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()) then return stop("Finish the current mailbox action first.") end
    if (GetSendMailMoney() or 0) ~= 0 or (GetSendMailCOD() or 0) ~= 0 then return stop("Clear the money or COD on the outgoing draft first.") end
    local limit = math.min(12, ATTACHMENTS_MAX_SEND or 12)
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
        if GetSendMailItem(i) then return stop("Clear the outgoing draft attachments first.") end
    end
    local n = math.min(limit, #queue)
    for i = 1, n do
        local e = queue[i]
        local item, guid = info(e.bag, e.slot)
        if guid ~= e.guid or item.stackCount ~= e.count or item.isLocked or item.isBound then
            table.remove(queue, i)
            return stop("A stack changed or moved. It was removed. Review the queue before continuing.")
        end
    end
    for i = 1, n do
        local e = queue[i]
        C_Container.PickupContainerItem(e.bag, e.slot)
        if GetCursorInfo() == "item" then ClickSendMailItemButton(i) end
        if GetCursorInfo() then ClearCursor() end
        local _, _, _, count = GetSendMailItem(i)
        if GetSendMailItemLink(i) ~= e.link or count ~= e.count then
            return stop("Could not attach this batch. Clear the outgoing draft before retrying.")
        end
    end
    target, pending = name, n
    recipient:ClearFocus()
    recipient:Disable()
    render()
    SendMail(target, "Post & Stow (" .. (sent+1) .. ")", "")
end

local confirmBatch = addon.MakeConfirmation(panel, "PostAndStowSendConfirmation", "Send", sendConfirmed)
send:SetScript("OnClick", function()
    if pending or #queue == 0 or not panel:IsVisible() or not MailFrame:IsShown() then return end
    local name = strtrim(recipient:GetText())
    if name == "" then return stop("Enter the recipient before sending.") end
    if target and name ~= target then return stop("The recipient changed. Review the batch.") end
    local stacks = {}
    for i = 1, math.min(12, ATTACHMENTS_MAX_SEND or 12, #queue) do stacks[i] = queue[i] end
    local countText = #stacks == 1 and "1 stack" or #stacks .. " stacks"
    confirmBatch("Send this mail to " .. name:gsub("|", "||") .. "?\n" .. countText, {recipient = name, stacks = stacks})
end)
local events = CreateFrame("Frame")
for _, event in ipairs({"MAIL_SEND_SUCCESS","MAIL_FAILED","MAIL_CLOSED","BAG_UPDATE_DELAYED"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event)
    if event == "MAIL_CLOSED" then
        panel:Hide()
        wipe(queue)
        page, pending, sent, target = 1, nil, 0, nil
        recipient:Enable()
        recipient:SetText("")
    elseif pending and event == "MAIL_SEND_SUCCESS" then
        for i = 1, pending do table.remove(queue, 1) end
        sent, pending = sent+1, nil
        if #queue == 0 then recipient:Enable(); target = nil end
    elseif pending and event == "MAIL_FAILED" then
        pending = nil
        stop("Send failed. Check the draft and your bags before retrying.")
    end
    render()
end)
