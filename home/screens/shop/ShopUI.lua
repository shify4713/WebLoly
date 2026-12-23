local GUI = require("GUI")
local event = require("event")
local ShopItemDialog = require("screens/shop/ShopItemDialog")
local unicode = require("unicode")

local ShopUI = {}
ShopUI.__index = ShopUI

local SORT_LABELS = {
    default = "По умолч.",
    price_asc = "Дешевле",
    price_desc = "Дороже",
    name = "По имени"
}

local function roundMoney(value)
    local num = tonumber(value) or 0
    return math.floor(num * 100 + 0.5) / 100
end

local function formatMoney(value)
    local rounded = roundMoney(value)
    if rounded == math.floor(rounded) then
        return string.format("%d", rounded)
    end
    return string.format("%.2f", rounded)
end

local function cleanupInput(input)
    if input then
        if input.stopInputObject and input.stopInputObject.parent then
            input.stopInputObject:remove()
        end
        input.focused = false
    end
end

local function focusInputNow(application, input, isClosedFn)
    application:draw()
    return event.timer(0.05, function()
        if isClosedFn and isClosedFn() then return end
        if input and input.parent and input.firstParent and input.startInput then
            pcall(function()
                input:startInput()
            end)
            application:draw()
        end
    end)
end

local function bindEnterKey(input, onEnter)
    if not input then return end
    local origHandler = input.eventHandler
    input.eventHandler = function(appObj, obj, e1, e2, e3, e4, e5, e6)
        if e1 == "key_down" and obj.focused and e4 == 28 then
            appObj:consumeEvent()
            if onEnter then onEnter() end
            return
        end
        if origHandler then
            return origHandler(appObj, obj, e1, e2, e3, e4, e5, e6)
        end
    end
end

function ShopUI.new(screen)
    local self = setmetatable({}, ShopUI)
    self.screen = screen
    self.app = screen:getApp()
    self.model = screen.model
    self.controller = screen.controller
    self.config = self.app and self.app.config
    self.isFirstRefreshDone = false

    self.itemListContainer = nil
    self.categoryButtons = {}
    self.searchField = nil
    self.sortButton = nil
    self.currentItemDialog = nil
    self.balanceLabel = nil
    self.balanceValue = nil
    self.adminButton = nil
    self.logsButton = nil
    self.itemOffset = 0
    self.visibleItemsCount = 30
    self.scrollBar = nil
    self.lastDialogOpenTime = nil
    self.balanceChangedEventId = nil
    self.totalItems = 0

    return self
end

function ShopUI:initialize()
    if not self.screen then
        error("Screen is not set when initializing ShopUI")
    end
    if not self.screen.app then
        error("App is not set in screen when initializing ShopUI")
    end

    self.app = self.screen.app
    self.application = self.app.application
    self.controller = self.screen.controller
    if not self.controller then
        error("Controller is not set when initializing ShopUI")
    end
    self.config = self.app.config
    self.userBalance = self.screen.userBalance

    if not math.round then
        math.round = function(num)
            return math.floor(num + 0.5)
        end
    end
end

function ShopUI:showToast(message, color)
    local helper = ShopItemDialog.new(self.app, {}, self.controller, self.config)
    helper:showMessageWithTimer(message, color or self.config.colors.success, 3)
end

