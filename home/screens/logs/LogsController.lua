local fs = require("filesystem")
local serialization = require("serialization")

local LogsController = {}
LogsController.__index = LogsController

function LogsController.new(screen, config, logger)
    local self = setmetatable({}, LogsController)
    self.screen = screen
    self.model = screen.model
    self.config = config
    self.logger = logger
    self.logs = {}
    self.filteredLogs = {}
    self.userFilter = nil
    
    return self
end

function LogsController:loadLogs()
    self.logs = {}
    
    -- Получаем путь к файлу логов из конфигурации
    local logPath = self.config and self.config.logFilePath or "/home/shop_logs.txt"
    
    -- Проверяем, существует ли файл
    if not fs.exists(logPath) then
        print("Файл логов не найден: " .. logPath)
        return false
    end
    
    -- Читаем содержимое файла
    local file, reason = io.open(logPath, "r")
    if not file then
        print("Не удалось открыть файл логов: " .. reason)
        return false
    end
    
    local content = file:read("*a")
    file:close()
    
    if not content or content == "" then
        print("Файл логов пуст")
        return false
    end
    
    -- Пытаемся десериализовать содержимое файла как единый массив логов
    local success, logsArray = pcall(serialization.unserialize, content)
    
    if success and type(logsArray) == "table" then
        -- Новый формат (массив объектов)
        for _, log in ipairs(logsArray) do
            if type(log) == "table" and log.user and log.time and 
               (log.type == "purchase" or log.type == "buy" or 
                log.type == "topup" or log.type == "sale") then
                table.insert(self.logs, log)
            end
        end
    else
        -- Старый формат (каждый лог на отдельной строке)
        file = io.open(logPath, "r")
        if file then
            for line in file:lines() do
                if line and line:gsub("%s", "") ~= "" then
                    local success, log = pcall(serialization.unserialize, line)
                    if success and type(log) == "table" and log.user and log.time then
                        table.insert(self.logs, log)
                    end
                end
            end
            file:close()
        end
    end
    
    -- Проверяем, загружены ли логи
    if #self.logs == 0 then
        print("Не удалось загрузить логи")
        return false
    end
    
    -- Сортируем логи по времени (от новых к старым)
    table.sort(self.logs, function(a, b)
        return (a.time or "") > (b.time or "")
    end)
    
    -- Обновляем отфильтрованные логи
    self:filterLogs()
    
    return true
end

function LogsController:filterLogs()
    self.filteredLogs = {}
    
    for _, log in ipairs(self.logs) do
        -- Если фильтр не установлен или лог соответствует фильтру
        if not self.userFilter or log.user == self.userFilter then
            table.insert(self.filteredLogs, log)
        end
    end
    
    -- Обновляем UI, если он существует
    if self.screen.ui then
        self.screen.ui:updateLogsList()
    end
    
    return self.filteredLogs
end

function LogsController:getFilteredLogs()
    return self.filteredLogs
end

function LogsController:getAllLogs()
    return self.logs
end

function LogsController:setUserFilter(username)
    if username == "all" then
        self.userFilter = nil
    else
        self.userFilter = username
    end
    
    self:filterLogs()
end

function LogsController:getUserFilter()
    return self.userFilter
end

function LogsController:getAllUsers()
    local users = {}
    local uniqueUsers = {}
    
    -- Добавляем опцию "Все пользователи"
    table.insert(users, "Все пользователи")
    uniqueUsers["Все пользователи"] = true
    
    -- Получаем логи напрямую из контроллера
    local logs = self.logs
    
    -- Проходимся по массиву логов и собираем уникальных пользователей
    if logs and type(logs) == "table" then
        for _, log in ipairs(logs) do
            if log and type(log) == "table" and log.user and not uniqueUsers[log.user] then
                uniqueUsers[log.user] = true
                table.insert(users, log.user)
            end
        end
    end
    
    -- Даже если нет логов, всегда возвращаем массив с хотя бы "Все пользователи"
    return users
end

function LogsController:getBalanceChange(log)
    -- На основе типа операции определяем изменение баланса
    if log.type == "purchase" or log.type == "buy" then
        -- Покупка (уменьшение баланса)
        return -log.priceCount
    elseif log.type == "topup" then
        -- Пополнение (увеличение баланса)
        return log.priceCount
    elseif log.type == "sale" then
        -- Продажа (увеличение баланса)
        return log.priceCount
    end
    
    return 0
end

function LogsController:getApp()
    return self.screen and self.screen:getApp()
end

return LogsController
