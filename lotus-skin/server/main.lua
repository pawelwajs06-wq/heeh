-- =====================================================================
-- lotusrp_skin / server/main.lua
-- Guide-compliant: qbx_core + ox_lib + oxmysql
-- =====================================================================

--- §2: Every handler validates source first
local function getPlayer(src)
    local p = exports.qbx_core:GetPlayer(src)
    if not p then
        lib.logger(src, 'lotusrp_skin_invalid_source', 'GetPlayer returned nil')
    end
    return p
end

-- =====================================================================
-- §4.5: Cooldown helper
-- =====================================================================
local cooldowns = {}

local function checkCooldown(src, key, ms)
    local now = GetGameTimer()
    local k   = src .. ':' .. key
    if cooldowns[k] and now - cooldowns[k] < ms then return false end
    cooldowns[k] = now
    return true
end

AddEventHandler('playerDropped', function()
    local src = source
    for k in pairs(cooldowns) do
        if k:sub(1, #tostring(src) + 1) == tostring(src) .. ':' then
            cooldowns[k] = nil
        end
    end
end)

-- =====================================================================
-- DB column bootstrap (idempotent on start)
-- §7.6: portable migration — works on standard MySQL too (no IF NOT EXISTS
-- on ADD COLUMN in MySQL 5.7/8.0). Hardcoded constants — no SQL injection.
-- =====================================================================
local function tableExists(tbl)
    local n = MySQL.scalar.await([[
        SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES
         WHERE table_schema = DATABASE()
           AND table_name   = ?
    ]], { tbl })
    return (tonumber(n) or 0) > 0
end

local function ensureColumn(tbl, col, definition)
    -- Defensive: if the parent table doesn't exist yet, skip silently.
    -- (e.g. fresh DB without `wardrobe` — created later by ensureTable below.)
    if not tableExists(tbl) then
        print(('[lotus-skin] migration: skipped %s.%s (table missing)'):format(tbl, col))
        return
    end
    local exists = MySQL.scalar.await([[
        SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
         WHERE table_schema = DATABASE()
           AND table_name   = ?
           AND column_name  = ?
    ]], { tbl, col })
    if (tonumber(exists) or 0) == 0 then
        MySQL.query.await(('ALTER TABLE `%s` ADD COLUMN %s'):format(tbl, definition))
        print(('[lotusrp_skin] migration: added %s.%s'):format(tbl, col))
    end
end

local function ensureIndex(tbl, indexName, columns)
    local exists = MySQL.scalar.await([[
        SELECT COUNT(*) FROM INFORMATION_SCHEMA.STATISTICS
         WHERE table_schema = DATABASE()
           AND table_name   = ?
           AND index_name   = ?
    ]], { tbl, indexName })
    if (tonumber(exists) or 0) == 0 then
        MySQL.query.await(('CREATE INDEX `%s` ON `%s` (%s)'):format(indexName, tbl, columns))
        print(('[lotusrp_skin] migration: added index %s.%s'):format(tbl, indexName))
    end
end

AddEventHandler('onResourceStart', function(res)
    if res ~= cache.resource then return end
    print('[lotus-skin] resource starting — running migrations…')

    -- Wardrobe table is owned by lotus-skin. Create with full schema if missing
    -- so the ensureColumn calls below have something to ALTER. Idempotent.
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `wardrobe` (
            `id`         INT UNSIGNED NOT NULL AUTO_INCREMENT,
            `citizenid`  VARCHAR(50)  NULL,
            `label`      VARCHAR(64)  NOT NULL,
            `skin`       LONGTEXT     NOT NULL,
            PRIMARY KEY (`id`),
            KEY `idx_wardrobe_citizenid` (`citizenid`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ]])

    ensureColumn('wardrobe', 'citizenid',   '`citizenid`   VARCHAR(50) NULL')
    ensureColumn('players',  'tattoos',     '`tattoos`     LONGTEXT NULL')
    -- Path selection (crime / civilian / faction) — dedicated indexed column
    -- so downstream resources can query "WHERE role = 'crime'" efficiently
    -- instead of JSON_EXTRACT on metadata.
    ensureColumn('players',  'role',        "`role`        VARCHAR(16) NULL DEFAULT NULL")
    ensureColumn('players',  'role_set_at', '`role_set_at` INT UNSIGNED NULL DEFAULT NULL')
    ensureColumn('players',  'role_locked', '`role_locked` TINYINT(1) NOT NULL DEFAULT 0')
    ensureColumn('players',  'skin_finalized_at',
        '`skin_finalized_at` INT UNSIGNED NULL DEFAULT NULL')
    ensureIndex ('players',  'idx_players_role', '`role`')

    print('[lotusrp_skin] DB columns verified')
end)

