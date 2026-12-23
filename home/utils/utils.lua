local component = require("component")
local fs = require("filesystem")

local Utils = {}

function Utils.checkComponents(shop)
    for _, comp in ipairs({"me_interface", "crystal", "database"}) do
        if not component.isAvailable(comp) then
            return false
        end
    end
    return true
end

function Utils.osDateRL(format, timezoneOffset)
    if not fs.get("/").isReadOnly() then
        local time = io.open("/tmp/.time", "w")
        time:write()
        time:close()
        os.sleep(0.01)
        return os.date(format, fs.lastModified("/tmp/.time") / 1002.7 + (timezoneOffset or 0))
    end
    return os.date(format, os.time() + (timezoneOffset or 0))
end

function Utils.tableContains(table, element)
    for _, value in ipairs(table) do
        if value == element then
            return true
        end
    end
    return false
end

return Utils
