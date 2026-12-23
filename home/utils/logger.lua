local component = require("component")
local serialization = require("serialization")
local TimeUtils = require("utils/timeutils")
local fs = require("filesystem")

local Logger = {}
local Logger_mt = { __index = Logger }

local MAX_LOG_ENTRIES = 300

function Logger.new(logPath, modemPort, userBalance, config, fileManager)
    local self = setmetatable({}, Logger_mt)
    self.logPath = logPath or "/home/shop_logs.txt"
    self.modemPort = modemPort or 1012
    self.modem = component.isAvailable("modem") and component.modem or nil
    self.userBalance = userBalance
    self.timeUtils = TimeUtils.new(config)
    self.fileManager = fileManager
    self.cache = nil
    return self
end

function Logger:loadLogs()
    if self.cache ~= nil then
        return self.cache
    end

    local logs = {}
    if fs.exists(self.logPath) then
        local file = io.open(self.logPath, "r")
        if file then
            local content = file:read("*a")
            file:close()
            local success, existingLogs = pcall(serialization.unserialize, content)
            if success and type(existingLogs) == "table" then
                logs = existingLogs
            end
        end
    end

    self.cache = logs
    return self.cache
end

function Logger:logUserOperation(user, itemName, itemCount, priceName, priceCount, opType)
    local currentBalance = self.userBalance and self.userBalance:getBalance(user) or nil
    local logEntry = {
        user = user,
        itemName = itemName,
        itemCount = itemCount,
        priceName = priceName,
        priceCount = priceCount,
        time = self:getFormattedTime(),
        type = opType,
        userBalance = currentBalance
    }

    self:appendLogToFile(logEntry)

    if self.modem then
        pcall(function()
            self.modem.broadcast(self.modemPort, serialization.serialize(logEntry))
        end)
    end

    return logEntry
end

function Logger:appendLogToFile(logEntry)
    if not self.logPath then return end

    -- Исправлено: добавлен тип "sell" (раньше продажи не логировались)
    local t = logEntry.type
    if t ~= "purchase" and t ~= "buy" and t ~= "sale" and t ~= "sell" and t ~= "topup" then
        return
    end

    local logs = self:loadLogs()
    table.insert(logs, logEntry)

    -- Ограничиваем размер истории, чтобы файл не тормозил со временем
    while #logs > MAX_LOG_ENTRIES do
        table.remove(logs, 1)
    end

    local tmpPath = self.logPath .. ".tmp"
    local file = io.open(tmpPath, "w")
    if file then
        file:write(serialization.serialize(logs))
        file:close()
        if fs.exists(self.logPath) then
            fs.remove(self.logPath)
        end
        if not fs.rename(tmpPath, self.logPath) then
            local fallback = io.open(self.logPath, "w")
            if fallback then
                fallback:write(serialization.serialize(logs))
                fallback:close()
            end
            fs.remove(tmpPath)
        end
    end
end

function Logger:getFormattedTime()
    if self.timeUtils then
        return self.timeUtils:formatDateTime()
    else
        local time = io.open("/tmp/.time", "w")
        if time then
            time:write()
            time:close()
        end
        os.sleep(0.01)
        local timezone = 3 * 3600
        return os.date("%d-%b-%Y %H:%M:%S", fs.lastModified("/tmp/.time") / 1000 + timezone)
    end
end

return Logger