function ShopUI:drawInterface()
    self:cleanup()

    if self.currentItemDialog then
        self.currentItemDialog.dialog = nil
        self.currentItemDialog.backdrop = nil
        self.currentItemDialog = nil
    end

    self.balanceLabel = nil
    self.balanceValue = nil
    self.categoryButtons = {}
    self.application:removeChildren()

    local colors = self.config.colors
    local screenW = self.app.screenWidth
    local screenH = self.app.screenHeight

    -- Основной фон
    self.application:addChild(GUI.panel(1, 1, screenW, screenH, colors.background))

    local leftPanelWidth = 30
    local mainContentStartX = leftPanelWidth + 2

    -- Левый сайдбар + разделитель
    self.application:addChild(GUI.panel(1, 1, leftPanelWidth, screenH, colors.panel))
    self.application:addChild(GUI.panel(leftPanelWidth + 1, 1, 1, screenH, colors.border))

    -- Профиль
    self:createUserPanel(2, 2, leftPanelWidth - 2, 8)

    local dividerY = 11
    self.application:addChild(GUI.panel(2, dividerY, leftPanelWidth - 2, 1, colors.border))

    -- Топ покупателей
    local topUsersHeight = 6
    self:createTopUsersPanel(2, dividerY + 1, leftPanelWidth - 2, topUsersHeight)

    local topupDividerY = dividerY + topUsersHeight + 1
    self.application:addChild(GUI.panel(2, topupDividerY, leftPanelWidth - 2, 1, colors.border))

    -- Резервируем место под кнопки админа с отступом
    local isAdminAndLoggedIn = self.model:isUserLoggedIn() and self:isAdmin(self.model.currentUser)
    local adminBlockHeight = isAdminAndLoggedIn and 4 or 0
    local bottomTextHeight = 2
    local availableHeight = math.max(10, screenH - topupDividerY - adminBlockHeight - bottomTextHeight)

    self:createTopupInfoPanel(2, topupDividerY + 1, leftPanelWidth - 2, availableHeight)

    if isAdminAndLoggedIn then
        local buttonsStartY = screenH - 4
        self.logsButton = self.application:addChild(GUI.button(
            2, buttonsStartY, leftPanelWidth - 2, 1,
            colors.headerPanel, colors.highlight,
            colors.buttonPressed, colors.white,
            "ИСТОРИЯ ОПЕРАЦИЙ"
        ))
        self.logsButton.onTouch = function()
            self:showLogsScreen()
        end

        self.adminButton = self.application:addChild(GUI.button(
            2, buttonsStartY + 1, leftPanelWidth - 2, 1,
            colors.headerPanel, colors.accent,
            colors.buttonPressed, colors.white,
            "АДМИН-ПАНЕЛЬ"
        ))
        self.adminButton.onTouch = function()
            self:showAdminPanel()
        end
    end

    self.application:addChild(GUI.text(
        2, screenH - 1, colors.mutedText, "LOLY SHOP • LiwMorgan"
    ))

    -- Правая основная область
    local currentY = self:createTitle(mainContentStartX)
    currentY = self:createCategoryButtons(currentY, mainContentStartX)
    currentY = self:createSearchField(currentY, mainContentStartX)
    self:createItemList(currentY + 1, mainContentStartX)

    if self.controller and not self.isFirstRefreshDone then
        self.controller:setCategory("all")
        self.itemOffset = 0
        self.isFirstRefreshDone = true
    end

    -- Обработчик скролла колёсиком мыши
    local originalEventHandler = self.application.eventHandler
    self.originalEventHandler = originalEventHandler

    self.application.eventHandler = function(app, object, ...)
        local args = {...}
        local eventType = args[1]

        if eventType == "scroll" and #args >= 5 and not self.currentItemDialog then
            local _, x, y, delta = args[2], args[3], args[4], args[5]
            if self.listX and x >= self.listX and x < self.listX + self.listWidth and
               y >= self.listY and y < self.listY + self.listHeight then
                if self.totalItems > self.visibleItemsCount then
                    local direction = delta > 0 and -1 or 1
                    local newOffset = math.max(0, math.min(self.totalItems - self.visibleItemsCount, self.itemOffset + direction))
                    if newOffset ~= self.itemOffset then
                        self.itemOffset = newOffset
                        if self.scrollBar then
                            local maxOffset = math.max(1, self.totalItems - self.visibleItemsCount)
                            self.scrollBar.value = self.itemOffset / maxOffset
                        end
                        self:refreshItems()
                        return true
                    end
                end
            end
        end

        if originalEventHandler then
            return originalEventHandler(app, object, ...)
        end
        return false
    end

    self:refreshItems()
end

