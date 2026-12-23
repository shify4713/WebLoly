local component = require("component")
local GUI = require("GUI")

local Screen = require("screens/Screen")
local LogsController = require("screens/logs/LogsController")
local LogsUI = require("screens/logs/LogsUI")

local LogsScreen = {}
setmetatable(LogsScreen, { __index = Screen })

function LogsScreen.new(shopModel, logger, config)
    local self = setmetatable(Screen.new("logs"), { __index = LogsScreen })
    
    -- Setup MVC components for this screen
    self.model = shopModel
    self.logger = logger
    self.config = config
    
    return self
end

function LogsScreen:setApp(app)
    -- Вызываем метод базового класса
    Screen.setApp(self, app)
    
    -- Получаем конфиг из app если не был передан
    if not self.config and app then
        self.config = app.config
    end
    
    -- Передаем app в модель
    self.model.app = app
end

function LogsScreen:initializeUI()
    if self.app then
        -- Инициализируем контроллер перед созданием UI
        if not self.controller then
            self.controller = LogsController.new(self, self.config, self.logger)
        end

        -- Создаем UI только после инициализации контроллера
        self.ui = LogsUI.new(self)
        self.ui:initialize()
        self.isInitialized = true
    else
        print("Warning: Attempting to initialize UI without app being set")
    end
end

function LogsScreen:show(previousScreen)
    self.previousScreen = previousScreen
    
    -- Если интерфейс не инициализирован, создаем его
    if not self.isInitialized then
        self:initializeUI()
    end

    -- Обновляем UI
    if self.ui then
        self.ui:drawInterface()
    end
    
    -- Показываем экран
    self.app.currentScreen = self
    
    -- Отрисовываем приложение
    self.app:draw()
end

function LogsScreen:onHide()
    -- Cleanup if needed
end

function LogsScreen:onUserChanged(user)
    self.model:setCurrentUser(user)
end

function LogsScreen:goToShop()
    if self.app then
        self.app:navigate("shop")
    end
end

return LogsScreen
