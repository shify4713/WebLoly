local ShopController = {}

local function roundMoney(value)
    local num = tonumber(value) or 0
    return math.floor(num * 100 + 0.5) / 100
end

function ShopController.new(model, fileManager, logger, inventory, config, utils, userBalance)
    local self = setmetatable({}, { __index = ShopController })

    self.model = model
    self.fileManager = fileManager
    self.logger = logger
    self.inventory = inventory
    self.config = config
    self.utils = utils
    self.userBalance = userBalance
    self.isProcessingTransaction = false

    return self
end

function ShopController:initialize()
    self:loadCategories()
    self:loadItems()
    if #self:getFilteredItems() == 0 then
        self.model:selectCategory(nil)
        if #self:getFilteredItems() == 0 then
            self:loadItems(true)
        end
    end
end

function ShopController:loadItems(forceReload)
    if #self.model:getAllItems() == 0 or forceReload then
        local items = self.fileManager:readFile(self.config.shopItemsPath)
        if items then
            if forceReload then
                self.model:clearAllItems()
            end
            for _, item in ipairs(items) do
                self.model:addItem(item)
            end
            return true
        else
            return false
        end
    end
    return true
end

function ShopController:loadCategories()
    local categoriesData = self.fileManager:readFile(self.config.categoriesPath)
    if categoriesData then
        self.model:loadCategories(categoriesData)
        return true
    end
    return false
end

function ShopController:setCategory(category)
    if not category or category == "all" or category == self.config.language.all_categories or category == "Все категории" then
        self.model:selectCategory(nil)
    else
        local categoryId = self.model:getCategoryIdByName(category)
        self.model:selectCategory(categoryId)
    end
    return self.model:getSelectedCategory()
end

function ShopController:setSearchTerm(term)
    self.model:setSearchText(term)
end

function ShopController:getFilteredItems()
    return self.model:getFilteredItems() or {}
end

function ShopController:selectCategory(category)
    local actualCategory = nil
    if category == self.config.language.all_categories or category == "Все категории" or category == "all" then
        actualCategory = nil
    else
        actualCategory = self.model:getCategoryIdByName(category)
    end
    self.model:selectCategory(actualCategory)
    return self:getFilteredItems()
end

function ShopController:setSearchText(text)
    self.model:setSearchText(text)
    return self:getFilteredItems()
end

function ShopController:getAllCategories()
    return self.model:getAllCategories()
end

function ShopController:getItemStock(item)
    if not item or not item.id then
        return 0
    end

    local cachedStock = self.model:getCachedItemStock(item)
    if cachedStock ~= nil then
        return cachedStock
    end

    if not self.model.interface then
        return 0
    end

    local currentItemMeCount = 0
    local status, itemMeRaw = pcall(function()
        return self.model.interface.getItemDetail({id = item.id, dmg = item.dmg or 0})
    end)

    if status and itemMeRaw then
        local status2, itemMe = pcall(function() return itemMeRaw.all() end)
        if status2 and itemMe and itemMe.qty then
            currentItemMeCount = itemMe.qty
        end
    end

    self.model:setCachedItemStock(item, currentItemMeCount)
    return currentItemMeCount
end

function ShopController:processBalanceTransaction(item, count)
    if self.isProcessingTransaction then
        return {
            success = false,
            message = "Выполняется другая операция. Подождите.",
            color = self.config.colors.warning or self.config.colors.red
        }
    end

    count = math.floor(tonumber(count) or 0)
    if count <= 0 then
        return {
            success = false,
            message = "Некорректное количество",
            color = self.config.colors.red
        }
    end

    local username = self.model.currentUser
    if not username or username == "" or username == "Unknown" then
        return {
            success = false,
            message = "Неизвестный пользователь",
            color = self.config.colors.red
        }
    end

    local unitPrice = tonumber(item.price) or 0
    local totalPrice = roundMoney(unitPrice * count)

    self.isProcessingTransaction = true
    local ok, result = pcall(function()
        local meStock = self:getItemStock(item)
        if meStock < count then
            return {
                success = false,
                message = "Недостаточно товара на складе (есть " .. meStock .. " шт.)",
                color = self.config.colors.red
            }
        end

        local currentBalance = self.userBalance:getBalance(username)
        if currentBalance < totalPrice then
            return {
                success = false,
                message = "Недостаточно средств. Нужно: " .. totalPrice .. " емов",
                color = self.config.colors.red
            }
        end

        if not self.userBalance:updateBalance(username, -totalPrice) then
            return {
                success = false,
                message = "Ошибка списания средств",
                color = self.config.colors.red
            }
        end

        local dropped = self.inventory:pushItem(item, count)
        if dropped < count then
            local missing = count - dropped
            local refund = roundMoney(unitPrice * missing)
            if refund > 0 then
                self.userBalance:updateBalance(username, refund)
            end

            if dropped > 0 then
                local charged = roundMoney(unitPrice * dropped)
                self.logger:logUserOperation(
                    username,
                    item.displayName or "Неизвестный предмет",
                    dropped,
                    "баланс",
                    charged,
                    "buy"
                )
                self.model:clearItemStockCache()
                return {
                    success = true,
                    message = string.format("Выдано %d из %d шт. (сундук полон). Возврат: %.2f", dropped, count, refund),
                    color = self.config.colors.warning or self.config.colors.accent
                }
            else
                return {
                    success = false,
                    message = "Сундук полон или ошибка выдачи. Деньги возвращены.",
                    color = self.config.colors.red
                }
            end
        end

        self.logger:logUserOperation(
            username,
            item.displayName or "Неизвестный предмет",
            count,
            "баланс",
            totalPrice,
            "buy"
        )

        self.model:clearItemStockCache()

        return {
            success = true,
            message = string.format("Куплено %d шт. за %.2f емов!", count, totalPrice),
            color = self.config.colors.success or self.config.colors.mainColor
        }
    end)

    self.isProcessingTransaction = false

    if not ok then
        return {
            success = false,
            message = "Ошибка операции: " .. tostring(result),
            color = self.config.colors.red
        }
    end

    return result
