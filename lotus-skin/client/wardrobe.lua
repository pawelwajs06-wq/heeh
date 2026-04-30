-- =====================================================================
-- client/wardrobe.lua — lib.callback zamiast ESX callbacks
-- =====================================================================

function OutfitsMenu()
    -- §3.2: lib.callback zamiast TriggerServerEvent + response event
    local wardrobe = lib.callback.await('lotusrp:server:getWardrobe', false)
    if not wardrobe or #wardrobe == 0 then
        lib.notify({ type = 'inform', description = locale('identity.no_outfits') })
        return
    end

    local options = {}
    for i = 1, #wardrobe do
        options[i] = { value = wardrobe[i].skin, label = wardrobe[i].label }
    end

    local input = lib.inputDialog('Wybierz strój', {
        { type = 'select', label = 'Strój', options = options, required = true, icon = 'tshirt' },
    })
    if not input or not input[1] then return end

    TriggerEvent('skinchanger:getSkin', function(skin)
        TriggerEvent('skinchanger:loadClothes', skin, json.decode(input[1]))
    end)
    Wait(1000)
    TriggerEvent('skinchanger:getSkin', function(skin)
        TriggerServerEvent('lotusrp:server:skinSaved', skin)
    end)
end
exports('OutfitsMenu', OutfitsMenu)

function DeleteOutfit()
    local wardrobe = lib.callback.await('lotusrp:server:getWardrobe', false)
    if not wardrobe or #wardrobe == 0 then
        lib.notify({ type = 'inform', description = locale('identity.no_outfits') })
        return
    end

    local options = {}
    for i = 1, #wardrobe do
        options[i] = { value = tostring(wardrobe[i].id), label = wardrobe[i].label }
    end

    local input = lib.inputDialog('Usuń strój', {
        { type = 'select', label = 'Strój', options = options, required = true, icon = 'trash' },
    })
    if not input or not input[1] then return end

    TriggerServerEvent('lotusrp:server:deleteOutfit', tonumber(input[1]))
end
exports('DeleteOutfit', DeleteOutfit)

function SaveOutfit()
    local input = lib.inputDialog('Zapisz strój', {
        { type = 'input', label = 'Nazwa stroju', required = true, min = 2, max = 32, icon = 'tshirt' },
    })
    if not input or not input[1] then return end

    TriggerEvent('skinchanger:getSkin', function(skin)
        TriggerServerEvent('lotusrp:server:saveOutfit', input[1], skin)
    end)
end
exports('SaveOutfit', SaveOutfit)