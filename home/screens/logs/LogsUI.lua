local component = require("component")
local GUI = require("GUI")
local event = require("event")
local unicode = require("unicode")

local LogsUI = {}
LogsUI.__index = LogsUI

function LogsUI.new(screen)
    local self = setmetatable({}, LogsUI)
    self.screen = screen
    self.app = screen:getApp()
    self.model = screen.model
    
    -- НЕ сохраняем контроллер в конструкторе, он будет доступен позже через screen.controller
    
    -- Получаем конфиг только из app
    self.config = self.app and self.app.config
    
    -- Компоненты UI для списка логов
    self.logsContainer = nil
    self.logsContent = nil
    self.scrollBar = nil
    self.userDropdown = nil
    self.noLogsText = nil
    
    return self
end

function LogsUI:initialize()
    if not self.screen then
        error("Screen is not set when initializing LogsUI")
    end
    
    if not self.screen.app then
        error("App is not set in screen when initializing LogsUI")
    end
    
    self.app = self.screen.app
    self.application = self.app.application
    
    -- Сохраняем оригинальный обработчик событий приложения
    self.originalEventHandler = self.application.eventHandler
    
    self.controller = self.screen.controller
    if not self.controller then
        error("Controller is not set when initializing LogsUI")
    end
    -- Получаем конфиг из контроллера или из app
    self.config = self.controller.config or self.app.config
    if not self.config then
        error("Config is not available in LogsUI")
    end
    
    -- Явно принуждаем контроллер загрузить логи
    self.controller:loadLogs()
    
    -- Обновляем список пользователей
    self:updateUsersList()
end

function LogsUI:drawInterface()
    -- Очищаем интерфейс
    self.application:removeChildren()
    
    -- Используем цвета из конфигурации
    local colors = self.config.colors
    
    -- Создаем фон
    self.application:addChild(GUI.panel(1, 1, self.app.screenWidth, self.app.screenHeight, colors.background))
    
    -- Заголовок
    self:createTitle()
    
    -- Контейнер для контента
    local contentY = 3
    local contentHeight = self.app.screenHeight - contentY - 1
    
    -- Панель фильтров
    local filterHeight = 3
    self:createFiltersPanel(1, contentY, self.app.screenWidth, filterHeight)
    
    -- Список логов
    self:createLogsList(1, contentY + filterHeight, self.app.screenWidth, contentHeight - filterHeight - 1)
    
    -- Кнопка возврата в магазин
    self:createBackButton()
    
    -- Загружаем логи
    self.controller:loadLogs()

    -- Обновляем списки
    self:updateUsersList()
    self:updateLogsList()
end

function LogsUI:createTitle()
    local colors = self.config.colors
    
    -- Полоса заголовка
    self.application:addChild(GUI.panel(1, 1, self.app.screenWidth, 2, colors.headerPanel))
    
    -- Заголовок
    local title = "ИСТОРИЯ ОПЕРАЦИЙ"
    self.application:addChild(GUI.text(
        math.floor(self.app.screenWidth / 2 - unicode.len(title) / 2),
        1,
        colors.text,
        title
    ))
    
    -- Информация о пользователе
    local currentUser = self.model.currentUser or "Unknown"
    self.application:addChild(GUI.text(
        2,
        1,
        colors.accent,
        "Пользователь: " .. currentUser
    ))
end

function LogsUI:createFiltersPanel(x, y, width, height)
    local colors = self.config.colors
    
    -- Панель фильтров
    local panel = self.application:addChild(GUI.panel(x, y, width, height, colors.panel))
    
    -- Текст "Фильтр по пользователю:"
    self.application:addChild(GUI.text(
        x + 2,
        y + 1,
        colors.text,
        "Фильтр по пользователю:"
    ))
    
    -- Выпадающий список с пользователями
    local dropdownWidth = 20
    
    -- Создаем выпадающий список
    self.userDropdown = self.application:addChild(GUI.comboBox(
        x + 24,
        y + 1,
        dropdownWidth,
        1,
        colors.background,
        colors.text,
        colors.activeButton,
        colors.text
    ))
    
    -- Заполняем выпадающий список пользователями
    self:updateUsersList()
    
    -- Обработчик выбора пользователя
    self.userDropdown.onItemSelected = function()
        local users = self.controller:getAllUsers()
        if self.userDropdown and self.userDropdown.selectedItem and users and users[self.userDropdown.selectedItem] then
            local selectedUser = users[self.userDropdown.selectedItem]
            if selectedUser == "Все пользователи" then
                self.controller:setUserFilter("all")
            else
                self.controller:setUserFilter(selectedUser)
            end
            -- Обновляем список логов после изменения фильтра
            self:updateLogsList()
        end
    end
