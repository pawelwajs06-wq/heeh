-- =====================================================================
-- client/tattoos.lua
-- =====================================================================

playerTattoos = {}

-- §4.2: server-only event — block local abuse
RegisterNetEvent('lotusrp:client:tattoosLoaded', function(data)
    if GetInvokingResource() then return end
    playerTattoos = data or {}
    Wait(250)
    RefreshTattoos()
end)

RegisterNUICallback('ShowTattoo', function(data, cb)
    RefreshTattoos()
    Wait(5)
    ApplyPedOverlay(cache.ped, GetHashKey(data.collection), GetHashKey(data.value))
    cb({})
end)

RegisterNUICallback('BuyTattoo', function(data, cb)
    -- §10.4: server validates price, never trust client-supplied price
    local ok = lib.callback.await('lotusrp:server:buyTattoo', false,
        data.collection, data.value, data.price)

    if not ok then cb({ ok = false }); return end

    RefreshTattoos()
    Wait(5)
    ApplyPedOverlay(cache.ped, GetHashKey(data.collection), GetHashKey(data.value))
    playerTattoos[data.collection] = data.value
    cb({ ok = true })
end)

function RefreshTattoos()
    ClearPedDecorations(cache.ped)
    for k, v in pairs(playerTattoos) do
        ApplyPedOverlay(cache.ped, GetHashKey(k), GetHashKey(v))
    end
end

function SaveTattoos()
    ClearPedDecorations(cache.ped)
    Wait(100)
    for k, v in pairs(playerTattoos) do
        ApplyPedOverlay(cache.ped, GetHashKey(k), GetHashKey(v))
    end
    -- §4.4: fire-and-forget, no response needed
    TriggerServerEvent('lotusrp:server:tattoosSaved', playerTattoos)
end