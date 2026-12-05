local _, addon = ...
local inventory = {}
addon.inventory = inventory

local function containers(kind)
    local ids = {}
    if kind == "Bags" then
        for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do ids[#ids+1] = bag end
    elseif C_Bank.FetchPurchasedBankTabIDs then
        ids = C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character)
    else
        for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(Enum.BankType.Character) or {}) do
            ids[#ids+1] = tab.ID
        end
    end
    return ids
end

function inventory.capture(kind)
    local ids = containers(kind)
    if not ids or #ids == 0 then return end
    local items, capacity = {}, 0
    for _, bag in ipairs(ids) do
        local size = C_Container.GetContainerNumSlots(bag)
        if not size or (size == 0 and (bag == 0 or kind == "Bank")) then return end
        capacity = capacity + size
        for slot = 1, size do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                if not info.hyperlink or not info.itemID or not info.stackCount then return end
                items[#items+1] = { saved=true, inventory=true, itemID=info.itemID,
                    link=info.hyperlink, name=info.hyperlink:match("%[(.-)%]") or info.hyperlink,
                    count=info.stackCount, texture=info.iconFileID, quality=info.quality }
            elseif C_Container.GetContainerItemID(bag, slot) then
                return
            end
        end
    end
    return {items=items, freeSlots=capacity - #items, time=time()}
end

local frame = CreateFrame("Frame")
local bankOpen, queued = false, false
local function update()
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        if not inventory.save or not IsLoggedIn() then return end
        inventory.save("Bags")
        if bankOpen then inventory.save("Bank") end
    end)
end
for _, event in ipairs({"PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED"}) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event)
    if event == "BANKFRAME_OPENED" then bankOpen = true end
    if event == "BANKFRAME_CLOSED" then bankOpen = false; return end
    update()
end)
for _, fn in ipairs({"OpenBackpack", "OpenAllBags", "ToggleAllBags"}) do
    if type(_G[fn]) == "function" then hooksecurefunc(fn, update) end
end
