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

-- =====================================================================
-- Per-client state for anti-cheat gates
-- =====================================================================
local clientState = {}  -- [src] = { splashFinishedAt, introFinishedAt, lastConfirmAt, invalidEventsWindow }

local function getOrInitState(src)
    if not clientState[src] then
        clientState[src] = {
            splashFinishedAt = 0,
            introFinishedAt = 0,
            lastConfirmAt = 0,
            invalidEventsWindow = {},
        }
    end
    return clientState[src]
end

local function recordInvalidEvent(src, reason)
    local state = getOrInitState(src)
    local now = GetGameTimer()
    table.insert(state.invalidEventsWindow, now)

    -- Trim events older than 5s
    local cutoff = now - 5000
    local fresh = {}
    for _, ts in ipairs(state.invalidEventsWindow) do
        if ts >= cutoff then table.insert(fresh, ts) end
    end
    state.invalidEventsWindow = fresh

    debug('INVALID(' .. tostring(reason) .. ') src=' .. src .. ' count=' .. #fresh)

    if #fresh > Config.AntiFlood.maxInvalidEventsPer5s then
        DropPlayer(src, 'lotusrp:antiflood — too many invalid events')
    end
end

-- Klient sygnalizuje splash:finished (timestamp source dla intro min-time gate)
RegisterNetEvent('lotusrp:intro:splashAck', function()
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    state.splashFinishedAt = GetGameTimer()
    debug('splashAck src=' .. src)
end)

-- Klient sygnalizuje intro:finished (musi być >= introMinMs po splashAck, chyba że skipped)
RegisterNetEvent('lotusrp:intro:finishedAck', function(skipped)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now = GetGameTimer()
    local elapsed = now - state.splashFinishedAt

    local minMs = skipped and Config.Onboarding.introMinMsWithSkip or Config.Onboarding.introMinMs
    if elapsed < minMs then
        recordInvalidEvent(src, 'introFinishedAck too early (' .. elapsed .. 'ms < ' .. minMs .. ')')
        return
    end

    state.introFinishedAt = now
    debug('introFinishedAck OK src=' .. src .. ' elapsed=' .. elapsed .. 'ms skipped=' .. tostring(skipped))
end)

-- Charselect confirm — rate limited
RegisterNetEvent('lotusrp:charselect:confirmed', function(slot)
    local src = source
    if not isValidSource(src) then return end
    local state = getOrInitState(src)
    local now = GetGameTimer()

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

AddEventHandler('playerDropped', function()
    local src = source
    clientState[src] = nil
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == GetCurrentResourceName() then
        fetchedSessions = {}
        clientState = {}
    end
end)

-- =====================================================================
-- Routing bucket isolation per-player
-- =====================================================================

-- Setup gdy gracz dołącza (ale po sesji session start)
AddEventHandler('playerJoining', function()
    local src = source
    -- Defer setup do momentu gdy klient jest gotowy do otrzymywania eventów
    SetTimeout(2000, function()
        if not isValidSource(src) then return end
        local bucket = Config.RoutingBucket.offset + src
        SetPlayerRoutingBucket(src, bucket)
        SetRoutingBucketEntityLockdownMode(bucket, 'inactive')  -- klient może spawnować lokalne entity
        SetRoutingBucketPopulationEnabled(bucket, false)         -- brak NPC/ruchu w buckecie
        debug('routing bucket set: src=' .. src .. ' bucket=' .. bucket)
    end)
end)

-- Reset bucket gdy charselect potwierdzony (przed real spawnem)
RegisterNetEvent('lotusrp:intro:requestBucketReset', function()
    local src = source
    if not isValidSource(src) then return end
    SetPlayerRoutingBucket(src, 0)
    debug('routing bucket reset to 0 for src=' .. src)
end)
