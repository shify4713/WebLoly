local GUI = require("GUI")
local component = require("component")

local SetupUI = {}

function SetupUI.new(screen)
    local self = setmetatable({}, { __index = SetupUI })
    
    self.screen = screen
    self.controller = screen and screen.controller
    self.app = nil
    self.application = nil
    self.config = nil
    
    return self
end

function SetupUI:initialize()
    -- Initialize UI state
    self.selectedInterfaceAddress = nil
    self.selectedCrystalAddress = nil
    self.interfaceText = nil
    self.crystalText = nil
    
    -- Обновление ссылок, когда app уже должен быть установлен
    if self.screen then
        self.app = self.screen.app
        if not self.app then
            error("App is not set in screen when initializing SetupUI")
        end
        self.application = self.app.application
        self.config = self.app.config
    else
        error("Screen is not set when initializing SetupUI")
    end
end

function SetupUI:drawInterface()
    -- Get application from app
    if not self.app then
        if not self.screen then
            error("Screen is not set when drawing interface")
            return
        end
        
        self.app = self.screen.app
        if not self.app then
            error("App is not set in screen when drawing interface")
            return
        end
        
        self.application = self.app.application
        self.config = self.app.config
    end
    
    local app = self.app
    local application = self.application
    local colors = self.config.colors
    local constants = self.config.constants
    local language = self.config.language
    
    -- Variables
    local positionY = 2
    local positionX = constants.screenOffset
    
    -- Background panel
    application:addChild(GUI.panel(1, 1, app.screenWidth, app.screenHeight, colors.background))
    
    -- Title
    application:addChild(GUI.text(positionX, positionY, colors.text, "Доступные интерфейсы (под сундуком):"))
    positionY = positionY + 2
    
    -- Interface selection text
    local choosenInterfaceText = application:addChild(GUI.text(positionX, positionY, colors.text, ""))
    choosenInterfaceText.hidden = true
    positionY = positionY + 1
    
    -- List available interfaces
    local interfacesAvailable = component.list("me_interface")
    if not next(interfacesAvailable) then
        self:showError("Нет доступных ME интерфейсов")
        return
    end
    
    -- Create buttons for each interface
    for address, _ in pairs(interfacesAvailable) do
        local button = application:addChild(GUI.button(
            positionX,
            positionY,
            constants.buttonWidth,
            constants.buttonHeight,
            colors.activeButton,
            colors.text,
            colors.buttonPressed,
            colors.text,
            address
        ))
        
        button.onTouch = function()
            self.selectedInterfaceAddress = address
            choosenInterfaceText.text = string.format(language.chosen_interface_mask, address)
            choosenInterfaceText.hidden = false
            app:draw()
        end
        
        positionY = positionY + constants.buttonHeight + 1
    end
    
    -- Crystal selection
    positionY = positionY + 2
    application:addChild(GUI.text(positionX, positionY, colors.text, "Доступные сундуки (crystal):"))
    positionY = positionY + 2
    
    local choosenCrystalText = application:addChild(GUI.text(positionX, positionY, colors.text, ""))
    choosenCrystalText.hidden = true
    positionY = positionY + 1
    
    -- List available crystals
    local crystals = component.list("crystal")
    if not next(crystals) then
        self:showError("Нет доступных сундуков Crystal")
        return
    end
    
    -- Create buttons for each crystal
    for address, _ in pairs(crystals) do
        local button = application:addChild(GUI.button(
            positionX,
            positionY,
            constants.buttonWidth,
            constants.buttonHeight,
            colors.activeButton,
            colors.text,
            colors.buttonPressed,
            colors.text,
            address
        ))
        
        button.onTouch = function()
            self.selectedCrystalAddress = address
            choosenCrystalText.text = string.format(language.chosen_crystal_mask, address)
            choosenCrystalText.hidden = false
            app:draw()
        end
        
        positionY = positionY + constants.buttonHeight + 1
    end
    
    -- Apply button
    positionY = positionY + 2
    local applyButton = application:addChild(GUI.button(
        positionX,
        positionY,
        constants.buttonWidth,
        constants.buttonHeight,
        colors.highlight,
        colors.text,
        colors.highlightPressed,
        colors.text,
        "Принять"
    ))
    
    applyButton.onTouch = function()
        if self.selectedInterfaceAddress and self.selectedCrystalAddress then
            self.screen:onSetupComplete(self.selectedInterfaceAddress, self.selectedCrystalAddress)
        else
            self:showError("Выберите интерфейс и сундук")
        end
    end
    
    -- Try to load existing config
    local fileManager = app.fileManager
    local configData = fileManager:readFile(self.config.configFilePath)
    
    if configData then
        for _, value in pairs(configData) do
            if value.name == "me_interface" then
                self.selectedInterfaceAddress = value.address
                choosenInterfaceText.text = string.format(language.chosen_interface_mask, self.selectedInterfaceAddress)
                choosenInterfaceText.hidden = false
            elseif value.name == "crystal" then
                self.selectedCrystalAddress = value.address
                choosenCrystalText.text = string.format(language.chosen_crystal_mask, self.selectedCrystalAddress)
                choosenCrystalText.hidden = false
            end
        end
    end
    
    app:draw()
end

function SetupUI:showError(message)
    local app = self.app
    local errorY = app.screenHeight - 5
    
    app.application:addChild(GUI.text(
        self.config.constants.screenOffset,
        errorY,
        self.config.colors.red,
        message
    ))
    
    app:draw()
end

return SetupUI
