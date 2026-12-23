local component = require("component")

local AdminController = {}

local function roundMoney(value)
    local num = tonumber(value) or 0
    return math.floor(num * 100 + 0.5) / 100
end

local function parseNumber(str)
    return tonumber((tostring(str or ""):gsub(",", ".")))
end

function AdminController.new(screen)
    local self = setmetatable({}, { __index = AdminController })

    self.screen = screen
    self.model = screen.model
    self.shopItems = {}
    self.categories = {}

    return self
end

function AdminController:reloadItems()
    self.shopItems = self.model:getAllItems() or {}
    self.categories = self.model:getAllCategoriesWithId() or {}

    if self.screen and self.screen.ui and self.screen.ui.updateItemList then
        self.screen.ui:updateItemList(self.shopItems, self.categories)
    end
end

-- Сканирование первого предмета из сундука (один вызов getAllStacks)
function AdminController:scanFirstItemFromChest()
    self:reloadItems()
    local transposer = component.isAvailable("transposer") and component.transposer
    local inventory = nil

    if not transposer then
        if component.isAvailable("crystal") then
            inventory = component.crystal
        elseif component.isAvailable("me_interface") then
            inventory = component.me_interface
        else
            return nil
        end
    end

    if transposer then
        local size = transposer.getInventorySize(0) or 0
        for slot = 1, size do
            local item = transposer.getStackInSlot(0, slot)
            if item and item.name then
                return {
                    id = item.name,
                    dmg = item.damage or 0,
                    displayName = item.label or item.name
                }
            end
        end
    elseif inventory then
        local size = inventory.getInventorySize and inventory.getInventorySize() or 0
        if size > 0 then
            local success, stacks = pcall(function() return inventory.getAllStacks(0) end)
            if success and type(stacks) == "table" then
                for slot = 1, size do
                    local item = stacks[slot]
                    if item and item.id then
                        return {
                            id = item.id,
                            dmg = item.dmg or 0,
                            displayName = item.display_name or item.id
                        }
                    end
                end
            end
        end
    end

    return nil
end

function AdminController:addItem(item)
    if not item or not item.id or item.id == "" or not item.displayName or item.displayName == "" then
        return false, "Укажи ID и название товара"
    end

    local price = parseNumber(item.price)
    if not price or price <= 0 then
        return false, "Цена должна быть числом больше 0"
    end
    item.price = roundMoney(price)
    item.dmg = math.floor(tonumber(item.dmg) or 0)

    local success = self.model:addOrUpdateItem(item)
    if success then
        self:reloadItems()
    end
    return success
end

