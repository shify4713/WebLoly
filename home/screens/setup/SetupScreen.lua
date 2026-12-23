local component = require("component")
local GUI = require("GUI")

local Screen = require("screens/Screen")
local SetupController = require("screens/setup/SetupController")
local SetupUI = require("screens/setup/SetupUI")

local SetupScreen = {}
setmetatable(SetupScreen, { __index = Screen })

function SetupScreen.new(model)
    local self = setmetatable(Screen.new("setup"), { __index = SetupScreen })
    
    -- Setup MVC components for this screen
    self.model = model
    self.controller = SetupController.new(self)
    
    return self
end

function SetupScreen:setApp(app)
    -- Вызываем метод базового класса
    Screen.setApp(self, app)
    
    -- Создаем UI только когда app уже установлен
    self:initializeUI()
end

function SetupScreen:initializeUI()
    if self.app then
        -- Создаем UI только когда app уже установлен
        self.ui = SetupUI.new(self)
        self.ui:initialize()
        self.isInitialized = true
    else
        -- Log error but don't crash
        print("Warning: Attempting to initialize UI without app being set")
    end
end

function SetupScreen:onShow(params)
    -- Draw setup interface
    if self.ui then
        self.ui:drawInterface()
    else
        print("ERROR: UI not initialized in SetupScreen:onShow")
    end
end

function SetupScreen:onHide()
    -- Cleanup if needed
end

function SetupScreen:onUserChanged(user)
    self.model:setCurrentUser(user)
end

function SetupScreen:onSetupComplete(interfaceAddress, crystalAddress)
    -- When setup is complete, save the config and move to shop screen
    local result = self.controller:setupInterfaces(interfaceAddress, crystalAddress)
    
    if result.success then
        -- Navigate to shop screen
        self.app:navigate("shop")
    else
        -- Show error
        if self.ui then
            self.ui:showError(result.message)
        end
    end
end

function SetupScreen:tryAutoSetup()
    -- Try to load saved configuration
    if self.controller:loadInterfaces() then
        -- If successful, navigate to shop
        if self.app then
            self.app:navigate("shop")
            return true
        end
    end
    return false
end

return SetupScreen