-- =====================================================================
-- Skin save
-- §2 Rule 0: price/weights derived server-side, never trusted from client
-- =====================================================================
RegisterNetEvent('lotusrp:server:skinSaved', function(skin)
    local src = source
    if not checkCooldown(src, 'skinSave', 1000) then return end

    local player = getPlayer(src)
    if not player then return end

    -- §8.5: basic skin type validation
    if type(skin) ~= 'table' then
        lib.logger(src, 'lotusrp_skin_invalid_skin', 'skin is not a table')
        return
    end

    local cid = player.PlayerData.citizenid

    local exists = MySQL.scalar.await(
        'SELECT id FROM playerskins WHERE citizenid = ? AND active = 1',
        { cid }
    )

    if exists then
        MySQL.update.await(
            'UPDATE playerskins SET skin = ? WHERE citizenid = ? AND active = 1',
            { json.encode(skin), cid }
        )
    else
        MySQL.insert.await(
            'INSERT INTO playerskins (citizenid, skin, active) VALUES (?, ?, 1)',
            { cid, json.encode(skin) }
        )
    end

    -- Backpack weight — derived from server-side Config, not client value
    local backpackId = tonumber(skin.bags_1)
    local modifier   = backpackId and Config.BackpackWeight[backpackId]
    if modifier then
        local base = 120000
        exports.ox_inventory:SetMaxWeight(src, base + modifier * 1000)
    end

    lib.logger(src, 'lotusrp_skin_saved', 'skin saved', 'cid:' .. cid)
end)

-- =====================================================================
-- Wardrobe — §3.2: lib.callback for request/response
-- =====================================================================
lib.callback.register('lotusrp:server:getWardrobe', function(src)
    local player = getPlayer(src)
    if not player then return {} end

    return MySQL.query.await(
        'SELECT id, label, skin FROM wardrobe WHERE citizenid = ? ORDER BY id DESC',
        { player.PlayerData.citizenid }
    ) or {}
end)

RegisterNetEvent('lotusrp:server:saveOutfit', function(label, skin)
    local src = source
    if not checkCooldown(src, 'saveOutfit', 500) then return end

    local player = getPlayer(src)
    if not player then return end

    -- §2: validate inputs
    if type(label) ~= 'string' or #label < 2 or #label > 32 then return end
    if type(skin)  ~= 'table' then return end

    MySQL.insert.await(
        'INSERT INTO wardrobe (citizenid, label, skin) VALUES (?, ?, ?)',
        { player.PlayerData.citizenid, label, json.encode(skin) }
    )

    TriggerClientEvent('ox_lib:notify', src, {
        type        = 'success',
        description = locale('identity.outfit_saved', label),
    })
    lib.logger(src, 'lotusrp_skin_outfit_saved', label, 'cid:' .. player.PlayerData.citizenid)
end)

