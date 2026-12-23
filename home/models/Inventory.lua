local math = require("math")

local Inventory = {}
Inventory.__index = Inventory

function Inventory.new(params)
    local self = setmetatable({}, Inventory)
    self.config = params.config
    self.model = nil
    return self
end

function Inventory:setup(model)
    self.model = model
end

-- Возвращает фактическое количество выданных предметов (число >= 0)
function Inventory:pushItem(itemObject, count)
    if not self.model.interface or not self.model.db then
        return 0
    end

    local convertedObject = {name = itemObject.id, damage = itemObject.dmg or 0}
    self.model.db.clear(1)
    self.model.interface.store(convertedObject, self.model.db.address, 1)

    self.model.interface.setInterfaceConfiguration(1, self.model.db.address, 1, 64)

    local drop = 0
    local ok = pcall(function()
        while drop < count do
            local dropcount = self.model.interface.pushItem("UP", 1, math.min(64, count - drop)) or 0
            drop = drop + dropcount
            if dropcount == 0 then
                break
            end
            os.sleep(0.05)
        end
    end)

    pcall(function()
        self.model.interface.setInterfaceConfiguration(1, self.model.db.address, 1, 0)
    end)

    self.model.itemStockCache = {}
    if not ok and drop == 0 then
        return 0
    end
    return drop
end

-- Кэшированное чтение всех слотов сундука за один вызов
function Inventory:getChestStacks()
    if not self.model.crystal then
        return {}
    end
    local ok, stacks = pcall(function()
        return self.model.crystal.getAllStacks(0)
    end)
    if ok and type(stacks) == "table" then
        return stacks
    end
    return {}
end

function Inventory:lookForItemInChest(id, damage)
    if not self.model.crystal then
        return 0
    end
    local dmg = damage or 0
    local stacks = self:getChestStacks()
    local size = self.model.crystal.getInventorySize() or 0
    local count = 0
    for slot = 1, size do
        local data = stacks[slot]
        if data and data.id == id and (data.dmg or 0) == dmg then
            count = count + (data.qty or 0)
        end
    end
    return count
end

function Inventory:takeItem(itemObject, count)
    if not self.model.crystal then
        return false
    end
    local dmg = itemObject.dmg or 0
    local available = self:lookForItemInChest(itemObject.id, dmg)
    if available < count then
        if self.model.errorHandler then
            self.model.errorHandler(string.format(
                self.config.language.sorry_not_enough_price_mask,
                count - available,
                itemObject.displayName or itemObject.id
            ))
        end
        return false
    end

    local size = self.model.crystal.getInventorySize() or 0
    local takeItemsLeft = count

    while takeItemsLeft > 0 do
        local stacks = self:getChestStacks()
        local takenThisPass = 0

        for slot = 1, size do
            local data = stacks[slot]
            if data and data.id == itemObject.id and (data.dmg or 0) == dmg then
                local toTake = math.min(takeItemsLeft, 64, data.qty or 0)
                if toTake > 0 then
                    local ok, taken = pcall(function()
                        return self.model.crystal.pushItem("DOWN", slot, toTake) or 0
                    end)
                    if ok and taken > 0 then
                        takeItemsLeft = takeItemsLeft - taken
                        takenThisPass = takenThisPass + taken
                        if takeItemsLeft <= 0 then
                            break
                        end
                    end
                end
            end
        end

        -- Защита от бесконечного цикла, если сундук изменился или приёмник полон
        if takenThisPass == 0 then
            break
        end
    end

    self.model.itemStockCache = {}
    return takeItemsLeft <= 0
end

function Inventory:takeItemFromSlot(itemObject, slot, count)
    if not self.model.crystal then
        return 0
    end

    local dmg = itemObject.dmg or 0
    local stacks = self:getChestStacks()
    local data = stacks[slot]
    if not data or data.id ~= itemObject.id or (data.dmg or 0) ~= dmg then
        return 0
    end

    local toTake = math.min(count, data.qty or 0)
    if toTake <= 0 then
        return 0
    end

    local ok, taken = pcall(function()
        return self.model.crystal.pushItem("DOWN", slot, toTake) or 0
    end)

    if ok and taken > 0 then
        self.model.itemStockCache = {}
        return taken
    end

    return 0
end

return Inventory
