local UserBalance = {}
UserBalance.__index = UserBalance

local event = require("event")

local function roundMoney(value)
    local num = tonumber(value) or 0
    return math.floor(num * 100 + 0.5) / 100
end

function UserBalance.new(fileManager)
    local self = setmetatable({}, UserBalance)
    self.fileManager = fileManager
    self.balanceFile = fileManager.config.balanceFilePath
    self.cache = nil
    return self
end

function UserBalance:loadBalances()
    if self.cache == nil then
        local data = self.fileManager:readFile(self.balanceFile)
        self.cache = (type(data) == "table") and data or {}
    end
    return self.cache
end

function UserBalance:reload()
    self.cache = nil
    return self:loadBalances()
end

function UserBalance:getBalance(username)
    if not username or username == "" then
        return 0
    end

    local balances = self:loadBalances()
    return roundMoney(balances[username] or 0)
end

function UserBalance:updateBalance(username, amount)
    if not username or username == "" then
        return nil
    end

    amount = tonumber(amount) or 0
    local balances = self:loadBalances()

    local current = roundMoney(balances[username] or 0)
    local newBalance = roundMoney(current + amount)

    if newBalance < 0 then
        return nil
    end

    balances[username] = newBalance

    if self.fileManager:writeFile(self.balanceFile, balances) then
        event.push("balance_changed", username, newBalance)
        return newBalance
    else
        -- Откатываем кеш при ошибке записи
        balances[username] = current
        return nil
    end
end

function UserBalance:hasSufficientFunds(username, amount)
    amount = tonumber(amount) or 0
    return self:getBalance(username) >= roundMoney(amount)
end

function UserBalance:getTopUsers(limit)
    limit = limit or 3
    local balances = self:loadBalances()

    local users = {}
    for username, balance in pairs(balances) do
        table.insert(users, {
            username = username,
            balance = roundMoney(balance)
        })
    end

    table.sort(users, function(a, b)
        return a.balance > b.balance
    end)

    local result = {}
    for i = 1, math.min(limit, #users) do
        table.insert(result, users[i])
    end

    return result
end

return UserBalance