end

function ShopController:processTransaction(buyItem, count, priceItem, isBuy)
    if self.isProcessingTransaction then
        return {
            success = false,
            message = "Выполняется другая операция. Подождите.",
            color = self.config.colors.warning or self.config.colors.red
        }
    end

    self.isProcessingTransaction = true
    local ok, result = pcall(function()
        local itemObj = buyItem.item or buyItem
        local meStock = 0

        if isBuy then
            meStock = self:getItemStock(itemObj)
            if meStock < count then
                return {
                    success = false,
                    message = self.config.language.not_enough_me or "Недостаточно товара на складе",
                    color = self.config.colors.red
                }
            end
        else
            -- Исправлено: плоский объект для getItemStock
            local priceItemForCheck = {
                id = priceItem.id,
                dmg = priceItem.dmg or 0,
                displayName = priceItem.displayName
            }
            meStock = self:getItemStock(priceItemForCheck)
            local priceTotal = count * priceItem.count
            if meStock < priceTotal then
                return {
                    success = false,
                    message = "Извините, у нас недостаточно валюты для оплаты",
                    color = self.config.colors.red
                }
            end
        end

        local requiredInChest = isBuy and (count * priceItem.count) or count
        local chestItemId = isBuy and priceItem.id or itemObj.id
        local chestItemDmg = isBuy and (priceItem.dmg or 0) or (itemObj.dmg or 0)
        local chestStock = self.inventory:lookForItemInChest(chestItemId, chestItemDmg)

        if chestStock < requiredInChest then
            local errorMsg
            if isBuy then
                errorMsg = string.format(
                    self.config.language.not_enough_price_mask or "Недостаточно %s для оплаты (нужно %d, есть %d)",
                    priceItem.displayName or "предметов",
                    requiredInChest,
                    chestStock
                )
            else
                errorMsg = "В сундуке недостаточно товара для продажи"
            end
            return {
                success = false,
                message = errorMsg,
                color = self.config.colors.red
            }
        end

        local takeItemObj = isBuy and priceItem or itemObj
        local pushItemObj = isBuy and itemObj or priceItem
        local takeCount = isBuy and (priceItem.count * count) or count
        local pushCount = isBuy and count or (priceItem.count * count)

        if self.inventory:takeItem(takeItemObj, takeCount) then
            local dropped = self.inventory:pushItem(pushItemObj, pushCount)
            self.logger:logUserOperation(
                self.model.currentUser,
                itemObj.displayName or "Неизвестно",
                count,
                priceItem.displayName or "Неизвестно",
                priceItem.count * count,
                isBuy and "buy" or "sell"
            )
            self.model:clearItemStockCache()

            if dropped < pushCount then
                return {
                    success = true,
                    message = string.format("Выдано %d из %d шт. (проверьте место в сундуке)", dropped, pushCount),
                    color = self.config.colors.warning or self.config.colors.accent
                }
            end

            return {
                success = true,
                message = isBuy and (self.config.language.thank_buying or "Спасибо за покупку!")
                    or (self.config.language.thank_selling or "Спасибо за продажу!"),
                color = self.config.colors.success or self.config.colors.mainColor
            }
        else
            return {
                success = false,
                message = "Не удалось забрать предметы из сундука",
                color = self.config.colors.red
            }
        end
    end)

    self.isProcessingTransaction = false
    if not ok then
        return {
            success = false,
            message = "Ошибка операции: " .. tostring(result),
            color = self.config.colors.red
        }
    end
    return result
end

