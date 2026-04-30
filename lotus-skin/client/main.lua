-- =====================================================================
-- lotusrp_skin / client/main.lua
-- Guide: cache.ped, lib.callback, event naming lotusrp:client/server:*
-- =====================================================================

-- =====================================================================
-- Identity / Role / Spawn flow
-- Triggered by lotusrp_charselect when isNew = true
-- §4.2: block local TriggerEvent abuse — only server can start this
-- =====================================================================
local identityState = {
    roleDone     = false,
    identityDone = false,
    spawnDone    = false,
}

RegisterNetEvent('lotusrp:client:startIdentityFlow', function()
    -- §4.2: only server (invokingResource == nil on networked events)
    local invoker = GetInvokingResource()
    print(('[lotus-skin] startIdentityFlow received (invoker=%s)'):format(tostring(invoker)))
    if invoker then return end

    identityState.roleDone     = false
    identityState.identityDone = false
    identityState.spawnDone    = false

    print('[lotus-skin] sending NUI ShowRoleSelect + setting focus')
    SendNUIMessage({ action = 'ShowRoleSelect', state = true })
    SetNuiFocus(true, true)
end)

-- Role chosen in NUI
RegisterNUICallback('SelectRole', function(data, cb)
    -- §10.4: server confirms via lib.callback
    local ok = lib.callback.await('lotusrp:server:saveRole', false, data.role)
    if ok then
        identityState.roleDone = true
        lib.notify({ type = 'success', description = locale('identity.role_selected', data.role) })
        SendNUIMessage({ action = 'ShowIdentityCreate', state = true })
    else
        lib.notify({ type = 'error', description = locale('errors.invalid_role') })
    end
    cb({ ok = ok })
end)

-- Identity form submitted
RegisterNUICallback('SaveIdentity', function(data, cb)
    local ok = lib.callback.await('lotusrp:server:saveIdentity', false,
        data.firstname, data.lastname, data.dob, data.gender, data.height, data.weight)
    if ok then
        identityState.identityDone = true
        SendNUIMessage({ action = 'ShowCharacterCustom', state = true })
    else
        lib.notify({ type = 'error', description = locale('identity.invalid_data') })
    end
    cb({ ok = ok })
end)

-- Character custom confirmed — opens skin creator
RegisterNUICallback('ConfirmCharacterCustom', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowCharacterCustom', state = false })
    cb({ ok = true })

    Wait(300)

    -- Skin creator (blokujące, zwraca true gdy gracz kliknął "Zatwierdź postać")
    local pd     = exports.qbx_core:GetPlayerData()
    local gender = (pd and pd.charinfo and pd.charinfo.gender == 1) and 'female' or 'male'
    OpenSkinCreator(gender)

    -- Po save skinu — spawn select
    local locations = lib.callback.await('lotusrp:server:getSpawnLocations', false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = true, locations = locations })
    SetNuiFocus(true, true)
end)

-- Spawn location selected
RegisterNUICallback('SelectSpawn', function(data, cb)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'ShowSpawnSelect', state = false })
    identityState.spawnDone = true
    cb({ ok = true })

    -- Synchronous bucket reset: server moves us to bucket 0 and confirms.
    -- Without this, doSpawn teleports while still in the isolated intro
    -- bucket → world isn't streamed → falling through map.
    local ok = lib.callback.await('lotusrp:server:awaitIdentityFlowComplete', false)
    if not ok then
        print('[lotus-skin] WARN: identity flow callback failed; spawning anyway')
    end

    -- Brief grace period for FiveM to start streaming the new bucket's world
    Wait(500)

    TriggerEvent('lotusrp:client:doSpawn', data.locationId)
end)

-- =====================================================================
-- Spawn execution — qbx_core pattern (events.lua lines 80-135).
-- Iterates Z from 825 → 0 finding the first valid ground geometry,
-- preceded by NewLoadSceneStart + collision wait at each Z. This is
-- the bulletproof anti-fall-through-map pattern.
-- =====================================================================
local Z_SCAN_START = 825.0  -- start above the highest map geometry

AddEventHandler('lotusrp:client:doSpawn', function(locationId)
    if locationId == 'last' then
        TriggerEvent('qb-spawn:client:setupSpawns', 'lastLocation')
        return
    end

    local loc    = Config.SpawnLocations[locationId]
    local target = (loc and loc.coords)
                or (Config.SpawnLocations.mission_row and Config.SpawnLocations.mission_row.coords)
    if not target then
        print('[lotus-skin] doSpawn: no target coords for locationId=' .. tostring(locationId))
        return
    end

    print(('[lotus-skin] doSpawn: target=%s coords=(%.2f, %.2f, %.2f) heading=%.1f')
        :format(tostring(locationId), target.x, target.y, target.z, target.w or 0.0))

    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do Wait(0) end

    local ped = cache.ped
    local x, y = target.x, target.y
    local heading = target.w or 0.0

    -- Reset leftover state from intro flow / skin creator preview
    SetEntityInvincible(ped, false)
    SetEntityVisible(ped, true, false)
    SetEntityCollision(ped, true, true)
    SetPlayerControl(PlayerId(), true, 0)

    -- Freeze during scan so the player doesn't float during teleport
    FreezeEntityPosition(ped, true)

    local found = false
    local groundZ
    for i = Z_SCAN_START, 0, -25.0 do
        local z = i
        if (i % 2) ~= 0 then
            z = Z_SCAN_START - i  -- alternate to find ground faster
        end

        NewLoadSceneStart(x, y, z, x, y, z, 50.0, 0)
        local curTime = GetGameTimer()
        while IsNetworkLoadingScene() do
            if GetGameTimer() - curTime > 1000 then break end
            Wait(0)
        end
        NewLoadSceneStop()

        SetEntityCoords(ped, x, y, z, false, false, false, false)

        while not HasCollisionLoadedAroundEntity(ped) do
            RequestCollisionAtCoord(x, y, z)
            if GetGameTimer() - curTime > 1000 then break end
            Wait(0)
        end

        found, groundZ = GetGroundZFor_3dCoord(x, y, z, false)
        if found then
            Wait(0)
            SetEntityCoords(ped, x, y, groundZ, false, false, false, false)
            print(('[lotus-skin] doSpawn: ground found at Z=%.2f after probing Z=%.2f'):format(groundZ, z))
            break
        end
        Wait(0)
    end

    if not found then
        -- Last-resort fallback: place at configured Z anyway, even if collision didn't confirm.
        print('[lotus-skin] doSpawn: WARN no ground found in Z scan, using configured Z=' .. tostring(target.z))
        SetEntityCoords(ped, x, y, target.z, false, false, false, true)
    end

    SetEntityHeading(ped, heading)
    FreezeEntityPosition(ped, false)

    DoScreenFadeIn(500)

    -- Notify resources that depend on player-loaded signals
    TriggerEvent('QBCore:Client:OnPlayerLoaded')

    lib.notify({
        type        = 'success',
        description = locale('spawn.respawned', (loc and loc.label) or locationId),
    })
end)

-- =====================================================================
-- Debug command (dev only, gated by Config.Debug)
-- §3.7: lib.addCommand for consistency; restricted to admins in prod
-- =====================================================================
if Config.Debug then
    lib.addCommand('test_skin', {
        help       = 'Test skin menu',
        restricted = false,
    }, function()
        OpenSkinCreator('male')
    end)
end
