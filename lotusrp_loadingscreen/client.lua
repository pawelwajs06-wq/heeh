CreateThread(function()
    while true do
        Wait(2000)
        
        SendLoadingScreenMessage(json.encode({
            eventName = 'updateLotusStats',
            players = GlobalState.lotusPlayerCount or 0,
            slots = GlobalState.lotusMaxSlots or 48,
            uptime = GlobalState.lotusUptime or "0h 0m"
        }))
    end
end)