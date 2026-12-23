local component = require("component")

local SetupController = {}

function SetupController.new(screen)
    local self = setmetatable({}, { __index = SetupController })
    
    self.screen = screen
    self.model = screen.model
    
    return self
end

function SetupController:getAvailableInterfaces()
    local interfaces = {}
    for address in pairs(component.list("me_interface")) do
        table.insert(interfaces, address)
    end
    return interfaces
end

function SetupController:getAvailableCrystals()
    local crystals = {}
    for address in pairs(component.list("crystal")) do
        table.insert(crystals, address)
    end
    return crystals
end

function SetupController:setupInterfaces(interfaceAddress, crystalAddress)
    -- Set the interfaces in the model
    if interfaceAddress then
        self.model:setInterface(component.proxy(interfaceAddress))
    end
    
    if crystalAddress then
        self.model:setCrystal(component.proxy(crystalAddress))
    end
    
    -- Set up database
    self.model:setDatabase(component.database)
    
    -- Validate setup
    if not self.model.interface then
        return { success = false, message = "ME интерфейс недоступен" }
    end
    
    if not self.model.crystal then
        return { success = false, message = "Сундук Crystal недоступен" }
    end
    
    if not self.model.db then
        return { success = false, message = "База данных недоступна" }
    end
    
    -- Get file manager and config from app
    local fileManager = self.screen.app.fileManager
    local config = self.screen.app.config
    
    -- Save configuration
    local success = fileManager:writeFile(config.configFilePath, {
        { name = "me_interface", address = interfaceAddress },
        { name = "crystal", address = crystalAddress }
    })
    
    if not success then
        return { success = false, message = "Ошибка записи конфигурации" }
    end
    
    return { success = true }
end

function SetupController:loadInterfaces()
    -- Get file manager and config from app
    local fileManager = self.screen.app.fileManager
    local config = self.screen.app.config
    
    local configData = fileManager:readFile(config.configFilePath)
    
    if not configData then
        return false
    end
    
    local interfaceAddress, crystalAddress
    
    for _, value in pairs(configData) do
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

return SetupController
