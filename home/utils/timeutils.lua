local fs = require("filesystem")
local component = require("component")

local TimeUtils = {}
local TimeUtils_mt = { __index = TimeUtils }

-- Значения по умолчанию
local DEFAULT_TIMEZONE = 3 -- Московское время (UTC+3)

function TimeUtils.new(config)
    local self = setmetatable({}, TimeUtils_mt)
    self.timezone = config and config.timezone or DEFAULT_TIMEZONE
    self.timezoneSeconds = self.timezone * 3600
    return self
end

-- Получение текущего времени через lastModified временного файла
function TimeUtils:getCurrentTime()
    local file = io.open("/tmp/.time", "w")
    file:write("")
    file:close()
    
    -- Получаем timestamp из lastModified и применяем часовой пояс
    local timestamp = fs.lastModified("/tmp/.time") / 1000 + self.timezoneSeconds
    return timestamp
end

-- Форматирование времени в строку с датой и временем
function TimeUtils:formatDateTime(timestamp)
    local timestamp = timestamp or self:getCurrentTime()
    return os.date("%d-%b-%Y %H:%M:%S", timestamp)
end

-- Форматирование только времени
function TimeUtils:formatTime(timestamp)
    local timestamp = timestamp or self:getCurrentTime()
    return os.date("%H:%M:%S", timestamp)
end

-- Форматирование только даты
function TimeUtils:formatDate(timestamp)
    local timestamp = timestamp or self:getCurrentTime()
    return os.date("%d-%b-%Y", timestamp)
end

return TimeUtils