function ShopUI:createUserPanel(x, y, width, height)
    local colors = self.config.colors

    local title = "ПРОФИЛЬ"
    self.application:addChild(GUI.text(
        x + math.floor((width - unicode.len(title)) / 2),
        y,
        colors.secondaryText,
        title
    ))

    local currentUser = self.model.currentUser or "Unknown"

    if self.model:isUserLoggedIn() then
        self.application:addChild(GUI.panel(x, y + 2, width, 4, colors.headerPanel))
        self.application:addChild(GUI.text(x + 1, y + 2, colors.secondaryText, "Игрок:"))
        local shownName = currentUser
        if unicode.len(shownName) > width - 9 then
            shownName = unicode.sub(shownName, 1, width - 11) .. ".."
        end
        self.application:addChild(GUI.text(x + 8, y + 2, colors.accent, shownName))

        local balance = 0
        if self.userBalance then
            balance = self.userBalance:getBalance(currentUser)
        end

        self.balanceLabel = self.application:addChild(GUI.text(x + 1, y + 4, colors.secondaryText, "Баланс:"))
        self.balanceValue = self.application:addChild(GUI.text(x + 9, y + 4, colors.success, formatMoney(balance) .. " эм."))
        self.balanceLabel.balanceElement = true
        self.balanceValue.balanceElement = true

        local remainingTime = self.model:getRemainingTime()
        self.logoutButton = self.application:addChild(GUI.button(
            x, y + height - 1, width, 1,
            colors.inactiveButton, colors.text,
            0xDC2626, colors.white,
            "ВЫХОД (" .. remainingTime .. "с)"
        ))

        self.logoutButton.onTouch = function()
            if self.model then
                self.model:logout()
                self:drawInterface()
            end
        end
    else
        self.application:addChild(GUI.panel(x, y + 2, width, 2, colors.headerPanel))
        local guestText = "Гость (не авторизован)"
        self.application:addChild(GUI.text(
            x + math.floor((width - unicode.len(guestText)) / 2),
            y + 2,
            colors.mutedText,
            guestText
        ))

        self.loginButton = self.application:addChild(GUI.button(
            x, y + 4, width, 3,
            colors.activeButton, colors.white,
            colors.activeButtonPressed, colors.white,
            "ВОЙТИ"
        ))
        self.loginButton.name = "loginButton"
        self.loginButton.enabled = true

        self.loginButton.onTouch = function(...)
            local args = {...}
            local username = args[8]

            if username and username ~= "" and username ~= "Unknown" then
                if self.model:isUserLoggedIn() and not self:isAdmin(username) then
                    return
                end

                self.loginButton.text = "ВХОД..."
                self.application:draw()

                event.timer(0.05, function()
                    local loginSuccess = self.model:login(username)
                    if loginSuccess then
                        if self.controller then
                            self.controller:setCategory("all")
                            self.controller:setSearchTerm("")
                            self.itemOffset = 0
                        end
                        self:drawInterface()
                        event.timer(0.1, function()
                            self.model:clearItemStockCache()
                            self:refreshItems()
                        end)
                    else
                        self.loginButton.text = "ВОЙТИ"
                        self.application:draw()
                    end
                end)
            end
        end
    end
end

function ShopUI:createTitle(startX)
    local colors = self.config.colors
    local areaW = self.app.screenWidth - startX + 1

    self.application:addChild(GUI.panel(startX - 1, 1, areaW + 1, 3, colors.headerPanel))
    self.application:addChild(GUI.panel(startX - 1, 4, areaW + 1, 1, colors.activeButton))

    local title = self.config.language.title or "◆ LOLY SHOP"
    self.application:addChild(GUI.text(startX + 1, 2, colors.text, title))

    local statusText
    local statusColor
    if self.model:isUserLoggedIn() then
        statusText = "● Онлайн: " .. (self.model.currentUser or "")
        statusColor = colors.success
    else
        statusText = "Войдите для покупки"
        statusColor = colors.secondaryText
    end
    self.application:addChild(GUI.text(
        self.app.screenWidth - unicode.len(statusText) - 1,
        2,
        statusColor,
        statusText
    ))

    return 6
end

function ShopUI:createCategoryButtons(currentY, startX)
    local colors = self.config.colors
    local categories = self.model:getAllCategories()

    local x = startX
    local y = currentY
    local maxX = self.app.screenWidth - 1
    local buttonGap = 1

    for i, categoryName in ipairs(categories) do
        local buttonText = " " .. categoryName .. " "
        local buttonWidth = unicode.len(buttonText)

        if x + buttonWidth > maxX then
            x = startX
            y = y + 2
        end

        local categoryId = (i == 1) and nil or self.model:getCategoryIdByName(categoryName)
        local isSelected = (i == 1 and self.model:getSelectedCategory() == nil) or
                           (i > 1 and self.model:getSelectedCategory() == categoryId)

        local button = self.application:addChild(GUI.button(
            x, y, buttonWidth, 1,
            isSelected and colors.activeButton or colors.inactiveButton,
            isSelected and colors.white or colors.secondaryText,
            colors.buttonPressed,
            colors.white,
            buttonText
        ))

        button.onTouch = function()
            if self.controller then
                if i == 1 then
                    self.controller:setCategory("all")
                else
                    self.controller:setCategory(categoryName)
                end
                self.itemOffset = 0
                self:refreshItems()
                self:updateCategoryButtonsState()
            end
        end

        self.categoryButtons[i == 1 and "all" or categoryName] = button
        x = x + buttonWidth + buttonGap
    end

    return y + 2
end

