local component = require("component")
local GUI = require("GUI")

local Screen = require("screens/Screen")
local AdminController = require("screens/admin/AdminController")
local AdminUI = require("screens/admin/AdminUI")

local AdminScreen = {}
setmetatable(AdminScreen, { __index = Screen })

function AdminScreen.new(shopModel)
    local self = setmetatable(Screen.new("admin"), { __index = AdminScreen })
    
    -- Setup MVC components for this screen
    self.model = shopModel
    self.controller = AdminController.new(self)
    
    return self
end

function AdminScreen:setApp(app)
    -- Вызываем метод базового класса
    Screen.setApp(self, app)
    
    -- Передаем app в модель
    self.model.app = app
    -- Создаем UI только когда app уже установлен
    self:initializeUI()
end

function AdminScreen:initializeUI()
    if self.app then
        self.ui = AdminUI.new(self)
        self.ui:initialize()
        self.isInitialized = true
    else
        print("Warning: Attempting to initialize UI without app being set")
    end
end

function AdminScreen:onShow(params)
    if self.ui then
        -- Убеждаемся, что у нас есть базовые категории
        self.model:ensureDefaultCategories()
        self.ui:drawInterface()
        -- Загружаем список товаров при показе экрана
        self.controller:reloadItems()
    else
        print("ERROR: UI not initialized in AdminScreen:onShow")
    end
end

function AdminScreen:onHide()
    -- Cleanup if needed
end

function AdminScreen:onUserChanged(user)
    self.model:setCurrentUser(user)
end

function AdminScreen:goToShop()
    if self.app then
        self.app:navigate("shop")
    end
end

return AdminScreen
