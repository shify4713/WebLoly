-- LOLY SHOP configuration file

local Config = {
    -- File paths
    configFilePath = "/home/ConfigFileInterfaces.txt",
    shopItemsPath = "/home/shopItems.txt",
    categoriesPath = "/home/categories.txt",
    currenciesPath = "/home/currencies.txt",
    logFilePath = "/home/shop_logs.txt",
    balanceFilePath = "/home/user_balances.dat",

    -- Network settings
    modemPort = 1012,

    -- Time settings
    timezone = 3, -- UTC+3 (Moscow Time)
    autoLogoutTime = 35, -- seconds for auto-logout

    -- Admin settings
    admins = {
        "LiwMorgan"
    },

    -- Фоновое автообновление товаров, категорий и курса с GitHub (без перезагрузки)
    autoSync = {
        enabled = true,
        interval = 60,     -- проверка каждые 60 секунд
        repoBase = "https://raw.githubusercontent.com/shify4713/lua/main/loly_shop_recovered",     -- впиши raw-адрес папки с репозитория
        githubToken = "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",  -- если репо Private: вставь read-only Fine-grained PAT (Contents: Read)
    },

    -- Currency settings for balance top-up
    currencies = {
        {
            id = "mcs_addons:tile.thorium_block",
            dmg = 0,
            displayName = "Блок тория",
            price = 2.7
        },
        {
            id = "dwcity:Thorium_ingot",
            dmg = 0,
            displayName = "Ториевый слиток",
            price = 0.3
        },
        {
            id = "dwcity:Thorium_ore",
            dmg = 0,
            displayName = "Ториевая руда",
            price = 0.6
        },
        {
            id = "mcs_addons:tile.thorium_imp_block",
            dmg = 0,
            displayName = "Обедн. блок тория",
            price = 2.7
        },
        {
            id = "mcs_addons:tile.thorium_reb_block",
            dmg = 0,
            displayName = "Обогащ. блок тория",
            price = 3.6
        },
        {
            id = "customnpcs:npcMoney",
            dmg = 0,
            displayName = "Деньги",
            price = 1
        }
    },

    -- UI constants
    constants = {
        screenOffset = 2,
        buttonHeight = 1,
        buttonWidth = 20,
        categoryButtonWidth = 15,
        categoryButtonGap = 1
    },

    -- UI color scheme: Obsidian + Emerald + Cyan + Gold
    colors = {
        background = 0x10141C,          -- Глубокий обсидиановый фон
        panel = 0x171D28,               -- Боковая панель и карточки
        headerPanel = 0x1E2634,         -- Шапки, заголовки таблиц
        rowAlt = 0x141A24,              -- Чередующиеся строки списка
        activeButton = 0x00A87E,        -- Изумрудный акцент (активная кнопка)
        activeButtonPressed = 0x008765, -- Нажатая изумрудная кнопка
        inactiveButton = 0x222B3B,      -- Приглушённый сланец
        border = 0x2B364A,              -- Тонкие разделители
        text = 0xF1F5F9,                -- Чистый светлый текст
        secondaryText = 0x94A3B8,       -- Вторичный серо-голубой текст
        mutedText = 0x526074,           -- Нет в наличии / неактивный
        accent = 0xFBBF24,              -- Тёплое золото (баланс, цены)
        success = 0x10B981,             -- Изумруд (успех, в наличии)
        highlight = 0x38BDF8,           -- Неоново-голубой (подсветка, вход)
        highlightPressed = 0x0284C7,    -- Нажатая голубая
        buttonPressed = 0x334155,       -- Нажатая обычная кнопка
        warning = 0xF59E0B,             -- Янтарный (пополнение)
        warningPressed = 0xD97706,      -- Нажатый янтарный
        danger = 0xEF4444,              -- Красный (ошибка, выход)
        white = 0xFFFFFF,
        black = 0x0F172A,
        red = 0xF87171,

        -- Обязательные для диалога и экранов цвета
        mainColor = 0x00A87E,
        mainColorPressed = 0x008765,
        mainColorLight = 0x38BDF8
    },

    -- UI text and messages
    language = {
        title = "◆ LOLY SHOP",
        sorry_not_enough_price_mask = "Извините, вы достали из сундука %d %s. Положите обратно",
        chosen_interface_mask = "Выбранный адрес: %s",
        chosen_crystal_mask = "Выбранный адрес: %s",
        price_item_mask = "Цена: %s - %d шт",
        buy_item_mask = "Купить %s - %d шт",
        sell_item_mask = "Продать %s - %d шт",
        me_present_mask = "В наличии: %d шт",
        not_enough_me = "Извините, данного количества нет в наличии",
        not_enough_price_mask = "Недостаточно %s для оплаты. Нужно %d, в сундуке %d",
        thank_buying = "Благодарим за покупку!",
        thank_selling = "Благодарим за продажу!",
        search_placeholder = "Поиск предметов...",
        no_items_found = "Предметы не найдены",
        file_error = "Ошибка чтения файла предметов",
        all_categories = "Все",
        component_missing = "Компонент %s недоступен",
        file_write_error = "Ошибка записи файла: %s",
        file_read_error = "Ошибка чтения файла: %s"
    }
}

return Config
