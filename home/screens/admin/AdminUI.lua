local GUI = require("GUI")
local unicode = require("unicode")
local fs = require("filesystem")
local event = require("event")

local AdminUI = {}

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

local function cleanupInput(input)
    if input then
        if input.stopInputObject and input.stopInputObject.parent then
            input.stopInputObject:remove()
        end
        input.focused = false
    end
end

function AdminUI.new(screen)
    local self = setmetatable({}, { __index = AdminUI })

    self.screen = screen
    self.controller = screen and screen.controller
    self.app = nil
    self.application = nil
    self.config = nil

    self.listContainer = nil
    self.scrollBar = nil
    self.searchField = nil
    self.searchQuery = ""
    self.offset = 0
    self.visibleRows = 20
    self.filteredIndices = {}
    self.items = {}
    self.categories = {}
    self.hasModalOpen = false

    return self
end

function AdminUI:initialize()
    if not self.screen then
        error("Screen is not set when initializing AdminUI")
    end
    self.app = self.screen.app
    if not self.app then
        error("App is not set in screen when initializing AdminUI")
    end
    self.application = self.app.application
    self.config = self.app.config
    self.originalApplicationEventHandler = self.application.eventHandler
end

function AdminUI:drawInterface()
    local app = self.app
    local application = self.application
    local colors = self.config.colors

    application:removeChildren()
    self.hasModalOpen = false

    local W = app.screenWidth
    local H = app.screenHeight

    -- Фон
    application:addChild(GUI.panel(1, 1, W, H, colors.background))

    -- Верхняя шапка
    application:addChild(GUI.panel(1, 1, W, 3, colors.headerPanel))
    application:addChild(GUI.panel(1, 4, W, 1, colors.activeButton))
    application:addChild(GUI.text(3, 2, colors.text, "◆ АДМИН-РЕДАКТОР LOLY SHOP"))

    -- Кнопка возврата в магазин
    local backBtn = application:addChild(GUI.button(
        W - 18, 2, 16, 1,
        colors.inactiveButton, colors.text,
        colors.buttonPressed, colors.white,
        "<- В магазин"
    ))
    backBtn.onTouch = function()
        self.screen:goToShop()
    end

    -- Панель инструментов (ряд кнопок без наложений)
    local barY = 6
    local x = 3

    local function addToolBtn(label, w, bg, fg, bgPress, onClick)
        local btn = application:addChild(GUI.button(x, barY, w, 1, bg, fg, bgPress, colors.white, label))
        btn.onTouch = onClick
        x = x + w + 2
        return btn
    end

    addToolBtn("+ Из сундука", 16, colors.activeButton, colors.white, colors.activeButtonPressed, function()
        local item = self.controller:scanFirstItemFromChest()
        if item then
            self:showEditItemDialog(nil, item)
        else
            self:showInfoDialog("Сундук пуст", "Положи предмет в первый слот сундука или добавь вручную.", "OK")
        end
    end)

    addToolBtn("+ Вручную", 13, colors.headerPanel, colors.success, colors.buttonPressed, function()
        self:showEditItemDialog(nil, { id = "", dmg = 0, displayName = "", price = 1 })
    end)

    addToolBtn("Категории", 13, colors.headerPanel, colors.highlight, colors.buttonPressed, function()
        self:showCategoriesDialog()
    end)

    addToolBtn("Курс приёма", 15, colors.warning, colors.black, colors.warningPressed, function()
        self:showCurrenciesDialog()
    end)

    addToolBtn("Бэкап", 10, colors.inactiveButton, colors.accent, colors.buttonPressed, function()
        local ok, info = self.controller:exportBackup()
        if ok then
            self:showInfoDialog(
                "Бэкап сохранён",
                "Файл: " .. tostring(info) .. " | Для выгрузки: pastebin put /home/shopItems.txt",
                "OK"
            )
        else
            self:showInfoDialog("Ошибка", tostring(info), "OK")
        end
    end)

    local updateBtn
    updateBtn = addToolBtn("Обновить с GitHub", 20, colors.highlight, colors.black, colors.highlightPressed, function()
        if not fs.exists("/home/installer.lua") then
            self:showInfoDialog("Обновление", "Файл /home/installer.lua не найден", "OK")
            return
        end
        updateBtn.text = "Обновление..."
        application:draw()
        local ok, err = pcall(function()
            return os.execute("/home/installer.lua")
        end)
        updateBtn.text = "Обновить с GitHub"
        application:draw()
        if ok then
            self:showInfoDialog("Готово", "Файлы обновлены! Нажми «Перезапуск».", "OK")
        else
            self:showInfoDialog("Ошибка", "Сбой: " .. tostring(err), "OK")
        end
    end)

    addToolBtn("Перезапуск", 14, 0xDC2626, colors.white, 0x991B1B, function()
        self:showConfirmationDialog(
            "Перезапуск",
            "Перезагрузить компьютер для применения обновлений?",
            function()
                require("computer").shutdown(true)
            end
        )
    end)

    addToolBtn("Выйти в ОС", 14, colors.inactiveButton, colors.red or 0xF87171, 0x991B1B, function()
        self:showConfirmationDialog(
            "Выход в консоль",
            "Остановить LOLY SHOP и выйти в терминал OpenOS?",
            function()
                self.app:exit()
            end
        )
    end)

    -- Поле поиска по товарам
    local searchY = 8
    local clearW = 5
    local searchW = W - 6 - clearW - 1
    self.searchField = application:addChild(GUI.input(
        3, searchY, searchW, 1,
        colors.panel, colors.text,
        colors.mutedText, colors.headerPanel,
        colors.text,
        self.searchQuery,
        "Поиск по названию или ID..."
    ))
    self.searchField.onInputFinished = function()
        self.searchQuery = self.searchField.text or ""
        self.offset = 0
        self:renderList()
    end

    local clearBtn = application:addChild(GUI.button(
        3 + searchW + 1, searchY, clearW, 1,
        0xDC2626, colors.white,
        0x991B1B, colors.white,
        "X"
    ))
    clearBtn.onTouch = function()
        self.searchQuery = ""
        self.searchField.text = ""
        self.offset = 0
        self:renderList()
    end

    -- Контейнер виртуального списка (рисуются только видимые строки — работает мгновенно)
    local listY = 10
    local listH = math.max(5, H - listY - 1)
    local listW = W - 6
    self.listX = 3
    self.listY = listY
    self.listW = listW - 1
    self.listH = listH
    self.visibleRows = math.max(1, listH - 1) -- -1 на шапку

    self.listContainer = application:addChild(GUI.container(3, listY, listW - 1, listH))
    self.scrollBar = application:addChild(GUI.scrollBar(
        3 + listW - 1, listY, 1, listH,
        colors.panel, colors.activeButton,
        0, 1, 0,
        0.5, 0.05, true
    ))

    self.scrollBar.onTouch = function()
        local maxOffset = math.max(0, #self.filteredIndices - self.visibleRows)
        if maxOffset > 0 then
            local newOffset = math.floor(self.scrollBar.value * maxOffset + 0.5)
            if newOffset ~= self.offset then
                self.offset = newOffset
                self:renderList()
            end
        end
    end

    self.scrollBar.onScroll = function(_, _, _, delta)
        self:scrollBy(delta > 0 and -1 or 1)
    end

    -- Обработчик колеса мыши (только для админа!)
    local baseHandler = self.originalApplicationEventHandler
    application.eventHandler = function(ws, obj, ...)
        local args = { ... }
        local eventType = args[1]
        local eventUser = nil
        if eventType == "touch" or eventType == "drag" or eventType == "drop" or eventType == "scroll" then
            if type(args[6]) == "string" then eventUser = args[6] end
        elseif eventType == "key_down" or eventType == "key_up" then
            if type(args[5]) == "string" then eventUser = args[5] end
        elseif eventType == "clipboard" then
            if type(args[4]) == "string" then eventUser = args[4] end
        end

        local isInputEvent = (eventType == "touch" or eventType == "drag" or eventType == "drop"
            or eventType == "scroll" or eventType == "key_down" or eventType == "key_up" or eventType == "clipboard")
        if isInputEvent and eventUser and self.app and self.app.isAdminUser and not self.app:isAdminUser(eventUser) then
            ws:consumeEvent()
            return true
        end

        if eventType == "scroll" and #args >= 5 and not self.hasModalOpen then
            local _, mx, my, delta = args[2], args[3], args[4], args[5]
            if mx >= self.listX and mx <= self.listX + self.listW and
               my >= self.listY and my <= self.listY + self.listH then
                self:scrollBy(delta > 0 and -1 or 1)
                return true
            end
        end
        if baseHandler then
            return baseHandler(ws, obj, ...)
        end
        return false
    end

    self:updateItemList(self.controller:getItems(), self.controller:getCategories())
end

function AdminUI:scrollBy(direction)
    local maxOffset = math.max(0, #self.filteredIndices - self.visibleRows)
    if maxOffset <= 0 then return end
    local newOffset = math.max(0, math.min(maxOffset, self.offset + direction))
    if newOffset ~= self.offset then
        self.offset = newOffset
        self.scrollBar.value = self.offset / maxOffset
        self:renderList()
    end
end

function AdminUI:updateItemList(items, categories)
    self.items = items or {}
    self.categories = categories or {}
    self:renderList()
end

function AdminUI:getCategoryName(catId)
    for _, c in ipairs(self.categories) do
        if c.id == catId then
            return c.name
        end
    end
    return tostring(catId or "-")
end

function AdminUI:renderList()
    if not self.listContainer then return end
    local colors = self.config.colors
    local cw = self.listW

    self.listContainer:removeChildren()

    -- Фильтрация индексов
    self.filteredIndices = {}
    local q = string.lower(self.searchQuery or "")
    for i, item in ipairs(self.items) do
        if q == "" then
            table.insert(self.filteredIndices, i)
        else
            local name = string.lower(item.displayName or "")
            local id = string.lower(item.id or "")
            if string.find(name, q, 1, true) or string.find(id, q, 1, true) then
                table.insert(self.filteredIndices, i)
            end
        end
    end

    local total = #self.filteredIndices
    local maxOffset = math.max(0, total - self.visibleRows)
    self.offset = math.max(0, math.min(self.offset, maxOffset))

    -- Вычисление колонок
    local actionsW = 22 -- [Изм.] [^] [v] [X]
    local priceW = 11
    local catW = 20
    local remain = math.max(30, cw - actionsW - priceW - catW - 4)
    local nameW = math.floor(remain * 0.52)
    local idW = remain - nameW

    local nameX = 2
    local idX = nameX + nameW + 1
    local catX = idX + idW + 1
    local priceX = catX + catW + 1
    local actX = priceX + priceW + 1

    -- Шапка таблицы
    self.listContainer:addChild(GUI.panel(1, 1, cw, 1, colors.headerPanel))
    self.listContainer:addChild(GUI.text(nameX, 1, colors.secondaryText, "НАЗВАНИЕ"))
    self.listContainer:addChild(GUI.text(idX, 1, colors.secondaryText, "ID"))
    self.listContainer:addChild(GUI.text(catX, 1, colors.secondaryText, "КАТЕГОРИЯ"))
    self.listContainer:addChild(GUI.text(priceX, 1, colors.secondaryText, "ЦЕНА"))
    self.listContainer:addChild(GUI.text(actX, 1, colors.secondaryText, "ДЕЙСТВИЯ (" .. total .. ")"))

    if total == 0 then
        local msg = "Ничего не найдено"
        self.listContainer:addChild(GUI.text(math.floor((cw - unicode.len(msg)) / 2), 4, colors.mutedText, msg))
    else
        local endIdx = math.min(self.offset + self.visibleRows, total)
        for row = self.offset + 1, endIdx do
            local itemIndex = self.filteredIndices[row]
            local item = self.items[itemIndex]
            local y = (row - self.offset) + 1
            local bg = ((row % 2) == 0) and colors.rowAlt or colors.background

            self.listContainer:addChild(GUI.panel(1, y, cw, 1, bg))

            local dispName = item.displayName or "???"
            if unicode.len(dispName) > nameW - 1 then
                dispName = unicode.sub(dispName, 1, nameW - 3) .. ".."
            end

            local dispId = item.id or "???"
            if item.dmg and item.dmg > 0 then
                dispId = dispId .. ":" .. tostring(item.dmg)
            end
            if unicode.len(dispId) > idW - 1 then
                dispId = unicode.sub(dispId, 1, idW - 3) .. ".."
            end

            local dispCat = self:getCategoryName(item.category)
            if unicode.len(dispCat) > catW - 1 then
                dispCat = unicode.sub(dispCat, 1, catW - 3) .. ".."
            end

            self.listContainer:addChild(GUI.text(nameX, y, colors.text, dispName))
            self.listContainer:addChild(GUI.text(idX, y, colors.mutedText, dispId))
            self.listContainer:addChild(GUI.text(catX, y, colors.secondaryText, dispCat))
            self.listContainer:addChild(GUI.text(priceX, y, colors.accent, tostring(item.price or 0)))

            -- Кнопки: [Изм.] [^] [v] [X]
            local editBtn = self.listContainer:addChild(GUI.button(
                actX, y, 7, 1,
                colors.activeButton, colors.white,
                colors.activeButtonPressed, colors.white,
                "Изм."
            ))
            editBtn.onTouch = function()
                self:showEditItemDialog(itemIndex, item)
            end

            local upBtn = self.listContainer:addChild(GUI.button(
                actX + 8, y, 3, 1,
                colors.inactiveButton, colors.text,
                colors.buttonPressed, colors.white,
                "^"
            ))
            upBtn.onTouch = function()
                if q == "" then
                    self.controller:moveItem(itemIndex, -1)
                end
            end

            local downBtn = self.listContainer:addChild(GUI.button(
                actX + 12, y, 3, 1,
                colors.inactiveButton, colors.text,
                colors.buttonPressed, colors.white,
                "v"
            ))
            downBtn.onTouch = function()
                if q == "" then
                    self.controller:moveItem(itemIndex, 1)
                end
            end

            local delBtn = self.listContainer:addChild(GUI.button(
                actX + 16, y, 3, 1,
                0xDC2626, colors.white,
                0x991B1B, colors.white,
                "X"
            ))
            delBtn.onTouch = function()
                self:showConfirmationDialog(
                    "Удаление товара",
                    "Удалить \"" .. tostring(item.displayName or item.id) .. "\"?",
                    function()
                        self.controller:removeItem(itemIndex)
                    end
                )
            end
        end
    end

    if total > self.visibleRows then
        self.scrollBar.hidden = false
        self.scrollBar.maximumValue = 1
        self.scrollBar.shownValueCount = self.visibleRows / total
        self.scrollBar.value = maxOffset > 0 and (self.offset / maxOffset) or 0
    else
        self.scrollBar.hidden = true
    end

    self.application:draw()
end

-- Универсальный полный редактор товара (автофокус сразу на поле Цена)
function AdminUI:showEditItemDialog(itemIndex, item)
    local app = self.app
    local application = self.application
    local colors = self.config.colors
    local isNew = (itemIndex == nil)

    self.hasModalOpen = true
    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W, H = 58, 19
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.text, isNew and "+ Новый товар" or "Редактирование товара"))

    local inputs = {}
    local closed = false
    local focusTimer = nil
    local function closeDialog()
        if closed then return end
        closed = true
        if focusTimer then
            event.cancel(focusTimer)
            focusTimer = nil
        end
        for _, inp in ipairs(inputs) do
            cleanupInput(inp)
        end
        dialog:remove()
        overlay:remove()
        self.hasModalOpen = false
        application:draw()
    end

    local closeBtn = dialog:addChild(GUI.button(W - 5, 2, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X"))
    closeBtn.onTouch = closeDialog

    local function makeInput(y, label, value, placeholder)
        dialog:addChild(GUI.text(4, y, colors.secondaryText, label))
        local inp = dialog:addChild(GUI.input(
            18, y, W - 21, 1,
            colors.background, colors.text,
            colors.mutedText, colors.headerPanel,
            colors.text,
            tostring(value or ""),
            placeholder or ""
        ))
        table.insert(inputs, inp)
        return inp
    end

    local priceInput = makeInput(4, "Цена (эм.):", item.price or 1, "Например: 120.5")
    local nameInput = makeInput(6, "Название:", item.displayName or "", "Название товара")
    local idInput = makeInput(8, "ID:", item.id or "", "mod:item_name")
    local dmgInput = makeInput(10, "DMG:", item.dmg or 0, "0")

    -- Выбор категории
    dialog:addChild(GUI.text(4, 12, colors.secondaryText, "Категория:"))
    local cats = self.controller:getCategories()
    local catBox = dialog:addChild(GUI.comboBox(
        18, 12, W - 21, 1,
        colors.background, colors.text,
        colors.headerPanel, colors.secondaryText
    ))
    local selectedIdx = 1
    for i, cat in ipairs(cats) do
        catBox:addItem(cat.name)
        if cat.id == item.category then
            selectedIdx = i
        end
    end
    catBox.selectedItem = selectedIdx

    local cancelBtn = dialog:addChild(GUI.button(4, H - 3, 20, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена"))
    local saveBtn = dialog:addChild(GUI.button(W - 24, H - 3, 20, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Сохранить"))

    local function doSave()
        if closed then return end
        local chosenCat = cats[catBox.selectedItem] and cats[catBox.selectedItem].id or (cats[1] and cats[1].id) or "other"
        local fields = {
            displayName = nameInput.text,
            id = idInput.text,
            dmg = tonumber(dmgInput.text) or 0,
            price = priceInput.text,
            category = chosenCat
        }
        local ok, err
        if isNew then
            ok, err = self.controller:addItem(fields)
        else
            ok, err = self.controller:updateItem(itemIndex, fields)
        end
        if ok then
            closeDialog()
        else
            self:showInfoDialog("Ошибка", tostring(err or "Не удалось сохранить"), "OK")
        end
    end

    for _, inp in ipairs(inputs) do
        bindEnterKey(inp, doSave)
    end

    cancelBtn.onTouch = closeDialog
    saveBtn.onTouch = doSave

    focusTimer = focusInputNow(application, priceInput, function() return closed end)
end

-- Менеджер категорий: менять порядок (^ / v), переименовывать, добавлять, удалять
function AdminUI:showCategoriesDialog()
    local app = self.app
    local application = self.application
    local colors = self.config.colors
    local cats = self.controller:getCategories()

    self.hasModalOpen = true
    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W = 62
    local H = math.min(app.screenHeight - 4, math.max(12, #cats * 2 + 9))
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.highlight, "Управление категориями"))

    local function closeDialog()
        dialog:remove()
        overlay:remove()
        self.hasModalOpen = false
        application:draw()
    end

    local function reopen()
        closeDialog()
        self:showCategoriesDialog()
    end

    local closeBtn = dialog:addChild(GUI.button(W - 5, 2, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X"))
    closeBtn.onTouch = closeDialog

    local y = 4
    for i, cat in ipairs(cats) do
        local idx = i
        local bg = (i % 2 == 0) and colors.rowAlt or colors.background
        dialog:addChild(GUI.panel(3, y, W - 6, 1, bg))

        local label = cat.name or cat.id
        if unicode.len(label) > 22 then
            label = unicode.sub(label, 1, 20) .. ".."
        end
        dialog:addChild(GUI.text(4, y, colors.text, label))
        dialog:addChild(GUI.text(28, y, colors.mutedText, cat.id or ""))

        local renBtn = dialog:addChild(GUI.button(W - 22, y, 6, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Имя"))
        renBtn.onTouch = function()
            self:showSingleInputDialog("Переименовать категорию", "Новое имя:", cat.name, function(val)
                local ok, err = self.controller:renameCategory(idx, val)
                if ok then reopen() else self:showInfoDialog("Ошибка", tostring(err), "OK") end
            end)
        end

        local upBtn = dialog:addChild(GUI.button(W - 15, y, 3, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "^"))
        upBtn.onTouch = function()
            if self.controller:moveCategory(idx, -1) then reopen() end
        end

        local downBtn = dialog:addChild(GUI.button(W - 11, y, 3, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "v"))
        downBtn.onTouch = function()
            if self.controller:moveCategory(idx, 1) then reopen() end
        end

        local delBtn = dialog:addChild(GUI.button(W - 7, y, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X"))
        delBtn.onTouch = function()
            self:showConfirmationDialog("Удалить категорию?", "Удалить \"" .. tostring(cat.name) .. "\"?", function()
                self.controller:removeCategory(idx)
                reopen()
            end)
        end

        y = y + 2
    end

    local addBtn = dialog:addChild(GUI.button(4, H - 3, 22, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "+ Новая категория"))
    addBtn.onTouch = function()
        self:showNewCategoryDialog(reopen)
    end

    local doneBtn = dialog:addChild(GUI.button(W - 22, H - 3, 18, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Закрыть"))
    doneBtn.onTouch = closeDialog

    application:draw()
end

function AdminUI:showNewCategoryDialog(onCreated)
    local app = self.app
    local application = self.application
    local colors = self.config.colors

    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W, H = 50, 13
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.highlight, "Новая категория"))

    dialog:addChild(GUI.text(4, 4, colors.secondaryText, "Название:"))
    local nameInput = dialog:addChild(GUI.input(15, 4, W - 18, 1, colors.background, colors.text, colors.mutedText, colors.headerPanel, colors.text, "", "Например: Оружие"))

    dialog:addChild(GUI.text(4, 6, colors.secondaryText, "ID (лат.):"))
    local idInput = dialog:addChild(GUI.input(15, 6, W - 18, 1, colors.background, colors.text, colors.mutedText, colors.headerPanel, colors.text, "", "weapons"))

    local closed = false
    local focusTimer = nil
    local function closeDialog()
        if closed then return end
        closed = true
        if focusTimer then
            event.cancel(focusTimer)
            focusTimer = nil
        end
        cleanupInput(nameInput)
        cleanupInput(idInput)
        dialog:remove()
        overlay:remove()
        application:draw()
    end

    local function doCreate()
        if closed then return end
        local ok, err = self.controller:addCategory({ id = idInput.text, name = nameInput.text })
        if ok then
            closeDialog()
            if onCreated then onCreated() end
        else
            self:showInfoDialog("Ошибка", tostring(err or "Не удалось создать"), "OK")
        end
    end

    bindEnterKey(nameInput, doCreate)
    bindEnterKey(idInput, doCreate)

    dialog:addChild(GUI.button(4, H - 3, 18, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 22, H - 3, 18, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Создать")).onTouch = doCreate

    focusTimer = focusInputNow(application, nameInput, function() return closed end)
end

-- Окно курса приёма валют (изменение цены, добавление, удаление)
function AdminUI:showCurrenciesDialog()
    local app = self.app
    local application = self.application
    local colors = self.config.colors
    local currencies = self.controller:getCurrencies()

    self.hasModalOpen = true
    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W = 62
    local H = math.min(app.screenHeight - 4, math.max(12, #currencies * 2 + 9))
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.accent, "Курс приёма валют"))

    local function closeDialog()
        dialog:remove()
        overlay:remove()
        self.hasModalOpen = false
        application:draw()
    end

    local function reopen()
        closeDialog()
        self:showCurrenciesDialog()
    end

    dialog:addChild(GUI.button(W - 5, 2, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X")).onTouch = closeDialog

    local maxRows = math.max(1, math.floor((H - 8) / 2))
    local y = 4
    if #currencies == 0 then
        dialog:addChild(GUI.text(4, 5, colors.mutedText, "Список валют пуст. Добавь валюту кнопкой ниже."))
    else
        for i, currency in ipairs(currencies) do
            if i > maxRows then break end
            local idx = i
            local bg = (i % 2 == 0) and colors.rowAlt or colors.background
            dialog:addChild(GUI.panel(3, y, W - 6, 1, bg))

            local dispName = currency.displayName or currency.id or "Валюта"
            if unicode.len(dispName) > 24 then
                dispName = unicode.sub(dispName, 1, 22) .. ".."
            end
            dialog:addChild(GUI.text(4, y, colors.text, dispName))
            dialog:addChild(GUI.text(30, y, colors.accent, tostring(currency.price or 0) .. " эм."))

            dialog:addChild(GUI.button(W - 15, y, 7, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Цена")).onTouch = function()
                self:showSingleInputDialog("Изменение курса", tostring(currency.displayName or "Валюта") .. ":", currency.price, function(val)
                    local ok, err = self.controller:updateCurrencyPrice(idx, val)
                    if ok then
                        reopen()
                    else
                        self:showInfoDialog("Ошибка", tostring(err or "Некорректный курс"), "OK")
                    end
                end)
            end

            dialog:addChild(GUI.button(W - 7, y, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X")).onTouch = function()
                self:showConfirmationDialog(
                    "Удаление валюты",
                    "Удалить \"" .. tostring(currency.displayName or currency.id) .. "\"?",
                    function()
                        local ok, err = self.controller:removeCurrency(idx)
                        if ok then
                            reopen()
                        else
                            self:showInfoDialog("Ошибка", tostring(err or "Не удалось удалить"), "OK")
                        end
                    end
                )
            end
            y = y + 2
        end
    end

    dialog:addChild(GUI.button(4, H - 3, 16, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "+ Из сундука")).onTouch = function()
        local item = self.controller:scanFirstItemFromChest()
        if item then
            self:showAddCurrencyDialog(item, reopen)
        else
            self:showInfoDialog("Сундук пуст", "Положи валюту в первый слот сундука или добавь вручную.", "OK")
        end
    end

    dialog:addChild(GUI.button(22, H - 3, 14, 1, colors.headerPanel, colors.success, colors.buttonPressed, colors.white, "+ Вручную")).onTouch = function()
        self:showAddCurrencyDialog({ id = "", dmg = 0, displayName = "", price = 1 }, reopen)
    end

    dialog:addChild(GUI.button(W - 18, H - 3, 14, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Закрыть")).onTouch = closeDialog
    application:draw()
end

function AdminUI:showAddCurrencyDialog(prefill, onCreated)
    local app = self.app
    local application = self.application
    local colors = self.config.colors
    prefill = prefill or {}

    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W, H = 56, 16
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.accent, "+ Новая валюта приёма"))

    local inputs = {}
    local closed = false
    local focusTimer = nil
    local function closeDialog()
        if closed then return end
        closed = true
        if focusTimer then
            event.cancel(focusTimer)
            focusTimer = nil
        end
        for _, inp in ipairs(inputs) do
            cleanupInput(inp)
        end
        dialog:remove()
        overlay:remove()
        application:draw()
    end

    dialog:addChild(GUI.button(W - 5, 2, 3, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "X")).onTouch = closeDialog

    local function makeInput(y, label, value, placeholder)
        dialog:addChild(GUI.text(4, y, colors.secondaryText, label))
        local inp = dialog:addChild(GUI.input(
            18, y, W - 21, 1,
            colors.background, colors.text,
            colors.mutedText, colors.headerPanel,
            colors.text,
            tostring(value or ""),
            placeholder or ""
        ))
        table.insert(inputs, inp)
        return inp
    end

    local priceInput = makeInput(4, "Курс (эм.):", prefill.price or 1, "Например: 2.5")
    local nameInput = makeInput(6, "Название:", prefill.displayName or "", "Например: Золотой слиток")
    local idInput = makeInput(8, "ID:", prefill.id or "", "mod:item_name")
    local dmgInput = makeInput(10, "DMG:", prefill.dmg or 0, "0")

    local function doCreate()
        if closed then return end
        local ok, err = self.controller:addCurrency({
            price = priceInput.text,
            displayName = nameInput.text,
            id = idInput.text,
            dmg = dmgInput.text
        })
        if ok then
            closeDialog()
            if onCreated then onCreated() end
        else
            self:showInfoDialog("Ошибка", tostring(err or "Не удалось добавить"), "OK")
        end
    end

    for _, inp in ipairs(inputs) do
        bindEnterKey(inp, doCreate)
    end

    dialog:addChild(GUI.button(4, H - 3, 20, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 24, H - 3, 20, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Добавить")).onTouch = doCreate

    focusTimer = focusInputNow(application, priceInput, function() return closed end)
end

-- Универсальный мини-диалог ввода с мгновенным автофокусом
function AdminUI:showSingleInputDialog(title, label, initialValue, onSave)
    local app = self.app
    local application = self.application
    local colors = self.config.colors

    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W, H = 50, 11
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.border))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.panel(2, 2, W - 2, 1, colors.headerPanel))
    dialog:addChild(GUI.text(4, 2, colors.text, title))
    dialog:addChild(GUI.text(4, 4, colors.secondaryText, label))

    local inp = dialog:addChild(GUI.input(
        4, 6, W - 8, 1,
        colors.background, colors.text,
        colors.mutedText, colors.headerPanel,
        colors.text,
        tostring(initialValue or ""),
        ""
    ))

    local closed = false
    local focusTimer = nil
    local function closeDialog()
        if closed then return end
        closed = true
        if focusTimer then
            event.cancel(focusTimer)
            focusTimer = nil
        end
        cleanupInput(inp)
        dialog:remove()
        overlay:remove()
        application:draw()
    end

    local function doSave()
        if closed then return end
        local val = inp.text
        closeDialog()
        if onSave then onSave(val) end
    end

    bindEnterKey(inp, doSave)

    dialog:addChild(GUI.button(4, H - 3, 18, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 22, H - 3, 18, 1, colors.activeButton, colors.white, colors.activeButtonPressed, colors.white, "Сохранить")).onTouch = doSave

    focusTimer = focusInputNow(application, inp, function() return closed end)
end

function AdminUI:showConfirmationDialog(title, message, onConfirm)
    local app = self.app
    local application = self.application
    local colors = self.config.colors

    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W = math.max(44, unicode.len(message) + 8)
    local H = 9
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, 0xDC2626))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.text(4, 2, colors.text, title))
    dialog:addChild(GUI.text(4, 4, colors.secondaryText, message))

    local function closeDialog()
        dialog:remove()
        overlay:remove()
        application:draw()
    end

    dialog:addChild(GUI.button(4, H - 3, 16, 1, colors.inactiveButton, colors.text, colors.buttonPressed, colors.white, "Отмена")).onTouch = closeDialog
    dialog:addChild(GUI.button(W - 20, H - 3, 16, 1, 0xDC2626, colors.white, 0x991B1B, colors.white, "Удалить")).onTouch = function()
        closeDialog()
        if onConfirm then onConfirm() end
    end

    application:draw()
end

function AdminUI:showInfoDialog(title, message, buttonText)
    local app = self.app
    local application = self.application
    local colors = self.config.colors

    local overlay = application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, 0x000000))
    overlay.opacity = 0.5

    local W = math.min(app.screenWidth - 6, math.max(42, unicode.len(message) + 8))
    local H = 9
    local dialog = application:addChild(GUI.window(
        math.floor((app.screenWidth - W) / 2),
        math.floor((app.screenHeight - H) / 2),
        W, H
    ))

    dialog:addChild(GUI.panel(1, 1, W, H, colors.highlight))
    dialog:addChild(GUI.panel(2, 2, W - 2, H - 2, colors.panel))
    dialog:addChild(GUI.text(4, 2, colors.text, title))

    local shownMsg = message
    if unicode.len(shownMsg) > W - 8 then
        shownMsg = unicode.sub(shownMsg, 1, W - 10) .. ".."
    end
    dialog:addChild(GUI.text(4, 4, colors.secondaryText, shownMsg))

    dialog:addChild(GUI.button(
        math.floor(W / 2 - 8), H - 3, 16, 1,
        colors.headerPanel, colors.text,
        colors.buttonPressed, colors.white,
        buttonText or "OK"
    )).onTouch = function()
        dialog:remove()
        overlay:remove()
        application:draw()
    end

    application:draw()
end

return AdminUI