RegisterNetEvent('lotusrp:server:deleteOutfit', function(id)
    local src = source
    if not checkCooldown(src, 'deleteOutfit', 500) then return end

    local player = getPlayer(src)
    if not player then return end

    id = tonumber(id)
    if not id or id < 1 then return end

    -- §2: confirm outfit belongs to this player
    local owned = MySQL.scalar.await(
        'SELECT id FROM wardrobe WHERE id = ? AND citizenid = ?',
        { id, player.PlayerData.citizenid }
    )
    if not owned then
        lib.logger(src, 'lotusrp_skin_outfit_tamper', 'tried to delete foreign outfit', 'id:' .. id)
        return
    end

    MySQL.update.await('DELETE FROM wardrobe WHERE id = ?', { id })

    TriggerClientEvent('ox_lib:notify', src, {
        type        = 'success',
        description = locale('identity.outfit_deleted'),
    })
end)

-- =====================================================================
-- Tattoos
-- =====================================================================
RegisterNetEvent('lotusrp:server:tattoosSaved', function(tattoos)
    local src = source
    if not checkCooldown(src, 'tattooSave', 2000) then return end

    local player = getPlayer(src)
    if not player then return end

    if type(tattoos) ~= 'table' then return end

    MySQL.update.await(
        'UPDATE players SET tattoos = ? WHERE citizenid = ?',
        { json.encode(tattoos), player.PlayerData.citizenid }
    )
end)

-- =====================================================================
-- Identity creation — §2: server validates & writes, client only sends intent
-- =====================================================================
lib.callback.register('lotusrp:server:saveIdentity', function(src, firstname, lastname, dob, gender, height, weight)
    if not checkCooldown(src, 'saveIdentity', 2000) then return false end

    local player = getPlayer(src)
    if not player then return false end

    -- §2: full validation server-side
    if type(firstname) ~= 'string' or #firstname < 2 or #firstname > 32 then return false end
    if type(lastname)  ~= 'string' or #lastname  < 2 or #lastname  > 32 then return false end
    if type(dob)       ~= 'string' or not dob:match('^%d%d/%d%d/%d%d%d%d$') then return false end

    gender = (gender == 1) and 1 or 0
    height = math.max(150, math.min(220, math.floor(tonumber(height) or 175)))
    weight = math.max(40,  math.min(150, math.floor(tonumber(weight) or 70)))

    local charinfo         = player.PlayerData.charinfo or {}
    charinfo.firstname     = firstname
    charinfo.lastname      = lastname
    charinfo.birthdate     = dob
    charinfo.gender        = gender
    charinfo.height        = height
    charinfo.weight        = weight

    MySQL.update.await(
        'UPDATE players SET charinfo = ? WHERE citizenid = ?',
        { json.encode(charinfo), player.PlayerData.citizenid }
    )

    player.Functions.SetPlayerData('charinfo', charinfo)

    lib.logger(src, 'lotusrp_skin_identity_created',
        firstname .. ' ' .. lastname,
        'cid:' .. player.PlayerData.citizenid)

    return true
end)

-- =====================================================================
-- Role selection — persisted to dedicated indexed column on `players`
-- so downstream queries can be `WHERE role = ?`. Mirrored to qbx_core
-- metadata for runtime convenience (§9.3).
-- =====================================================================
lib.callback.register('lotusrp:server:saveRole', function(src, role)
    if not checkCooldown(src, 'saveRole', 2000) then return false end

    local player = getPlayer(src)
    if not player then return false end

    local allowed = { crime = true, civilian = true, faction = true }
    if not allowed[role] then
        lib.logger(src, 'lotusrp_skin_invalid_role', tostring(role))
        return false
    end

    local cid = player.PlayerData.citizenid
    local now = os.time()

    -- §7.2: parameterized; dedicated indexed column for fast lookups
    MySQL.update.await(
        'UPDATE players SET role = ?, role_set_at = ? WHERE citizenid = ?',
        { role, now, cid }
    )

    -- §9.3: mirror to metadata so client-side code & online queries
    -- via `exports.qbx_core:GetMetadata(src, 'role')` work without DB hit.
    exports.qbx_core:SetMetadata(src, 'role',           role)
    exports.qbx_core:SetMetadata(src, 'roleSelectedAt', now)

    lib.logger(src, 'lotusrp_skin_role_selected', role, 'cid:' .. cid)
    return true
end)

