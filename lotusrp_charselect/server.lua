-- =====================================================================
-- lotusrp_charselect / server/main.lua
-- Guide: lib.callback, lib.logger, parameterized SQL, cooldowns
-- =====================================================================

local cooldowns = {}

local function checkCooldown(src, key, ms)
    local now = GetGameTimer()
    local k   = src .. ':' .. key
    if cooldowns[k] and now - cooldowns[k] < ms then return false end
    cooldowns[k] = now
    return true
end

local function debug(msg)
    if Config.Debug then
        print('[lotusrp_charselect:server] ' .. tostring(msg))
    end
end

-- (citizenid generation delegated to exports.qbx_core:GenerateUniqueIdentifier)

-- =====================================================================
-- §9.1: Get player characters — single JOIN, no N+1.
-- qbx_core stores `license` as either the player's `license` or `license2`
-- identifier (CheckPlayerData prefers license2). Check both.
-- =====================================================================
local function getPlayerCharacters(src)
    local license  = GetPlayerIdentifierByType(src, 'license')
    local license2 = GetPlayerIdentifierByType(src, 'license2')
    if not license and not license2 then return {} end

    -- No LIMIT: the per-license cap is enforced at CREATE time (callback
    -- below). Limiting here would hide orphan slots whose last_logged_out
    -- is NULL (just-created, identity flow not finished) since DESC sorts
    -- NULLs last on MySQL — the user couldn't see them and would think the
    -- create button was broken.
    -- ORDER: completed identity first (last_logged_out NOT NULL), then
    -- orphans, both sub-sorted by recency.
    local result = MySQL.query.await([[
        SELECT
            p.citizenid,
            p.charinfo,
            p.money,
            p.last_logged_out,
            ps.skin
        FROM players p
        LEFT JOIN playerskins ps
            ON ps.citizenid = p.citizenid AND ps.active = 1
        WHERE p.license = ? OR p.license = ?
        ORDER BY (p.last_logged_out IS NULL) ASC, p.last_logged_out DESC
    ]], { license or license2, license2 or license })

    if not result then return {} end

    local characters = {}
    for i = 1, #result do
        local row     = result[i]
        local charinfo = type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo or {}
        local money    = type(row.money)    == 'string' and json.decode(row.money)    or row.money    or {}
        local skin     = type(row.skin)     == 'string' and json.decode(row.skin)     or row.skin

        -- Check if identity flow was completed (has firstname set)
        local identityComplete = charinfo.firstname and #charinfo.firstname > 0

        characters[i] = {
            slot             = i,
            citizenid        = row.citizenid,
            firstname        = charinfo.firstname        or '',
            lastname         = charinfo.lastname         or '',
            gender           = charinfo.gender           or 0,
            birthdate        = charinfo.birthdate        or '',
            nationality      = charinfo.nationality      or '',
            cash             = money.cash                or 0,
            bank             = money.bank                or 0,
            skin             = skin,
            identityComplete = identityComplete,
        }
    end

    return characters
end