function ShopUI:createSearchField(currentY, startX)
    local colors = self.config.colors
    local areaW = self.app.screenWidth - startX
    local sortBtnW = 14
    local clearBtnW = 5
    local searchInputWidth = math.max(12, areaW - sortBtnW - clearBtnW - 2)

    self.searchField = self.application:addChild(GUI.input(
        startX, currentY, searchInputWidth, 1,
        colors.panel, colors.text,
        colors.mutedText, colors.headerPanel,
        colors.text,
        self.model:getSearchText() or "",
        self.config.language.search_placeholder
    ))

    self.searchField.onInputFinished = function()
        if self.controller then
            self.itemOffset = 0
            self.controller:setSearchTerm(self.searchField.text)
            self:refreshItems()
        end
    end

    -- Красная кнопка очистки поиска [ X ]
    local clearButton = self.application:addChild(GUI.button(
        startX + searchInputWidth + 1, currentY, clearBtnW, 1,
        0xDC2626, colors.white,
        0x991B1B, colors.white,
        "X"
    ))
    clearButton.onTouch = function()
        self.searchField.text = ""
        if self.controller then
            self.itemOffset = 0
            self.controller:setSearchTerm("")
            self:refreshItems()
        end
    end

    -- Кнопка переключения сортировки
    local sortMode = self.model:getSortMode()
    self.sortButton = self.application:addChild(GUI.button(
        startX + searchInputWidth + clearBtnW + 2, currentY, sortBtnW, 1,
        colors.headerPanel, colors.highlight,
        colors.buttonPressed, colors.white,
        SORT_LABELS[sortMode] or SORT_LABELS.default
    ))
    self.sortButton.onTouch = function()
        local newMode = self.model:cycleSortMode()
        self.sortButton.text = SORT_LABELS[newMode] or SORT_LABELS.default
        self.itemOffset = 0
        self:refreshItems()
    end

    return currentY + 1
end

function ShopUI:updateCategoryButtonsState()
    local colors = self.config.colors
    local selectedCategory = self.model:getSelectedCategory()
    local selectedCategoryName = selectedCategory and self.model:getCategoryNameById(selectedCategory) or nil

    for key, button in pairs(self.categoryButtons) do
        local isSelected = (key == "all" and selectedCategory == nil) or (key == selectedCategoryName)
        button.colors.background = isSelected and colors.activeButton or colors.inactiveButton
        button.colors.text = isSelected and colors.white or colors.secondaryText
    end

    self.application:draw()
end

function ShopUI:createItemList(currentY, startX)
    local colors = self.config.colors
    local listWidth = self.app.screenWidth - startX
    local listX = startX
    local listHeight = math.max(5, self.app.screenHeight - currentY - 1)
    local scrollBarWidth = 1
    local contentWidth = listWidth - scrollBarWidth

    self.visibleItemsCount = math.max(1, listHeight - 1)
    self.contentWidth = contentWidth
    self.columnWidths = {
        name = math.floor(contentWidth * 0.56),
        stock = math.floor(contentWidth * 0.22),
        price = contentWidth - math.floor(contentWidth * 0.56) - math.floor(contentWidth * 0.22)
    }

    -- Собственный контейнер вместо GUI.list (GUI.list принудительно затирает цвета строк)
    self.itemListContainer = self.application:addChild(GUI.container(listX, currentY, contentWidth, listHeight))

    self.noItemsText = self.application:addChild(GUI.text(
        listX + math.floor((contentWidth - unicode.len(self.config.language.no_items_found)) / 2),
        currentY + math.floor(listHeight / 2),
        colors.mutedText,
        self.config.language.no_items_found
    ))
    self.noItemsText.hidden = true

    self.listY = currentY
    self.listHeight = listHeight
    self.listX = listX
    self.listWidth = listWidth

    self.scrollBar = self.application:addChild(GUI.scrollBar(
        listX + contentWidth, currentY, 1, listHeight,
        colors.panel, colors.activeButton,
        0, 1, 0,
        0.5, 0.05, true
    ))

    self.scrollBar.onTouch = function()
        if self.totalItems > self.visibleItemsCount then
            local maxOffset = math.max(0, self.totalItems - self.visibleItemsCount)
            local newOffset = math.round(self.scrollBar.value * maxOffset)
            if newOffset ~= self.itemOffset then
                self.itemOffset = newOffset
                self:refreshItems()
                return true
            end
        end
        return false
    end

    self.scrollBar.onScroll = function(_, _, _, delta)
        if self.totalItems > self.visibleItemsCount then
            local direction = delta > 0 and -1 or 1
            local newOffset = math.max(0, math.min(self.totalItems - self.visibleItemsCount, self.itemOffset + direction))
            if newOffset ~= self.itemOffset then
                self.itemOffset = newOffset
                local maxOffset = math.max(1, self.totalItems - self.visibleItemsCount)
                self.scrollBar.value = self.itemOffset / maxOffset
                self:refreshItems()
                return true
            end
        end
        return false
    end
