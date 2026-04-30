local fetchedSessions = {}

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_intro:server] ' .. tostring(msg))
    end
end

local function isValidSource(src)
    return src and src > 0 and GetPlayerName(src) ~= nil
end

RegisterNetEvent('lotusrp:intro:fetchCharacters', function()
    local src = source
    if not isValidSource(src) then return end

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

    -- FIX: Kolumna 'skin' nie istnieje w tabeli players — jest w playerskins.
    -- Używamy LEFT JOIN żeby pobrać skin aktywnej postaci gracza.
    local result = MySQL.query.await([[
        SELECT p.charinfo, ps.skin
        FROM players p
        LEFT JOIN playerskins ps
            ON ps.citizenid = p.citizenid
            AND ps.active = 1
        WHERE p.license = ?
        ORDER BY p.citizenid ASC
        LIMIT 1
    ]], { license })

    if result and result[1] then
        local ok2, charinfo = pcall(json.decode, result[1].charinfo or '{}')
        local gender = (ok2 and charinfo and charinfo.gender) or 0

        if result[1].skin then
            local ok, skin = pcall(json.decode, result[1].skin)
            if ok and skin then
                debug('OK: zwracam skin dla src=' .. src .. ' gender=' .. tostring(gender))
                TriggerClientEvent('lotusrp:intro:charactersResponse', src, {
                    skin   = skin,
                    gender = gender,
                })
                return
            end
        end

        -- Gracz ma postać ale brak skinu (np. nie ukończył kreatora)
        debug('OK: postać bez skinu dla src=' .. src .. ', wysyłam nil')
        TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
        return
    end

    debug('OK: brak postaci dla src=' .. src .. ' (nowy gracz)')
    TriggerClientEvent('lotusrp:intro:charactersResponse', src, nil)
end)

-- =====================================================================
-- Per-client state
-- =====================================================================
local clientState = {}

local function getOrInitState(src)
    if not clientState[src] then
        clientState[src] = {
            splashFinishedAt    = 0,
            introFinishedAt     = 0,
            lastConfirmAt       = 0,
            invalidEventsWindow = {},
        }
    end
    return clientState[src]
end

local function recordInvalidEvent(src, reason)
    local state = getOrInitState(src)
    local now   = GetGameTimer()
    table.insert(state.invalidEventsWindow, now)

    local cutoff = now - 5000
    local fresh  = {}
    for _, ts in ipairs(state.invalidEventsWindow) do
        if ts >= cutoff then table.insert(fresh, ts) end
    end
    state.invalidEventsWindow = fresh

    debug('INVALID(' .. tostring(reason) .. ') src=' .. src .. ' count=' .. #fresh)

    if #fresh > Config.AntiFlood.maxInvalidEventsPer5s then
        DropPlayer(src, 'lotusrp:antiflood — too many invalid events')
    end
end

RegisterNetEvent('lotusrp:intro:splashAck', function()
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    state.splashFinishedAt = GetGameTimer()
    debug('splashAck src=' .. src)
end)

RegisterNetEvent('lotusrp:intro:finishedAck', function(skipped)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now   = GetGameTimer()

    -- FIX C3: odrzuć bez wcześniejszego splashAck
    if state.splashFinishedAt == 0 then
        recordInvalidEvent(src, 'finishedAck bez wcześniejszego splashAck')
        return
    end

    local elapsed = now - state.splashFinishedAt
    local minMs   = skipped and Config.Onboarding.introMinMsWithSkip or Config.Onboarding.introMinMs

    if elapsed < minMs then
        recordInvalidEvent(src, 'introFinishedAck too early (' .. elapsed .. 'ms < ' .. minMs .. ')')
        return
    end

    state.introFinishedAt = now
    debug('introFinishedAck OK src=' .. src .. ' elapsed=' .. elapsed .. 'ms skipped=' .. tostring(skipped))

    -- FIX C2: powiadom klienta że gate OK
    TriggerClientEvent('lotusrp:intro:serverCleared', src)
end)

RegisterNetEvent('lotusrp:charselect:confirmed', function(slot)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now   = GetGameTimer()

    if state.introFinishedAt == 0 then
        recordInvalidEvent(src, 'confirm before intro finished')
        return
    end

    if now - state.lastConfirmAt < Config.AntiFlood.confirmRateLimitMs then
        recordInvalidEvent(src, 'confirm rate limit (' .. (now - state.lastConfirmAt) .. 'ms)')
        return
    end
    state.lastConfirmAt = now

    if type(slot) ~= 'number' or slot < 1 or slot > 5 then
        recordInvalidEvent(src, 'invalid slot=' .. tostring(slot))
        return
    end

    debug('confirm OK src=' .. src .. ' slot=' .. slot)
    TriggerClientEvent('lotusrp:charselect:confirmedAck', src, slot)
end)

-- FIX I1: jeden handler zamiast dwóch
AddEventHandler('playerDropped', function()
    local src = source
    fetchedSessions[src] = nil
    clientState[src]     = nil
    debug('playerDropped: cleaned state for src=' .. src)
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        fetchedSessions = {}
        clientState     = {}
    end
end)

-- =====================================================================
-- Routing bucket
-- =====================================================================
AddEventHandler('playerJoining', function()
    local src = source
    SetTimeout(2000, function()
        if not isValidSource(src) then return end
        local bucket = Config.RoutingBucket.offset + src
        SetPlayerRoutingBucket(src, bucket)
        SetRoutingBucketEntityLockdownMode(bucket, 'inactive')
        SetRoutingBucketPopulationEnabled(bucket, false)
        debug('routing bucket set: src=' .. src .. ' bucket=' .. bucket)
    end)
end)

RegisterNetEvent('lotusrp:intro:requestBucketReset', function()
    local src = source
    if not isValidSource(src) then return end
    SetPlayerRoutingBucket(src, 0)
    debug('routing bucket reset to 0 for src=' .. src)
end)
