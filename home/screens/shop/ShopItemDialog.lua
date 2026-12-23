local GUI = require("GUI")
local unicode = require("unicode")
local event = require("event")

local ShopItemDialog = {}
ShopItemDialog.__index = ShopItemDialog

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

function ShopItemDialog.new(app, item, controller, config)
    local self = setmetatable({}, ShopItemDialog)

    self.app = app
    self.application = app.application
    self.item = item
    self.controller = controller
    self.config = config
    self.dialog = nil
    self.backdrop = nil
    self.isClosing = false

    return self
end

function ShopItemDialog:show()
    self:close()
    self.isClosing = false

    local colors = self.config.colors
    local screenWidth = self.app.screenWidth
    local screenHeight = self.app.screenHeight

    -- Увеличенная ширина, чтобы быстрые кнопки не прилипали к рамке
    local dialogW = math.min(68, math.max(60, math.floor(screenWidth * 0.48)))
    local dialogH = 19
    local dialogX = math.floor((screenWidth - dialogW) / 2)
    local dialogY = math.floor((screenHeight - dialogH) / 2)

    -- Невидимая подложка на весь экран: клик вне окна закрывает его
    self.backdrop = self.application:addChild(GUI.object(1, 1, screenWidth, screenHeight))
    self.backdrop.eventHandler = function(_, _, e1)
        if e1 == "touch" and not self.isClosing then
            self:close()
            return true
        end
    end

    -- Основное окно (тёмная карточка с рамкой)
    self.dialog = self.application:addChild(GUI.window(dialogX, dialogY, dialogW, dialogH))

    self.dialog:addChild(GUI.panel(1, 1, dialogW, dialogH, colors.border))
    self.dialog:addChild(GUI.panel(2, 2, dialogW - 2, dialogH - 2, colors.panel))
    self.dialog:addChild(GUI.panel(2, 2, dialogW - 2, 2, colors.headerPanel))
    self.dialog:addChild(GUI.panel(2, 4, dialogW - 2, 1, colors.activeButton))

    local title = self.item.displayName or "Товар"
    if unicode.len(title) > dialogW - 12 then
        title = unicode.sub(title, 1, dialogW - 15) .. "..."
    end
    self.dialog:addChild(GUI.text(4, 2, colors.text, "◆ " .. title))

    -- Яркая красная кнопка закрытия [ X ]
    local closeBtn = self.dialog:addChild(GUI.button(
        dialogW - 5, 2, 3, 1,
        0xDC2626, colors.white,
        0x991B1B, colors.white,
        "X"
    ))
    closeBtn.onTouch = function()
        if self.isClosing then return end
        self:close()
    end

    -- Данные о товаре и балансе
    local stock = 0
    if self.controller then
        stock = self.controller:getItemStock(self.item)
    end

    local unitPrice = tonumber(self.item.price) or 0
    local currentUserBalance = 0
    if self.controller and self.controller.userBalance then
        local username = self.controller.model.currentUser or "Unknown"
        currentUserBalance = self.controller.userBalance:getBalance(username)
    end

    local maxAffordable = 0
    if unitPrice > 0 then
        maxAffordable = math.floor(currentUserBalance / unitPrice)
    else
        maxAffordable = stock
    end
    local maxBuyable = math.max(1, math.min(1152, stock, maxAffordable))

    -- 3 карточки-метрики
    local statY = 6
    local boxW = math.floor((dialogW - 8) / 3)
    local x1 = 3
    local x2 = x1 + boxW + 1
    local x3 = x2 + boxW + 1

    local function drawStatCard(x, w, label, value, valueColor)
        self.dialog:addChild(GUI.panel(x, statY, w, 3, colors.headerPanel))
        local lblX = x + math.floor((w - unicode.len(label)) / 2)
        local valX = x + math.floor((w - unicode.len(value)) / 2)
        self.dialog:addChild(GUI.text(lblX, statY, colors.secondaryText, label))
        self.dialog:addChild(GUI.text(valX, statY + 1, valueColor, value))
    end

    local stockColor = stock > 0 and colors.success or colors.red
    drawStatCard(x1, boxW, "В наличии", tostring(stock) .. " шт.", stockColor)
    drawStatCard(x2, boxW, "Цена за шт.", formatMoney(unitPrice) .. " эм.", colors.accent)
    drawStatCard(x3, dialogW - x3 - 2, "Ваш баланс", formatMoney(currentUserBalance) .. " эм.", colors.highlight)

    -- Выбор количества
    local currentBuyCount = 1
    local countRowY = 10

    local countBgW = 14
    local countBgX = math.floor((dialogW - countBgW) / 2)
    self.dialog:addChild(GUI.panel(countBgX, countRowY, countBgW, 1, colors.background))

    local countLabel = self.dialog:addChild(GUI.text(
        countBgX, countRowY, colors.text, tostring(currentBuyCount)
    ))

    local totalPriceLabel = self.dialog:addChild(GUI.text(
        3, countRowY + 4, colors.accent, ""
    ))

    local function updateDisplay()
        if not self.dialog or not self.dialog.children or self.isClosing then
            return
        end

        local cText = tostring(currentBuyCount) .. " шт."
        countLabel.text = cText
        countLabel.localX = countBgX + math.floor((countBgW - unicode.len(cText)) / 2)

        local totalPrice = roundMoney(unitPrice * currentBuyCount)
        local canAfford = (currentUserBalance >= totalPrice) and (stock >= currentBuyCount)
        local totalStr = "Итого: " .. formatMoney(totalPrice) .. " емов"
        if stock < currentBuyCount then
            totalStr = totalStr .. "  (мало на складе)"
        elseif currentUserBalance < totalPrice then
            totalStr = totalStr .. "  (не хватает средств)"
        end

        totalPriceLabel.text = totalStr
        totalPriceLabel.color = canAfford and colors.success or colors.red
        totalPriceLabel.localX = math.floor((dialogW - unicode.len(totalStr)) / 2)

        if self.application then
            self.application:draw()
        end
    end

    local function changeCount(delta)
        if self.isClosing then return end
        local newCount = currentBuyCount + delta
        if newCount < 1 then
            newCount = 1
        elseif newCount > 1152 then
            newCount = 1152
        end
        currentBuyCount = newCount
        updateDisplay()
    end

    -- Кнопки -1 / +1 / МАКС
    self.dialog:addChild(GUI.button(
        countBgX - 6, countRowY, 5, 1,
        colors.inactiveButton, colors.text,
        colors.buttonPressed, colors.white,
        "-1"
    )).onTouch = function() changeCount(-1) end

    self.dialog:addChild(GUI.button(
        countBgX + countBgW + 1, countRowY, 5, 1,
        colors.inactiveButton, colors.text,
        colors.buttonPressed, colors.white,
        "+1"
    )).onTouch = function() changeCount(1) end

    self.dialog:addChild(GUI.button(
        countBgX + countBgW + 7, countRowY, 7, 1,
        colors.highlight, colors.black,
        colors.highlightPressed, colors.white,
        "МАКС"
    )).onTouch = function()
        if self.isClosing then return end
        currentBuyCount = maxBuyable
        updateDisplay()
    end

    -- Быстрые кнопки с отступами от краёв
    local quickButtons = { -1000, -100, -64, -10, 10, 64, 100, 1000 }
    local btnW = 6
    local totalQuickW = (#quickButtons * btnW) + (#quickButtons - 1)
    local quickStartX = math.floor((dialogW - totalQuickW) / 2)
    local quickY = countRowY + 2

    for i, value in ipairs(quickButtons) do
        local text = (value > 0 and "+" or "") .. tostring(value)
        local bg = value > 0 and colors.headerPanel or colors.inactiveButton
        local fg = value > 0 and colors.success or colors.secondaryText
        self.dialog:addChild(GUI.button(
            quickStartX + (i - 1) * (btnW + 1),
            quickY,
            btnW, 1,
            bg, fg,
            colors.buttonPressed, colors.white,
            text
        )).onTouch = function()
            changeCount(value)
        end
    end

    -- Нижние кнопки: Отмена | КУПИТЬ
    local buyBtnW = 22
    local cancelBtnW = 14
    local gap = 2
    local bottomStartX = math.floor((dialogW - (buyBtnW + gap + cancelBtnW)) / 2)
    local bottomY = dialogH - 3

    local cancelBtn = self.dialog:addChild(GUI.button(
        bottomStartX, bottomY, cancelBtnW, 1,
        colors.inactiveButton, colors.secondaryText,
        colors.buttonPressed, colors.white,
        "ОТМЕНА"
    ))
    cancelBtn.onTouch = function()
        if self.isClosing then return end
        self:close()
    end

    local buyBtn = self.dialog:addChild(GUI.button(
        bottomStartX + cancelBtnW + gap, bottomY, buyBtnW, 1,
        stock > 0 and colors.activeButton or colors.inactiveButton,
        stock > 0 and colors.white or colors.mutedText,
        colors.activeButtonPressed,
        colors.white,
        stock > 0 and "КУПИТЬ" or "НЕТ В НАЛИЧИИ"
    ))
    buyBtn.onTouch = function()
        if self.isClosing then return end
        if stock <= 0 then
            self:showError("Товар закончился на складе")
            return
        end
        if self.controller then
            local result = self.controller:processBalanceTransaction(self.item, currentBuyCount)
            if result.success then
                self.isClosing = true
                self:close()
                if self.app and self.app.currentScreen and self.app.currentScreen.ui then
                    self.app.currentScreen.ui:drawInterface()
                end
                self:showMessage(result.message, result.color)
                if self.onTransactionComplete then
                    self.onTransactionComplete()
                end
            else
                self:showError(result.message)
            end
        else
            self:showError("Контроллер не инициализирован")
        end
    end

    updateDisplay()
    self.application:draw()
    return self
end

function ShopItemDialog:close()
    if self.backdrop then
        if self.backdrop.parent then
            self.backdrop:remove()
        end
        self.backdrop = nil
    end

    if self.dialog then
        self.isClosing = true
        if self.dialog.children then
            for _, child in pairs(self.dialog.children) do
                if child.onTouch then
                    child.onTouch = nil
                end
            end
            self.dialog:remove()
            self.dialog.children = {}
        end
        self.dialog = nil

        if self.onClose then
            self.onClose()
        else
            self.application:draw(true)
        end
    end
end

function ShopItemDialog:showMessageWithTimer(message, color, timeoutSeconds)
    if not self.application then
        return nil
    end

    local colors = self.config.colors
    local accentColor = color or colors.success
    local messageLength = unicode.len(message)
    local winW = math.max(30, messageLength + 8)
    local winH = 6

    local messageWindow = self.application:addChild(GUI.window(
        math.floor((self.app.screenWidth - winW) / 2),
        math.floor((self.app.screenHeight - winH) / 2),
        winW,
        winH
    ))

    messageWindow:addChild(GUI.panel(1, 1, winW, winH, accentColor))
    messageWindow:addChild(GUI.panel(2, 2, winW - 2, winH - 2, colors.panel))

    messageWindow:addChild(GUI.text(
        math.floor((winW - messageLength) / 2),
        3,
        colors.text,
        message
    ))

    local timeRemaining = timeoutSeconds or 4
    local okButton = messageWindow:addChild(GUI.button(
        math.floor(winW / 2 - 6),
        4,
        12,
        1,
        colors.headerPanel,
        colors.text,
        colors.buttonPressed,
        colors.white,
        "OK (" .. timeRemaining .. ")"
    ))

    local function closePopup()
        if okButton.timer then
            event.cancel(okButton.timer)
            okButton.timer = nil
        end
        if messageWindow and messageWindow.parent then
            messageWindow:remove()
            self.application:draw()
        end
    end

    okButton.onTouch = closePopup

    local function updateTimer()
        timeRemaining = timeRemaining - 1
        if not messageWindow or not messageWindow.parent or not self.application then
            if okButton.timer then
                event.cancel(okButton.timer)
            end
            return false
        end

        okButton.text = "OK (" .. timeRemaining .. ")"
        self.application:draw()

        if timeRemaining <= 0 then
            closePopup()
            return false
        end
        return true
    end

    okButton.timer = event.timer(1, updateTimer, timeRemaining)
    messageWindow.timer = okButton.timer
    messageWindow.onRemove = function()
        if messageWindow and messageWindow.timer then
            event.cancel(messageWindow.timer)
            messageWindow.timer = nil
        end
    end

    self.application:draw()
    return messageWindow
end

function ShopItemDialog:showMessage(message, color)
    return self:showMessageWithTimer(message, color or self.config.colors.success, 4)
end

function ShopItemDialog:showError(message)
    return self:showMessageWithTimer(message, self.config.colors.red, 3)
end

return ShopItemDialog
