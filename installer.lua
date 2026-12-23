-- LOLY SHOP Installer / Updater (OpenComputers)
-- Запусти в игре, передав базовый raw-адрес твоей папки на GitHub (без завершающего /):
--   /home/installer.lua <URL_папки_на_GitHub>
-- Или впиши адрес прямо в REPO_BASE ниже.
-- Флаги:
--   --force-items  (-f) — перезаписать shopItems.txt, categories.txt, currencies.txt
--   --items-only   (-i) — обновить ТОЛЬКО товары, категории и курс (быстро!)

local internet = require("internet")
local fs = require("filesystem")
local shell = require("shell")

local REPO_BASE = ""
local GITHUB_TOKEN = ""

-- Подхватываем настройки (включая токен для Private репо) из /home/config.lua, если файл уже есть
local cfgOk, localCfg = pcall(function()
    if fs.exists("/home/config.lua") then
        return dofile("/home/config.lua")
    end
    return nil
end)
if cfgOk and type(localCfg) == "table" and type(localCfg.autoSync) == "table" then
    if REPO_BASE == "" and localCfg.autoSync.repoBase and localCfg.autoSync.repoBase ~= "" then
        REPO_BASE = localCfg.autoSync.repoBase
    end
    if GITHUB_TOKEN == "" and localCfg.autoSync.githubToken and localCfg.autoSync.githubToken ~= "" then
        GITHUB_TOKEN = localCfg.autoSync.githubToken
    end
end

local args, options = shell.parse(...)
local forceItems = options["force-items"] or options["f"] or false
local itemsOnly = options["items-only"] or options["i"] or false
if itemsOnly then forceItems = true end
if options["token"] and type(options["token"]) == "string" and options["token"] ~= "" then
    GITHUB_TOKEN = options["token"]
end

if args[1] and args[1] ~= "" then
    REPO_BASE = args[1]
end

if REPO_BASE == "" then
    print("Укажи базовый URL папки на GitHub:")
    print("  /home/installer.lua <URL_папки>")
    print("Или заполни autoSync.repoBase в /home/config.lua")
    return
end

-- Убираем завершающий слэш, если есть
REPO_BASE = REPO_BASE:gsub("/+$", "")

-- Обязательные файлы (обновляются всегда)
local files = {
    -- Core
    "home/main.lua",
    "home/config.lua",
    "home/app/App.lua",

    -- Models
    "home/models/Inventory.lua",
    "home/models/ShopModel.lua",
    "home/models/UserBalance.lua",

    -- Screens
    "home/screens/Screen.lua",
    "home/screens/admin/AdminController.lua",
    "home/screens/admin/AdminScreen.lua",
    "home/screens/admin/AdminUI.lua",
    "home/screens/logs/LogsController.lua",
    "home/screens/logs/LogsScreen.lua",
    "home/screens/logs/LogsUI.lua",
    "home/screens/setup/SetupController.lua",
    "home/screens/setup/SetupScreen.lua",
    "home/screens/setup/SetupUI.lua",
    "home/screens/shop/ShopController.lua",
    "home/screens/shop/ShopItemDialog.lua",
    "home/screens/shop/ShopScreen.lua",
    "home/screens/shop/ShopUI.lua",

    -- Utils
    "home/utils/auto_sync.lua",
    "home/utils/file_manager.lua",
    "home/utils/logger.lua",
    "home/utils/timeutils.lua",
    "home/utils/utils.lua",

    -- GUI Libs
    "lib/GUI.lua",
    "lib/advancedLua.lua",
    "lib/color.lua",
    "lib/doubleBuffering.lua",
    "lib/image.lua",
    "lib/FormatModules/OCIF.lua",
}

-- Файлы данных (ставятся только если их ещё нет, либо с --force-items / --items-only)
local dataFiles = {
    "home/categories.txt",
    "home/shopItems.txt",
    "home/currencies.txt",
}

local function downloadFile(relPath)
    local dest = "/" .. relPath
    local dir = fs.path(dest)
    if not fs.exists(dir) then
        fs.makeDirectory(dir)
    end

    local url = REPO_BASE .. "/" .. relPath
    local headers = nil
    if GITHUB_TOKEN and GITHUB_TOKEN ~= "" then
        headers = {
            ["Authorization"] = "Bearer " .. GITHUB_TOKEN,
            ["User-Agent"] = "LOLY-SHOP-OpenComputers"
        }
    end
    local ok, handle = pcall(internet.request, url, nil, headers)
    if not ok or not handle then
        return false, "нет ответа"
    end

    local chunks = {}
    local readOk, err = pcall(function()
        for chunk in handle do
            table.insert(chunks, chunk)
        end
    end)

    if not readOk or #chunks == 0 then
        return false, tostring(err or "пустой ответ")
    end

    local content = table.concat(chunks)
    -- Убираем UTF-8 BOM, иначе OpenComputers падает с unexpected symbol near char(239)
    content = content:gsub("^\239\187\191", "")

    local f, ferr = io.open(dest, "wb")
    if not f then
        return false, tostring(ferr)
    end
    f:write(content)
    f:close()
    return true
end

print("=== LOLY SHOP Installer ===")
print("Источник: " .. REPO_BASE)
print("")

local okCount, errCount, skipCount = 0, 0, 0

if not itemsOnly then
    for _, rel in ipairs(files) do
        io.write("  " .. rel .. " ... ")
        local ok, err = downloadFile(rel)
        if ok then
            print("[OK]")
            okCount = okCount + 1
        else
            print("[ERR] " .. tostring(err))
            errCount = errCount + 1
        end
    end
end

for _, rel in ipairs(dataFiles) do
    local dest = "/" .. rel
    if fs.exists(dest) and not forceItems then
        print("  " .. rel .. " ... [SKIP] (уже существует)")
        skipCount = skipCount + 1
    else
        io.write("  " .. rel .. " ... ")
        local ok, err = downloadFile(rel)
        if ok then
            print("[OK]")
            okCount = okCount + 1
        else
            print("[ERR] " .. tostring(err))
            errCount = errCount + 1
        end
    end
end

print("")
print(string.format("Готово! Скачано: %d | Пропущено: %d | Ошибок: %d", okCount, skipCount, errCount))
if errCount == 0 then
    print("Запуск: /home/main.lua")
else
    print("Проверь URL и наличие internet card.")
end