end

function LogsUI:updateUsersList()
    if not self.userDropdown then
        return
    end
    
    -- Очищаем текущий список
    while self.userDropdown:count() > 0 do
        self.userDropdown:removeItem(1)
    end
    
    -- Получаем список пользователей
    local users = self.controller:getAllUsers()
    
    -- Если список пустой, добавляем хотя бы "Все пользователи"
    if not users or #users == 0 then
        users = {"Все пользователи"}
    end
    
    -- Заполняем выпадающий список
    for i, username in ipairs(users) do
        if username then
            self.userDropdown:addItem(username)
        end
    end
    
    -- Устанавливаем первый элемент как выбранный
    if self.userDropdown:count() > 0 then
        self.userDropdown.selectedItem = 1
    end
end

function LogsUI:createLogsList(x, y, width, height)
    local colors = self.config.colors
    local keyboard = require("keyboard")
    
    -- Создаем контейнер для списка с поддержкой скроллинга
    self.logsContainer = self.application:addChild(GUI.container(x, y, width, height))
    
    -- Добавляем скроллбар
    self.scrollBar = self.logsContainer:addChild(GUI.scrollBar(
        self.logsContainer.width - 1,
        1,
        1,
        self.logsContainer.height,
        colors.border,
        colors.text,
        0,
        1,
        1,
        1,
        1,
        true
    ))
    
    -- Создаем контейнер для элементов списка, который будет скроллиться
    self.logsContent = self.logsContainer:addChild(GUI.container(1, 1, self.logsContainer.width - 2, 1))
    
    -- Связываем скроллбар с контейнером
    self.scrollBar.onTouch = function()
        if self.scrollBar and self.scrollBar.value and self.logsContent and self.logsContainer then
            self.logsContent.localY = -math.floor(self.scrollBar.value * (self.logsContent.height - self.logsContainer.height))
            self.application:draw()
        end
    end
    
    -- Добавляем поддержку скроллинга колесиком мыши
    self.logsContainer.eventHandler = function(mainContainer, logsContainer, eventData)
        if eventData and eventData[1] == "scroll" then
            local x, y = eventData[3], eventData[4]
            
            if x >= logsContainer.x and x <= logsContainer.x + logsContainer.width and
               y >= logsContainer.y and y <= logsContainer.y + logsContainer.height then
                
                local delta = eventData[5]
                
                -- Вертикальная прокрутка
                if self.scrollBar and self.logsContent and self.logsContainer and self.logsContent.height > self.logsContainer.height then
                    local newValue = (self.scrollBar.value or 0) - delta * 0.05
                    
                    if newValue < 0 then
                        newValue = 0
                    elseif newValue > 1 then
                        newValue = 1
                    end
                    
                    self.scrollBar.value = newValue
                    self.logsContent.localY = -math.floor(newValue * (self.logsContent.height - self.logsContainer.height))
                    self.application:draw()
                end
                
                return true
            end
        end
        
        return false
    end
    
    -- Текст при отсутствии логов
    self.noLogsText = self.application:addChild(GUI.text(
        x + math.floor(width / 2 - unicode.len("Логи не найдены") / 2),
        y + math.floor(height / 2),
        colors.secondaryText,
        "Логи не найдены"
    ))
    self.noLogsText.hidden = true
end

function LogsUI:createBackButton()
    local colors = self.config.colors
    
    -- Кнопка возврата в магазин
    local backButton = self.application:addChild(GUI.button(
        self.app.screenWidth - 15,
        self.app.screenHeight,
        15,
        1,
        colors.activeButton,
        colors.text,
        colors.buttonPressed,
        colors.text,
        "Назад в магазин"
    ))
    
    backButton.onTouch = function()
        -- Восстанавливаем оригинальный обработчик событий приложения перед возвратом в магазин
        if self.originalEventHandler then
            self.application.eventHandler = self.originalEventHandler
        end
        self.screen:goToShop()
    end
end