-- =====================================================================
-- Spawn locations — server returns list, client can't forge extra options
-- =====================================================================
lib.callback.register('lotusrp:server:getSpawnLocations', function(src)
    local player = getPlayer(src)
    if not player then return {} end

    local locs = {
        { id = 'last',        label = 'Ostatnia lokalizacja', description = 'Wróć tam gdzie ostatnio byłeś',  icon = 'fa-house'            },
        { id = 'hospital',    label = 'Szpital',              description = 'Respawn przy szpitalu',           icon = 'fa-hospital'         },
        { id = 'mission_row', label = 'Mission Row',          description = 'Centrum Los Santos',              icon = 'fa-building'         },
        { id = 'beach',       label = 'Plaża',                description = 'Vespucci Beach',                  icon = 'fa-umbrella-beach'   },
    }

    local meta = player.PlayerData.metadata or {}
    if meta.apartment then
        table.insert(locs, 2, {
            id          = 'apartment',
            label       = 'Apartament',
            description = meta.apartment,
            icon        = 'fa-building-columns',
        })
    end

    return locs
end)

-- =====================================================================
-- Tattoo buy — price validated server-side (§8.6 never trust client delta)
-- =====================================================================
lib.callback.register('lotusrp:server:buyTattoo', function(src, collection, value, clientPrice)
    if not checkCooldown(src, 'buyTattoo', 500) then return false end

    local player = getPlayer(src)
    if not player then return false end

    -- Find price in server config
    local serverPrice = 0
    if Config.TattooPrices and Config.TattooPrices[collection] and Config.TattooPrices[collection][value] then
        serverPrice = Config.TattooPrices[collection][value]
    end

    if serverPrice > 0 then
        local money = exports.ox_inventory:Search(src, 'count', 'money') or 0
        if money < serverPrice then
            TriggerClientEvent('ox_lib:notify', src, {
                type        = 'error',
                description = locale('identity.no_money', serverPrice - money),
            })
            return false
        end
        exports.ox_inventory:RemoveItem(src, 'money', serverPrice)
    end

    lib.logger(src, 'lotusrp_skin_tattoo_bought', collection .. ':' .. value,
        'price:' .. serverPrice, 'cid:' .. player.PlayerData.citizenid)
    return true
end)

-- =====================================================================
-- Skin finalized — gracz kliknął "Zatwierdź postać" w kreatorze.
-- Ustawia marker `skin_finalized_at` żeby przy reconnect nie odpalić
-- skin step ponownie. Audyt przez lib.logger.
-- =====================================================================
RegisterNetEvent('lotusrp:server:skinFinalized', function()
    local src = source
    if not checkCooldown(src, 'skinFinalize', 1000) then return end

    local player = getPlayer(src)
    if not player then return end

    local cid = player.PlayerData.citizenid
    local now = os.time()

    MySQL.update.await(
        'UPDATE players SET skin_finalized_at = ? WHERE citizenid = ?',
        { now, cid }
    )

    lib.logger(src, 'lotusrp_skin_finalized', 'skin creator completed', 'cid:' .. cid)
    print(('[lotus-skin] skinFinalized src=%s cid=%s'):format(src, cid))
end)

-- =====================================================================
-- Load tattoos on spawn (§9.4 lifecycle hook)
-- qbx_core fires QBCore:Server:OnPlayerLoaded (with the "On" prefix);
-- the prior `QBCore:Server:PlayerLoaded` never fires.
-- =====================================================================
AddEventHandler('QBCore:Server:OnPlayerLoaded', function(player, isNew)
    if isNew then return end

    local row = MySQL.single.await(
        'SELECT tattoos FROM players WHERE citizenid = ?',
        { player.PlayerData.citizenid }
    )
    if not row or not row.tattoos then return end

    -- Small delay so client finishes spawning
    SetTimeout(5000, function()
        TriggerClientEvent('lotusrp:client:tattoosLoaded', player.PlayerData.source,
            json.decode(row.tattoos))
    end)
end)