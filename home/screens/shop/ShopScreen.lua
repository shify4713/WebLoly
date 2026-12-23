local component = require("component")
local GUI = require("GUI")

local Screen = require("screens/Screen")
local ShopController = require("screens/shop/ShopController")
local ShopUI = require("screens/shop/ShopUI")

local ShopScreen = {}
setmetatable(ShopScreen, { __index = Screen })

function ShopScreen.new(model, inventory, userBalance)
    local self = setmetatable(Screen.new("shop"), { __index = ShopScreen })
    
    -- Setup MVC components for this screen
    self.model = model
    self.inventory = inventory
    self.userBalance = userBalance
    
    return self
end

function ShopScreen:setApp(app)
    -- Вызываем родительский метод, который вызовет initializeUI
    Screen.setApp(self, app)
end

function ShopScreen:initializeUI()
    if self.app then
        -- Now that we have app reference, initialize controller with all dependencies
        self.controller = ShopController.new(
            self.model, 
            self.app.fileManager, 
            self.app.logger, 
            self.inventory, 
            self.app.config, 
            self.app.utils,
            self.userBalance
        )
        
        -- Create UI after app and controller are set
        self.ui = ShopUI.new(self)
        self.ui:initialize()
        self.isInitialized = true
    end
end

function ShopScreen:onShow(params)
    -- Initialize the inventory and load items first
    if self.controller then
        self.controller:initialize()
    end

    -- Then draw shop interface
    if self.ui then
        self.ui:drawInterface()
        
        -- Убедимся, что список товаров обновлен
        self.ui:refreshItems()
    end
end

function ShopScreen:onHide()
    -- Cleanup if needed
end

function ShopScreen:onUserChanged(user)
    if self.model then
        -- Проверяем, авторизован ли текущий пользователь
        if self.model:isUserLoggedIn() then
            -- Если авторизованный пользователь использует экран, обновляем таймер
            if user == self.model.currentUser then
                self.model:updateLoginTimer()
            end
            -- Если другой пользователь, игнорируем его взаимодействие
        end
    end
end

function ShopScreen:onLogout()
    -- Обновляем UI при выходе пользователя из системы
    if self.ui then
        -- Сбрасываем состояние экрана в начальное
        if self.controller then
            -- Сбрасываем категорию и строку поиска
            self.controller:setCategory("all")
            self.controller:setSearchTerm("")
        end
        
        -- Полная перерисовка интерфейса
        self.ui:drawInterface()
        -- Показываем заголовок списка даже при отсутствии товаров
        self.ui:refreshItems()
    end
end

function ShopScreen:refreshItems()
    -- Refresh item list
    if self.ui and self.ui.refreshItems then
        self.ui:refreshItems()
    end
end

return ShopScreen