end

function ShopUI:refreshItems()
    if not self.itemListContainer then return end
    self.itemListContainer:removeChildren()

    local colors = self.config.colors
    local cw = self.contentWidth
    local isAdmin = self.model:isUserLoggedIn() and self:isAdmin(self.model.currentUser)

    local adminW = isAdmin and 13 or 0
    local usableW = cw - adminW
    local nameW = math.floor(usableW * (isAdmin and 0.54 or 0.56))
    local stockW = math.floor(usableW * (isAdmin and 0.24 or 0.22))
    local nameX = 3
    local stockX = nameW + 1
    local priceX = nameW + stockW + 1
    local actX = isAdmin and (cw - adminW + 1) or nil

    self.activeColumnWidths = {
        name = nameW,
        stock = stockW,
        price = usableW - nameW - stockW
    }

    -- Шапка таблицы
    self.itemListContainer:addChild(GUI.panel(1, 1, cw, 1, colors.headerPanel))
    self.itemListContainer:addChild(GUI.text(nameX, 1, colors.secondaryText, "НАЗВАНИЕ"))
    self.itemListContainer:addChild(GUI.text(stockX, 1, colors.secondaryText, "В НАЛИЧИИ"))
    self.itemListContainer:addChild(GUI.text(priceX, 1, colors.secondaryText, "ЦЕНА"))
    if isAdmin then
        self.itemListContainer:addChild(GUI.text(actX, 1, colors.accent, "АДМИН"))
    end

    if self.controller then
        local items = self.controller:getFilteredItems()

        if #items == 0 then
            self.noItemsText.hidden = false
            self.totalItems = 0
        else
            self.noItemsText.hidden = true
            self.totalItems = #items
            self.itemOffset = math.max(0, math.min(self.itemOffset, math.max(0, self.totalItems - self.visibleItemsCount)))

            local endIndex = math.min(self.itemOffset + self.visibleItemsCount, #items)
            for i = self.itemOffset + 1, endIndex do
                self:addItemRow(items[i], i - self.itemOffset, nameX, stockX, priceX, isAdmin, actX)
            end
        end

        if self.totalItems > self.visibleItemsCount then
            local visibleRatio = self.visibleItemsCount / self.totalItems
            local maxOffset = math.max(1, self.totalItems - self.visibleItemsCount)
            self.scrollBar.hidden = false
            self.scrollBar.maximumValue = 1
            self.scrollBar.value = self.itemOffset / maxOffset
            self.scrollBar.shownValueCount = visibleRatio
        else
            self.scrollBar.hidden = true
        end

        self.application:draw()
    end
end

function ShopUI:addItemRow(item, rowIndex, nameX, stockX, priceX, isAdmin, actX)
    local colors = self.config.colors
    local y = rowIndex + 1 -- строка 1 занята шапкой
    local cw = self.contentWidth

    local meStock = 0
    if self.controller then
        meStock = self.controller:getItemStock(item)
    end
    local inStock = meStock > 0

    -- Цвета раздельно для "в наличии" и "нет в наличии" (честно серый!)
    local bg = (rowIndex % 2 == 0) and colors.rowAlt or colors.background
    local nameColor = inStock and colors.text or colors.mutedText
    local stockColor = inStock and colors.success or colors.mutedText
    local priceColor = inStock and colors.accent or 0x64748B

    local displayName = item.displayName or "Unknown Item"
    local colNameW = (self.activeColumnWidths and self.activeColumnWidths.name) or self.columnWidths.name
    local maxNameLen = colNameW - 4
    if unicode.len(displayName) > maxNameLen then
        displayName = unicode.sub(displayName, 1, maxNameLen - 2) .. ".."
    end

    local stockText = inStock and (tostring(meStock) .. " шт.") or "нет в наличии"
    local priceText = formatMoney(item.price or 0) .. " эм."

    -- Фон строки
    self.itemListContainer:addChild(GUI.panel(1, y, cw, 1, bg))
    -- Небольшой изумрудный/серый индикатор слева от названия
    self.itemListContainer:addChild(GUI.text(1, y, inStock and colors.success or colors.mutedText, inStock and "●" or "·"))
    self.itemListContainer:addChild(GUI.text(nameX, y, nameColor, displayName))
    self.itemListContainer:addChild(GUI.text(stockX, y, stockColor, stockText))
    self.itemListContainer:addChild(GUI.text(priceX, y, priceColor, priceText))

    -- Прозрачный перехватчик клика по левой части строки (покупка)
    local hitW = isAdmin and (actX - 2) or cw
    local hit = self.itemListContainer:addChild(GUI.object(1, y, math.max(1, hitW), 1))
    hit.eventHandler = function(_, _, e1)
        if e1 == "touch" then
            if self.model:isUserLoggedIn() then
                if self.controller then
                    self:showItemDialog(item)
                end
            else
                self:showToast("Сначала нажмите «ВОЙТИ» слева", colors.highlight)
            end
            return true
        end
    end

    -- Быстрые кнопки админа прямо в каталоге: [Цена] и [X]
    if isAdmin and actX then
        local priceBtn = self.itemListContainer:addChild(GUI.button(
            actX, y, 7, 1,
            colors.activeButton, colors.white,
            colors.activeButtonPressed, colors.white,
            "Цена"
        ))
        priceBtn.onTouch = function()
            self:showQuickPriceDialog(item)
        end

        local delBtn = self.itemListContainer:addChild(GUI.button(
            actX + 8, y, 3, 1,
            0xDC2626, colors.white,
            0x991B1B, colors.white,
            "X"
        ))
        delBtn.onTouch = function()
            self:showQuickDeleteDialog(item)
        end
    end
end

function ShopUI:updateItemPriceDirect(item, newPriceRaw)
    if not item or not item.id then
        return false, "Товар не найден"
    end
    local cleaned = tostring(newPriceRaw or ""):gsub(",", "."):gsub("%s+", "")
    local newPrice = tonumber(cleaned)
    if not newPrice or newPrice < 0 then
        return false, "Введите корректное число (например: 120.5)"
    end
    newPrice = roundMoney(newPrice)

    local targetDmg = tonumber(item.dmg) or 0
    local updated = false
    for _, existing in ipairs(self.model.allItems or {}) do
        if existing.id == item.id and (tonumber(existing.dmg) or 0) == targetDmg then
            existing.price = newPrice
            updated = true
            break
        end
    end

    if not updated then
        return false, "Товар не найден в базе"
    end

    local saved = self.model:saveItemsToFile()
    if not saved then
        return false, "Не удалось сохранить shopItems.txt"
    end
    return true, newPrice
end

function ShopUI:showQuickPriceDialog(item)
    if not self.model:isUserLoggedIn() or not self:isAdmin(self.model.currentUser) then
        return
    end
    local colors = self.config.colors
    local screenW = self.app.screenWidth
    local screenH = self.app.screenHeight

    local overlay = self.application:addChild(GUI.panel(1, 1, screenW, screenH, 0x000000))
    overlay.opacity = 0.5

    local W, H = 54, 14
    local dialog = self.application:addChild(GUI.window(
        math.floor((screenW - W) / 2),
        math.floor((screenH - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.accent, "Быстрое изменение цены"))

    local closed = false
    local focusTimer = nil
    local priceInput = nil

    local function closeDialog()
        if closed then return end
        closed = true
        if focusTimer then
            event.cancel(focusTimer)
            focusTimer = nil
        end
        cleanupInput(priceInput)
        dialog:remove()
        overlay:remove()
        self.application:draw()
    end

    dialog:addChild(GUI.button(W - 5, 2, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X")).onTouch = closeDialog

    local titleName = item.displayName or item.id or "Товар"
    if unicode.len(titleName) > W - 8 then
        titleName = unicode.sub(titleName, 1, W - 10) .. ".."
    end
    dialog:addChild(GUI.text(4, 4, colors.text, titleName))
    dialog:addChild(GUI.text(4, 5, colors.secondaryText, "Сейчас: " .. formatMoney(item.price or 0) .. " эм.  (Enter - сохранить)"))

    priceInput = dialog:addChild(GUI.input(
        4, 7, W - 8, 1,
        colors.background, colors.text,
        colors.mutedText, colors.headerPanel,
        colors.text,
        formatMoney(item.price or 0),
        "Новая цена..."
    ))

    local function adjustPrice(fn)
        local curStr = tostring(priceInput.text or ""):gsub(",", "."):gsub("%s+", "")
        local cur = tonumber(curStr) or tonumber(item.price) or 0
        local nextVal = math.max(0, roundMoney(fn(cur)))
        priceInput.text = formatMoney(nextVal)
        self.application:draw()
    end

    local quickY = 9
    local quickDefs = {
        { label = "-10", fn = function(v) return v - 10 end },
        { label = "-1",  fn = function(v) return v - 1 end },
        { label = "+1",  fn = function(v) return v + 1 end },
        { label = "+10", fn = function(v) return v + 10 end },
        { label = "x2",  fn = function(v) return v * 2 end },
        { label = "/2",  fn = function(v) return v / 2 end }
    }
    local qx = 4
    for _, q in ipairs(quickDefs) do
        local btn = dialog:addChild(GUI.button(qx, quickY, 6, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, q.label))
        btn.onTouch = function()
            adjustPrice(q.fn)
        end
        qx = qx + 8
    end

    local function doSave()
        if closed then return end
        local ok, result = self:updateItemPriceDirect(item, priceInput.text)
        if ok then
            closeDialog()
            self:showToast("Цена обновлена: " .. formatMoney(result) .. " эм.", colors.success)
            self:refreshItems()
        else
            self:showToast(tostring(result), colors.danger or 0xEF4444)
        end
    end

    bindEnterKey(priceInput, doSave)

    dialog:addChild(GUI.button(4, H - 3, 20, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 24, H - 3, 20, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Сохранить")).onTouch = doSave

    focusTimer = focusInputNow(self.application, priceInput, function() return closed end)
end

function ShopUI:showQuickDeleteDialog(item)
    if not self.model:isUserLoggedIn() or not self:isAdmin(self.model.currentUser) then
        return
    end
    local colors = self.config.colors
    local screenW = self.app.screenWidth
    local screenH = self.app.screenHeight

    local overlay = self.application:addChild(GUI.panel(1, 1, screenW, screenH, 0x000000))
    overlay.opacity = 0.5

    local name = tostring(item.displayName or item.id or "товар")
    local msg = "Удалить \"" .. name .. "\"?"
    local W = math.min(screenW - 4, math.max(44, unicode.len(msg) + 8))
    if unicode.len(msg) > W - 6 then
        msg = unicode.sub(msg, 1, W - 9) .. "..\"?"
    end
    local H = 9
    local dialog = self.application:addChild(GUI.window(
        math.floor((screenW - W) / 2),
        math.floor((screenH - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, 0xDC2626))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.red or 0xF87171, "Удаление товара"))
    dialog:addChild(GUI.text(4, 4, colors.text, msg))

    local function closeDialog()
        dialog:remove()
        overlay:remove()
        self.application:draw()
    end

    dialog:addChild(GUI.button(4, H - 3, 18, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 22, H - 3, 18, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "Удалить")).onTouch = function()
        local removed = self.model:removeItem(item)
        closeDialog()
        if removed then
            self:showToast("Удалено: " .. name, colors.warning)
            self:refreshItems()
        else
            self:showToast("Не удалось удалить товар", colors.danger or 0xEF4444)
        end
    end

    self.application:draw()
end

function ShopUI:showItemDialog(item)
    if not self.model:isUserLoggedIn() then
        return
    end
    if self.currentItemDialog then
        self.currentItemDialog:close()
    end

    local currentTime = require("computer").uptime()
    if self.lastDialogOpenTime and (currentTime - self.lastDialogOpenTime) < 0.25 then
        return
    end
    self.lastDialogOpenTime = currentTime

    local itemDialog = ShopItemDialog.new(self.app, item, self.controller, self.config)
    self.currentItemDialog = itemDialog

    itemDialog.onClose = function()
        self.currentItemDialog = nil
        self.application:draw(true)
    end
    itemDialog.onTransactionComplete = function()
        self:refreshItems()
    end

    itemDialog:show()
end

function ShopUI:updateBalanceDisplay()
    local currentUser = self.model.currentUser or "Unknown"
    local balance = 0
    if self.userBalance then
        balance = self.userBalance:getBalance(currentUser)
    end

    if self.balanceValue then
        self.balanceValue.text = formatMoney(balance) .. " эм."
    end
    self.application:draw()
end

function ShopUI:createTopupInfoPanel(x, y, width, height)
    local colors = self.config.colors

    local title = "ПОПОЛНЕНИЕ БАЛАНСА"
    self.application:addChild(GUI.text(
        x + math.floor((width - unicode.len(title)) / 2),
        y,
        colors.secondaryText,
        title
    ))

    self.application:addChild(GUI.text(x + 1, y + 2, colors.mutedText, "Положите валюту в сундук"))
    self.application:addChild(GUI.text(x + 1, y + 3, colors.mutedText, "и нажмите кнопку ниже"))

    local currencies = self.config.currencies or {}
    local currentY = y + 5

    if #currencies > 0 then
        self.application:addChild(GUI.text(x + 1, currentY, colors.accent, "Курс приёма:"))
        currentY = currentY + 1

        for _, currency in ipairs(currencies) do
            if currentY < y + height - 4 then
                local name = currency.displayName or "Предмет"
                local priceStr = formatMoney(currency.price or 0)
                if unicode.len(name) > width - unicode.len(priceStr) - 4 then
                    name = unicode.sub(name, 1, width - unicode.len(priceStr) - 6) .. ".."
                end
                self.application:addChild(GUI.text(x + 1, currentY, colors.text, name))
                self.application:addChild(GUI.text(x + width - unicode.len(priceStr) - 1, currentY, colors.accent, priceStr))
                currentY = currentY + 1
            end
        end
    end

    if self.model:isUserLoggedIn() then
        local topupButton = self.application:addChild(GUI.button(
            x, y + height - 3, width, 3,
            colors.warning, colors.black,
            colors.warningPressed, colors.white,
            "+ ПОПОЛНИТЬ БАЛАНС"
        ))
        topupButton.onTouch = function()
            if self.controller then
                local result = self.controller:topUpBalance(self.model.currentUser)
                self:updateBalanceDisplay()
                if result and result.message then
                    local toastColor = result.success and colors.success or colors.warning
                    self:showToast(result.message, toastColor)
                end
            end
        end
    end
end

function ShopUI:isAdmin(username)
    if not username or not self.config or not self.config.admins then
        return false
    end
    for _, admin in ipairs(self.config.admins) do
        if admin == username then
            return true
        end
    end
    return false
end

function ShopUI:showAdminPanel()
    if not self.model:isUserLoggedIn() or not self:isAdmin(self.model.currentUser) then
        return
    end
    self.app:navigate("admin")
end

function ShopUI:showLogsScreen()
    if not self.model:isUserLoggedIn() or not self:isAdmin(self.model.currentUser) then
        return
    end
    self.app:navigate("logs")
end

function ShopUI:updateLoginTimer(remainingTime)
    if self.logoutButton and remainingTime then
        self.logoutButton.text = "ВЫХОД (" .. remainingTime .. "с)"
        self.application:draw()
    end
end

function ShopUI:createTopUsersPanel(x, y, width, height)
    local colors = self.config.colors

    local title = "ТОП ПОКУПАТЕЛЕЙ"
    self.application:addChild(GUI.text(
        x + math.floor((width - unicode.len(title)) / 2),
        y,
        colors.secondaryText,
        title
    ))

    self.topUsersPanel = self.application:addChild(GUI.container(x, y + 1, width, height - 1))

    event.timer(0.1, function()
        self:updateTopUsersList()
    end)

    self.balanceChangedEventId = event.listen("balance_changed", function()
        event.timer(0.1, function()
            self:updateTopUsersList()
        end)
    end)
end

function ShopUI:updateTopUsersList(topCount)
    topCount = topCount or 3
    if not self.topUsersPanel then
        return
    end

    local colors = self.config.colors
    self.topUsersPanel:removeChildren()

    local topUsers = {}
    if self.userBalance then
        topUsers = self.userBalance:getTopUsers(topCount)
    end

    if #topUsers == 0 then
        self.topUsersPanel:addChild(GUI.text(2, 2, colors.mutedText, "Пока нет данных"))
    else
        for i, user in ipairs(topUsers) do
            local posColor = (i == 1 and 0xFFD700) or (i == 2 and 0xCBD5E1) or (i == 3 and 0xD97706) or colors.secondaryText
            local displayName = user.username
            if unicode.len(displayName) > 12 then
                displayName = unicode.sub(displayName, 1, 10) .. ".."
            end
            local balStr = formatMoney(user.balance)

            self.topUsersPanel:addChild(GUI.text(2, i, posColor, tostring(i) .. "."))
            self.topUsersPanel:addChild(GUI.text(5, i, colors.text, displayName))
            self.topUsersPanel:addChild(GUI.text(
                self.topUsersPanel.width - unicode.len(balStr) - 1,
                i,
                colors.accent,
                balStr
            ))
        end
    end

    self.application:draw()
end

function ShopUI:cleanup()
    if self.balanceChangedEventId then
        event.cancel(self.balanceChangedEventId)
        self.balanceChangedEventId = nil
    end
end

return ShopUI
