local fetchedSessions = {}  -- [src] = true (1× per session)

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:server] ' .. tostring(msg))
    end
end

-- Anti-flood / sanity check helper
local function isValidSource(src)
    return src and src > 0 and GetPlayerName(src) ~= nil
end

RegisterNetEvent('lotusrp:intro:fetchCharacters', function()
    local src = source
    if not isValidSource(src) then return end

    -- Anti-flood: max 1 fetch per session
    if fetchedSessions[src] then
        debug('FLOOD: fetchCharacters powtórzony dla src=' .. src)
        return
    end
    fetchedSessions[src] = true

    local license = GetPlayerIdentifierByType(src, 'license')
    if not license then
        debug('FAIL: brak license identifier dla src=' .. src)
        TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
        return
    end

    -- qbx_core schema: players.license, players.skin (JSON), players.charinfo (JSON)
    local result = MySQL.query.await(
        'SELECT skin, charinfo FROM players WHERE license = ? ORDER BY citizenid ASC LIMIT 1',
        { license }
    )

    if result and result[1] and result[1].skin then
        local ok, skin = pcall(json.decode, result[1].skin)
        local ok2, charinfo = pcall(json.decode, result[1].charinfo or '{}')
        if ok and skin then
            local gender = (charinfo and charinfo.gender) or 0
            debug('OK: zwracam slot 1 skin dla src=' .. src .. ' gender=' .. tostring(gender))
            TriggerClientEvent('lotusrp:intro:charactersResponse', src, {
                skin = skin,
                gender = gender,
            })
            return
        end
    end

    debug('OK: brak postaci dla src=' .. src .. ', wysyłam nil (nowy gracz)')
    TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
end)

AddEventHandler('playerDropped', function()
    local src = source
    fetchedSessions[src] = nil
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        fetchedSessions = {}
    end
end)