function AdminController:updateItem(index, fields)
    local item = index and self.shopItems[index]
    if not item then
        return false, "Товар не найден"
    end

    local price = parseNumber(fields.price)
    if not price or price <= 0 then
        return false, "Цена должна быть числом больше 0"
    end
    local name = tostring(fields.displayName or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local id = tostring(fields.id or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or id == "" then
        return false, "Название и ID не могут быть пустыми"
    end

    item.displayName = name
    item.id = id
    item.dmg = math.floor(tonumber(fields.dmg) or 0)
    item.price = roundMoney(price)
    if fields.category and fields.category ~= "" then
        item.category = fields.category
    end

    if self.model:saveItemsToFile() then
        self.model:clearItemStockCache()
        self:reloadItems()
        return true
    end
    return false, "Не удалось сохранить shopItems.txt"
end

function AdminController:moveItem(index, delta)
    local target = index + delta
    if not index or target < 1 or target > #self.shopItems then
        return false
    end
    self.shopItems[index], self.shopItems[target] = self.shopItems[target], self.shopItems[index]
    if self.model:saveItemsToFile() then
        self:reloadItems()
        return true
    end
    return false
end

function AdminController:removeItem(index)
    if index and self.shopItems[index] then
        local item = self.shopItems[index]
        local success = self.model:removeItem(item)
        if success then
            self:reloadItems()
            return true
        end
        return success
    end
    return false
end

function AdminController:getItems()
    return self.shopItems
end

function AdminController:getCategories()
    return self.model:getAllCategoriesWithId() or {}
end

function AdminController:addCategory(category)
    local id = tostring((category and category.id) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local name = tostring((category and category.name) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if id == "" or name == "" then
        return false, "Укажи ID и название категории"
    end

    local cats = self:getCategories()
    for _, existing in ipairs(cats) do
        if existing.id == id then
            return false, "Категория с таким ID уже существует"
        end
    end

    table.insert(cats, { id = id, name = name })
    if self.model:saveCategoryToFile() then
        self:reloadItems()
        return true
    end
    return false, "Не удалось сохранить categories.txt"
end

function AdminController:renameCategory(index, newName)
    local cats = self:getCategories()
    if not index or not cats[index] then
        return false, "Категория не найдена"
    end
    local name = tostring(newName or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        return false, "Название не может быть пустым"
    end
    cats[index].name = name
    if self.model:saveCategoryToFile() then
        self:reloadItems()
        return true
    end
    return false, "Не удалось сохранить categories.txt"
end

function AdminController:moveCategory(index, delta)
    local cats = self:getCategories()
    local target = index + delta
    if not index or target < 1 or target > #cats then
        return false
    end
    cats[index], cats[target] = cats[target], cats[index]
    if self.model:saveCategoryToFile() then
        self:reloadItems()
        return true
    end
    return false
end

function AdminController:removeCategory(index)
    local cats = self:getCategories()
    if not index or not cats[index] then
        return false, "Категория не найдена"
    end
    table.remove(cats, index)
    if self.model:saveCategoryToFile() then
        self:reloadItems()
        return true
    end
    return false, "Не удалось сохранить categories.txt"
end

-- Курс приёма валют
function AdminController:getCurrencies()
    local config = self.screen and self.screen.app and self.screen.app.config
    return (config and config.currencies) or {}
end

function AdminController:saveCurrencies()
    local app = self.screen and self.screen.app
    local config = app and app.config
    local fileManager = app and app.fileManager
    if not config or not fileManager or not config.currenciesPath then
        return true
    end
    local saved = fileManager:writeFile(config.currenciesPath, config.currencies)
    if not saved then
        return false, "Не удалось сохранить currencies.txt"
    end
    return true
end

function AdminController:updateCurrencyPrice(index, newPrice)
    local price = parseNumber(newPrice)
    if not price or price <= 0 then
        return false, "Курс должен быть числом больше 0"
    end

    local app = self.screen and self.screen.app
    local config = app and app.config
    if not config or not config.currencies or not config.currencies[index] then
        return false, "Валюта не найдена"
    end

    config.currencies[index].price = roundMoney(price)
    return self:saveCurrencies()
end

function AdminController:addCurrency(fields)
    local app = self.screen and self.screen.app
    local config = app and app.config
    if not config then
        return false, "Конфиг недоступен"
    end
    config.currencies = config.currencies or {}

    local id = tostring((fields and fields.id) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local name = tostring((fields and fields.displayName) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local dmg = math.floor(tonumber(fields and fields.dmg) or 0)
    local price = parseNumber(fields and fields.price)

    if id == "" or name == "" then
        return false, "Укажи ID и название валюты"
    end
    if not price or price <= 0 then
        return false, "Курс должен быть числом больше 0"
    end

    for _, existing in ipairs(config.currencies) do
        if existing.id == id and (tonumber(existing.dmg) or 0) == dmg then
            return false, "Такая валюта уже есть в списке"
        end
    end

    table.insert(config.currencies, {
        id = id,
        dmg = dmg,
        displayName = name,
        price = roundMoney(price)
    })

    return self:saveCurrencies()
end

function AdminController:removeCurrency(index)
    local app = self.screen and self.screen.app
    local config = app and app.config
    if not config or not config.currencies or not config.currencies[index] then
        return false, "Валюта не найдена"
    end

    table.remove(config.currencies, index)
    return self:saveCurrencies()
end

-- Полный бэкап товаров, категорий и курса в один файл
function AdminController:exportBackup()
    local app = self.screen and self.screen.app
    local config = app and app.config
    local fileManager = app and app.fileManager
    if not fileManager then
        return false, "fileManager недоступен"
    end

    local backupPath = "/home/shop_backup.txt"
    local payload = {
        items = self.model:getAllItems() or {},
        categories = self.model:getAllCategoriesWithId() or {},
        currencies = (config and config.currencies) or {}
    }

    local ok = fileManager:writeFile(backupPath, payload)
    if ok then
        return true, backupPath
    end
    return false, "Не удалось записать бэкап"
end

return AdminController