-- =====================================================================
-- Character list request — §4.5 rate limited
-- =====================================================================
lib.callback.register('lotusrp:server:getCharacterList', function(src)
    if not checkCooldown(src, 'charList', 3000) then
        debug('RATE LIMIT: charList src=' .. src)
        return {}
    end

    local characters = getPlayerCharacters(src)
    debug('Returning ' .. #characters .. ' characters for src=' .. src)
    return characters
end)

-- =====================================================================
-- Character select — §2: full validation chain
-- =====================================================================
lib.callback.register('lotusrp:server:selectCharacter', function(src, citizenid)
    if not checkCooldown(src, 'selectChar', 2000) then
        print(('[lotusrp_charselect] selectCharacter rate_limit src=%s'):format(src))
        return false, 'rate_limit'
    end

    if type(citizenid) ~= 'string' or #citizenid == 0 then
        print(('[lotusrp_charselect] selectCharacter invalid cid src=%s cid=%s')
            :format(src, tostring(citizenid)))
        lib.logger(src, 'lotusrp_charselect_invalid_cid', tostring(citizenid))
        return false, 'invalid'
    end

    -- §2: confirm ownership — never trust client-supplied citizenid alone.
    -- qbx_core may store the row under either license or license2 (per
    -- CheckPlayerData / fetchAllPlayerEntities), so check both.
    local license  = GetPlayerIdentifierByType(src, 'license')
    local license2 = GetPlayerIdentifierByType(src, 'license2')
    local owned = MySQL.scalar.await([[
        SELECT citizenid FROM players
         WHERE citizenid = ?
           AND (license = ? OR license = ?)
    ]], { citizenid, license, license2 or license })

    if not owned then
        print(('[lotusrp_charselect] ownership_fail src=%s cid=%s license=%s license2=%s')
            :format(src, citizenid, tostring(license), tostring(license2)))
        lib.logger(src, 'lotusrp_charselect_ownership_fail', citizenid,
            'license:' .. (license or '?'))
        return false, 'not_owned'
    end

    -- Check what's already done for this character
    local row = MySQL.single.await(
        'SELECT charinfo, skin_finalized_at FROM players WHERE citizenid = ?',
        { citizenid }
    )
    local charinfo = row and (type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo) or {}
    local needsIdentity = not charinfo.firstname or #charinfo.firstname == 0
    local needsSkin     = not needsIdentity and (row == nil or row.skin_finalized_at == nil)

    if needsIdentity then
        debug('New character needs identity flow: ' .. citizenid)
        -- Log player in first so identity callbacks work
        local ok, loaded = pcall(exports.qbx_core.Login, exports.qbx_core, src, citizenid)
        if not ok or not loaded then
            print(('[lotusrp_charselect] Login (needs_identity path) failed src=%s cid=%s ok=%s loaded=%s')
                :format(src, citizenid, tostring(ok), tostring(loaded)))
            lib.logger(src, 'lotusrp_charselect_login_fail', citizenid, tostring(loaded))
            return false, 'login_error'
        end
        -- Signal client to start identity flow
        TriggerClientEvent('lotusrp:client:startIdentityFlow', src)
        return true, 'needs_identity'
    end

    if needsSkin then
        debug('Existing character needs skin flow: ' .. citizenid)
        local ok, loaded = pcall(exports.qbx_core.Login, exports.qbx_core, src, citizenid)
        if not ok or not loaded then
            print(('[lotusrp_charselect] Login (needs_skin path) failed src=%s cid=%s ok=%s loaded=%s')
                :format(src, citizenid, tostring(ok), tostring(loaded)))
            lib.logger(src, 'lotusrp_charselect_login_fail', citizenid, tostring(loaded))
            return false, 'login_error'
        end
        TriggerClientEvent('lotusrp:client:resumeSkinFlow', src)
        return true, 'needs_skin'
    end

    -- Normal login
    local ok, loaded = pcall(exports.qbx_core.Login, exports.qbx_core, src, citizenid)
    if not ok or not loaded then
        print(('[lotusrp_charselect] Login (normal path) failed src=%s cid=%s ok=%s loaded=%s')
            :format(src, citizenid, tostring(ok), tostring(loaded)))
        lib.logger(src, 'lotusrp_charselect_login_fail', citizenid, tostring(loaded))
        return false, 'login_error'
    end

    -- Exit isolated intro routing bucket — qbx_core.Login doesn't reset it,
    -- and the old `lotusrp:charselect:confirmed` chain that used to trigger
    -- intro/server.lua's reset is no longer fired by this resource.
    SetPlayerRoutingBucket(src, 0)

    debug(('Login OK src=%s cid=%s'):format(src, citizenid))
    lib.logger(src, 'lotusrp_charselect_selected', citizenid)
    return true, 'ok'
end)

-- =====================================================================
-- Create new character slot
-- =====================================================================
lib.callback.register('lotusrp:server:createCharacter', function(src)
    if not checkCooldown(src, 'createChar', 5000) then return false end

    local license  = GetPlayerIdentifierByType(src, 'license')
    local license2 = GetPlayerIdentifierByType(src, 'license2')
    if not license and not license2 then return false end

    -- Count existing characters under EITHER license — qbx_core may store
    -- some rows under license2. Without OR the count is artificially low
    -- and lets us blow past Config.MaxCharacters silently (we observed 3
    -- rows in DB while listing was clamped to 2 by LIMIT).
    local count = MySQL.scalar.await([[
        SELECT COUNT(*) FROM players
         WHERE license = ? OR license = ?
    ]], { license or license2, license2 or license })
    count = tonumber(count) or 0

    if count >= Config.MaxCharacters then
        TriggerClientEvent('ox_lib:notify', src, {
            type        = 'error',
            description = 'Osiągnięto limit postaci (' .. Config.MaxCharacters .. ')',
        })
        return false
    end

    -- qbx_core has no `CreateNewCharacter` export. Two valid options:
    --   (A) Direct INSERT into `players` satisfying all NOT NULL columns
    --       so qbx_core's Login(src, citizenid) can later read it.
    --   (B) exports.qbx_core:Login(src, nil, { charinfo = ... }) to create
    --       + login in one call — but that requires the identity data up
    --       front and immediately logs the player in.
    -- We go with (A) because the existing flow shows an empty slot in the
    -- list, then the identity callback (lotus-skin saveIdentity) updates
    -- charinfo after Login(src, citizenid). The marker `{"firstname":""}`
    -- keeps `needsIdentity` detection working after Login fills defaults.

    local cid = exports.qbx_core:GenerateUniqueIdentifier('citizenid')
    if not cid then
        print('[lotusrp_charselect] FAIL: GenerateUniqueIdentifier returned nil')
        lib.logger(src, 'lotusrp_charselect_create_fail', 'GenerateUniqueIdentifier returned nil')
        return false
    end

    local playerName = GetPlayerName(src) or 'Unknown'

    -- §7.2: parameterized. All required NOT NULL columns covered;
    -- charinfo carries empty firstname/lastname/birthdate so the
    -- needs-identity gate stays open until the kreator fills them.
    local ok, err = pcall(MySQL.insert.await,
        [[
            INSERT INTO players
                (citizenid, license, name, money, charinfo, job, gang, position, metadata)
            VALUES
                (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ]],
        {
            cid,
            license,
            playerName,
            '{"cash":0,"bank":0}',
            '{"firstname":"","lastname":"","birthdate":""}',
            '{"name":"unemployed","grade":{"level":0}}',
            '{"name":"none","grade":{"level":0}}',
            '{}',
            '{}',
        }
    )
    if not ok then
        -- Surface the SQL error in the server console so it isn't silently
        -- eaten by pcall — debugging this without it cost a round-trip.
        print(('[lotusrp_charselect] INSERT players failed for src=%s cid=%s: %s')
            :format(src, cid, tostring(err)))
        lib.logger(src, 'lotusrp_charselect_create_fail',
            'INSERT failed', 'cid:' .. cid, 'err:' .. tostring(err))
        return false
    end

    debug(('Created new slot src=%s cid=%s license=%s'):format(src, cid, license))
    lib.logger(src, 'lotusrp_charselect_created',
        'new character slot for license:' .. license, 'cid:' .. cid)
    -- Return the new citizenid so the client can jump straight into the
    -- identity flow on this slot — avoids the "click empty slot then Przejdź
    -- dalej" intermediate step (where the user usually clicks the wrong slot
    -- and accidentally logs into an existing character).
    return true, cid
end)

-- =====================================================================
-- Identity flow complete — reset routing bucket so the new player joins
-- the default world. (Existing-character path resets in selectCharacter
-- right after Login; new-character path stays isolated through the
-- identity/skin/spawn screens, so we reset here when they finish.)
-- =====================================================================
RegisterNetEvent('lotusrp:server:identityFlowComplete', function()
    local src = source
    if not exports.qbx_core:GetPlayer(src) then return end

    SetPlayerRoutingBucket(src, 0)

    debug('Identity flow complete for src=' .. src .. ' — routing bucket reset to 0')
    lib.logger(src, 'lotusrp_charselect_identity_complete', '')
end)

-- Callback variant — client awaits this so it gets synchronous confirmation
-- that the bucket has been reset before teleporting. Without awaiting, the
-- client teleports while still in the isolated intro bucket and falls through
-- the map because the new bucket's world isn't streamed yet.
lib.callback.register('lotusrp:server:awaitIdentityFlowComplete', function(src)
    if not exports.qbx_core:GetPlayer(src) then return false end

    SetPlayerRoutingBucket(src, 0)

    debug('Identity flow complete (callback) for src=' .. src .. ' — routing bucket reset to 0')
    lib.logger(src, 'lotusrp_charselect_identity_complete', '')
    return true
end)

-- =====================================================================
-- Cleanup on drop
-- =====================================================================
AddEventHandler('playerDropped', function()
    local src = source
    for k in pairs(cooldowns) do
        if k:sub(1, #tostring(src) + 1) == tostring(src) .. ':' then
            cooldowns[k] = nil
        end
    end
end)