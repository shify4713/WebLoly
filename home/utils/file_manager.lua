local fs = require("filesystem")
local serialization = require("serialization")
local io = io

local FileManager = {}
FileManager.__index = FileManager

function FileManager.new(config)
    local self = setmetatable({}, FileManager)
    self.config = config
    return self
end

function FileManager:readFile(path)
    if not fs.exists(path) then
        return nil
    end
    local file = io.open(path, "r")
    if not file then
        return nil
    end
    local content = file:read("*a")
    file:close()
    local success, result = pcall(serialization.unserialize, content)
    if not success then
        return nil
    end
    return result
end

-- Атомарная запись через временный файл, чтобы рестарт сервера не обрезал балансы
function FileManager:writeFile(path, data)
    local serialized = serialization.serialize(data)
    if not serialized then
        return false
    end

    local tmpPath = path .. ".tmp"
    local file = io.open(tmpPath, "w")
    if file then
        local ok = file:write(serialized)
        file:close()
        if ok then
            if fs.exists(path) then
                fs.remove(path)
            end
            if fs.rename(tmpPath, path) then
                return true
            end
        end
        fs.remove(tmpPath)
    end

    -- Fallback: прямая запись
    local fallback = io.open(path, "w")
    if not fallback then
        return false
    end
    local ok = fallback:write(serialized)
    fallback:close()
    return ok ~= nil
end

return FileManager