function ShopController:topUpBalance(username)
    if not username or username == "" or username == "Unknown" then
        return { success = false, message = "Неизвестный пользователь" }
    end

    if self.isProcessingTransaction then
        return {
            success = false,
            message = "Уже выполняется другая транзакция. Повторите позже."
        }
    end

    self.isProcessingTransaction = true
    local ok, result = pcall(function()
        local stacks = self.inventory:getChestStacks()
        local size = (self.model.crystal and self.model.crystal.getInventorySize()) or 0

        local extractionPlan = {}
        local totalEstimatedValue = 0

        for _, currency in ipairs(self.config.currencies) do
            local foundItems = {}
            local dmg = currency.dmg or 0
            for slot = 1, size do
                local data = stacks[slot]
                if data and data.id == currency.id and (data.dmg or 0) == dmg then
                    table.insert(foundItems, {
                        slot = slot,
                        count = data.qty or 0
                    })
                end
            end

            if #foundItems > 0 then
                local key = currency.id .. ":" .. dmg
                extractionPlan[key] = {
                    currency = currency,
                    slots = foundItems,
                    totalCount = 0
                }
                for _, entry in ipairs(foundItems) do
                    extractionPlan[key].totalCount = extractionPlan[key].totalCount + entry.count
                    totalEstimatedValue = totalEstimatedValue + (entry.count * (tonumber(currency.price) or 0))
                end
            end
        end

        if totalEstimatedValue <= 0 then
            return {
                success = false,
                amount = 0,
                message = "В сундуке нет принимаемых валютных предметов"
            }
        end

        local totalAdded = 0
        local transactionLog = {}

        for _, plan in pairs(extractionPlan) do
            local currency = plan.currency
            local successfullyExtracted = 0

            for _, slotInfo in ipairs(plan.slots) do
                local currentSlot = self:verifySlotContent(slotInfo.slot, currency)
                if currentSlot and currentSlot.count > 0 then
                    local actualCount = self.inventory:takeItemFromSlot(currency, slotInfo.slot, currentSlot.count)
                    if actualCount > 0 then
                        successfullyExtracted = successfullyExtracted + actualCount
                    end
                end
            end

            if successfullyExtracted > 0 then
                local value = roundMoney(successfullyExtracted * (tonumber(currency.price) or 0))
                table.insert(transactionLog, {
                    currencyId = currency.id,
                    currencyDmg = currency.dmg,
                    displayName = currency.displayName,
                    count = successfullyExtracted,
                    value = value
                })
                totalAdded = roundMoney(totalAdded + value)
            end
        end

        local balanceUpdated = false
        if totalAdded > 0 then
            balanceUpdated = self.userBalance:updateBalance(username, totalAdded) ~= nil
            for _, entry in ipairs(transactionLog) do
                self.logger:logUserOperation(
                    username,
                    "Пополнение баланса",
                    entry.count,
                    entry.displayName,
                    entry.value,
                    "topup"
                )
            end
        end

        return {
            success = balanceUpdated,
            amount = totalAdded,
            message = balanceUpdated and string.format("Баланс пополнен на %.2f емов!", totalAdded) or "Не удалось пополнить баланс"
        }
    end)

    self.isProcessingTransaction = false
    if not ok then
        return {
            success = false,
            amount = 0,
            message = "Ошибка пополнения: " .. tostring(result)
        }
    end
    return result
end

function ShopController:scanChestForCurrency(currency)
    if not self.model.crystal then return {} end

    local stacks = self.inventory:getChestStacks()
    local size = self.model.crystal.getInventorySize() or 0
    local dmg = currency.dmg or 0
    local foundItems = {}

    for slot = 1, size do
        local data = stacks[slot]
        if data and data.id == currency.id and (data.dmg or 0) == dmg then
            table.insert(foundItems, {
                slot = slot,
                count = data.qty or 0
            })
        end
    end
    return foundItems
end

function ShopController:verifySlotContent(slot, currency)
    if not self.model.crystal then return nil end

    local stacks = self.inventory:getChestStacks()
    local data = stacks[slot]
    if data and data.id == currency.id and (data.dmg or 0) == (currency.dmg or 0) then
        return {
            slot = slot,
            count = data.qty or 0
        }
    end
    return nil
end

function ShopController:setupInterfaces(interfaceAddress, crystalAddress)
    local component = require("component")

    if interfaceAddress then
        self.model:setInterface(component.proxy(interfaceAddress))
    end
    if crystalAddress then
        self.model:setCrystal(component.proxy(crystalAddress))
    end

    self.model:setDatabase(component.database)

    if not self.model.interface then
        return { success = false, message = "ME интерфейс недоступен" }
    end
    if not self.model.crystal then
        return { success = false, message = "Сундук Crystal недоступен" }
    end
    if not self.model.db then
        return { success = false, message = "База данных недоступна" }
    end

    local success = self.fileManager:writeFile(self.config.configFilePath, {
        { name = "me_interface", address = interfaceAddress },
        { name = "crystal", address = crystalAddress }
    })

    if not success then
        return { success = false, message = "Ошибка записи конфигурации" }
    end

    return { success = true }
end

function ShopController:loadInterfaces()
    local component = require("component")
    local config = self.fileManager:readFile(self.config.configFilePath)
    if not config then
        return false
    end

    local interfaceAddress, crystalAddress
    for _, value in pairs(config) do
        if value.name == "me_interface" then
            interfaceAddress = value.address
        elseif value.name == "crystal" then
            crystalAddress = value.address
        end
    end

    if interfaceAddress and crystalAddress then
        self.model:setInterface(component.proxy(interfaceAddress))
        self.model:setCrystal(component.proxy(crystalAddress))
        self.model:setDatabase(component.database)
        return true
    end

    return false
end

return ShopController