function LogsUI:updateLogsList()
    if not self.logsContent then
        return
    end
    
    -- Очищаем список
    self.logsContent:removeChildren()
    
    -- Получаем отфильтрованные логи
    local logs = self.controller:getFilteredLogs()
    
    -- Проверяем, есть ли логи
    if #logs == 0 then
        self.noLogsText.hidden = false
        -- Обновляем размер контента
        self.logsContent.height = 1
        -- Скрываем скроллбар
        if self.scrollBar then
            self.scrollBar.hidden = true
        end
    else
        self.noLogsText.hidden = true
        
        -- Устанавливаем начальную позицию Y для первого лога
        local yPos = 1
        
        -- Добавляем логи в список
        for _, log in ipairs(logs) do
            yPos = self:addLogToList(log, yPos)
        end
        
        -- Обновляем размер контента
        self.logsContent.height = math.max(yPos, self.logsContainer.height)
        
        -- Обновляем скроллбар
        if self.logsContent.height > self.logsContainer.height then
            if self.scrollBar then
                self.scrollBar.hidden = false
                if self.scrollBar.setValues then
                    self.scrollBar:setValues(0, 0, (self.logsContent.height - self.logsContainer.height) / self.logsContent.height, 0.05, 1)
                    self.scrollBar:moveToBack()
                end
            end
        else
            if self.scrollBar then
                self.scrollBar.hidden = true
            end
        end
    end
    
    -- Перерисовываем интерфейс
    self.application:draw()
end

function LogsUI:addLogToList(log, yPos)
    if not log or type(log) ~= "table" then
        return yPos
    end
    
    local colors = self.config.colors
    local logHeight = 5  -- Высота блока лога (включая отступ)
    
    -- Определяем цвет фона (чередование для читабельности)
    local rowColor = (yPos % 8 < 4) and 0x333333 or 0x383838
    
    -- Создаем панель для лога
    local logPanel = self.logsContent:addChild(
        GUI.panel(1, yPos, self.logsContent.width, logHeight - 1, rowColor)
    )
    
    -- Функция для форматирования операции
    local function getOperationText(log)
        local operationText = "Неизвестная операция"
        
        if log.type == "purchase" or log.type == "buy" then
            operationText = "Покупка"
        elseif log.type == "topup" then
            operationText = "Пополнение баланса"
        elseif log.type == "sale" then
            operationText = "Продажа"
        end
        
        return operationText
    end
    
    -- Цвет для изменения баланса
    local balanceChange = self.controller:getBalanceChange(log)
    local balanceColor = balanceChange > 0 and 0x33CC33 or balanceChange < 0 and 0xFF3333 or colors.text
    
    -- Формируем строки для отображения
    local line1 = string.format(
        "[%s] %s - %s",
        log.time or "Unknown",
        log.user or "Unknown",
        getOperationText(log)
    )
    
    local line2
    if log.type == "purchase" or log.type == "buy" then
        line2 = string.format(
            "  Куплено: %s x%.2f",
            log.itemName or "Unknown",
            log.itemCount or 0
        )
    elseif log.type == "topup" then
        line2 = string.format(
            "  Пополнено: %.2f емов",
            log.priceCount or 0
        )
    elseif log.type == "sale" then
        line2 = string.format(
            "  Продано: %s x%.2f",
            log.itemName or "Unknown",
            log.itemCount or 0
        )
    else
        line2 = "  Детали операции недоступны"
    end
    
    -- Строка с деталями оплаты
    local paymentText
    if log.type == "purchase" or log.type == "buy" then
        paymentText = string.format(
            "  Оплачено: %.2f емов",
            log.priceCount or 0
        )
    elseif log.type == "topup" then
        paymentText = string.format(
            "  Валюта: %s x%.2f",
            log.priceName or (log.itemName or "Unknown"),
            log.itemCount or 0
        )
    elseif log.type == "sale" then
        paymentText = string.format(
            "  Получено: %.2f емов",
            log.priceCount or 0
        )
    else
        paymentText = ""
    end
    
    -- Строка с балансом
    local balanceText
    if log.userBalance then
        local changeText
        -- Форматируем изменение баланса с двумя десятичными знаками
        if balanceChange > 0 then
            changeText = string.format("+%.2f", balanceChange)
        else
            changeText = string.format("%.2f", balanceChange)
        end
        balanceText = string.format("  Баланс: %.2f (%s)", log.userBalance, changeText)
    else
        balanceText = "  Баланс: Неизвестно"
    end
    
    -- Добавляем текстовые элементы в панель
    self.logsContent:addChild(GUI.text(2, yPos, colors.text, line1))
    self.logsContent:addChild(GUI.text(2, yPos + 1, colors.secondaryText, line2))
    self.logsContent:addChild(GUI.text(2, yPos + 2, colors.secondaryText, paymentText))
    self.logsContent:addChild(GUI.text(2, yPos + 3, balanceColor, balanceText))
    
    -- Возвращаем новую позицию Y для следующего элемента
    return yPos + logHeight
end

return LogsUI
