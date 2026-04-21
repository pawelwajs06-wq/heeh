local function debug(msg)
    if Config.Debug then
        print('[lotusrp_charselect:server] ' .. tostring(msg))
    end
end

local function getPlayerCharacters(src)
    local license = GetPlayerIdentifierByType(src, 'license')
    if not license then return {} end

    local result = MySQL.query.await([[
        SELECT
            citizenid,
            charinfo,
            money,
            metadata,
            position,
            last_logged_out
        FROM players
        WHERE license = ?
        ORDER BY last_logged_out DESC
        LIMIT ?
    ]], { license, Config.MaxCharacters })

    if not result then return {} end

    local characters = {}
    for i = 1, #result do
        local row = result[i]
        local charinfo = type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo
        local money = type(row.money) == 'string' and json.decode(row.money) or row.money

        local skin = nil
        local skinResult = MySQL.single.await([[
            SELECT skin FROM playerskins
            WHERE citizenid = ? AND active = 1
            LIMIT 1
        ]], { row.citizenid })

        if skinResult and skinResult.skin then
            skin = type(skinResult.skin) == 'string' and json.decode(skinResult.skin) or skinResult.skin
        end

        characters[i] = {
            slot = i,
            citizenid = row.citizenid,
            firstname = charinfo and charinfo.firstname or '',
            lastname = charinfo and charinfo.lastname or '',
            gender = charinfo and charinfo.gender or 0,
            birthdate = charinfo and charinfo.birthdate or '',
            nationality = charinfo and charinfo.nationality or '',
            cash = money and money.cash or 0,
            bank = money and money.bank or 0,
            skin = skin,
        }
    end

    return characters
end

RegisterNetEvent('lotusrp:charselect:requestList', function()
    local src = source
    debug('Player ' .. src .. ' requesting character list')

    local characters = getPlayerCharacters(src)
    debug('Found ' .. #characters .. ' characters for player ' .. src)

    TriggerClientEvent('lotusrp:charselect:receiveList', src, characters)
end)

RegisterNetEvent('lotusrp:charselect:select', function(citizenid)
    local src = source
    debug('Player ' .. src .. ' selecting character ' .. tostring(citizenid))

    if not citizenid then
        debug('ERROR: no citizenid provided')
        return
    end

    local license = GetPlayerIdentifierByType(src, 'license')
    local result = MySQL.single.await([[
        SELECT citizenid FROM players
        WHERE license = ? AND citizenid = ?
    ]], { license, citizenid })

    if not result then
        debug('ERROR: character ' .. citizenid .. ' does not belong to player ' .. src)
        TriggerClientEvent('lotusrp:charselect:error', src, 'Character verification failed')
        return
    end

    local loaded = exports.qbx_core:Login(src, citizenid)

    if loaded then
        debug('Character ' .. citizenid .. ' loaded successfully for ' .. src)
        TriggerClientEvent('lotusrp:charselect:selected', src)
    else
        debug('ERROR: qbx_core:Login failed for ' .. citizenid)
        TriggerClientEvent('lotusrp:charselect:error', src, 'Login failed')
    end
end)

RegisterNetEvent('lotusrp:charselect:requestCreate', function()
    local src = source
    debug('Player ' .. src .. ' requesting character creation')

    TriggerClientEvent('lotusrp:charselect:createReady', src)
end)
