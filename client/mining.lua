-- Initialize config(s)
local shared = require 'config.shared'
local client = require 'config.client'
local icons  = require 'config.icons'

-- Initialize table to store ores
local ores = {}

-- Initialize table to track which zones the player is currently inside
local activeZones = {}

-- Localize export
local mining = exports.lation_mining

-- Mine an ore
--- @param zoneId number
--- @param oreId number
local function mineOre(zoneId, oreId)
    if not zoneId or not oreId then return end

    local zone = shared.mining.zones[zoneId]
    if not zone then return end

    local ore = ores[zoneId] and ores[zoneId][oreId]
    if not ore or not DoesEntityExist(ore.entity) then return end

    local level = mining:GetPlayerData('level')
    if level < zone.level then
        ShowNotification(locale('notify.not-experienced'), 'error')
        return
    end

    local pickaxe, item, pickData = false, nil, nil
    for pick_level = #shared.pickaxes, 1, -1 do
        local pick_data = shared.pickaxes[pick_level]
        if pick_level <= level and HasItem(pick_data.item, 1) then
            pickaxe, item, pickData = true, pick_data.item, pick_data
            break
        end
    end
    if not pickaxe then
        ShowNotification(locale('notify.missing-pickaxe'), 'error')
        return
    end

    local metadata = lib.callback.await('lation_mining:getmetadata', false, item)
    local metatype = GetDurabilityType()
    local degrade = pickData.degrade
    if not metadata or not metadata[metatype] or metadata[metatype] < degrade then
        ShowNotification(locale('notify.pickaxe-no-durability'), 'error')
        return
    end

    local hour = GetClockHours()
    local hours = shared.mining.hours
    if hour < hours.min or hour > hours.max then
        ShowNotification(locale('notify.nighttime'), 'error')
        return
    end

    local duration = math.random(zone.duration.min, zone.duration.max)
    local anim = client.anims.mining
    if not anim or not duration then return end
    anim.duration = duration

    if ProgressBar(anim) then
        DeleteEntity(ore.entity)
        ores[zoneId][oreId] = { respawn = GetGameTimer() + zone.respawn }
        TriggerServerEvent('lation_mining:minedore', zoneId, oreId)
    end
end

-- Spawn an ore
--- @param zoneId number
--- @param oreId number
local function spawnOre(zoneId, oreId)
    if not zoneId or not oreId then return end

    local zone = shared.mining.zones[zoneId]
    if not zone then return end

    local ore = zone.ores[oreId]
    if not ore then return end

    local models = zone.models
    local model = models[math.random(#models)]
    lib.requestModel(model)
    while not HasModelLoaded(model) do Wait(0) end
    local entity = CreateObject(model, ore.x, ore.y, ore.z, false, false, false)
    PlaceObjectOnGroundProperly(entity)
    FreezeEntityPosition(entity, true)
    AddTargetEntity(entity, {
        {
            name = zoneId .. oreId,
            label = locale('target.mine-ore'),
            icon = icons.mine,
            iconColor = icons.mine_color,
            distance = 2,
            canInteract = function()
                return not IsPedInAnyVehicle(cache.ped, true)
            end,
            onSelect = function()
                mineOre(zoneId, oreId)
            end,
            action = function()
                mineOre(zoneId, oreId)
            end
        }
    })

    ores[zoneId] = ores[zoneId] or {}
    ores[zoneId][oreId] = { entity = entity, respawn = nil }
end

-- Setup on zone enter: spawn all ores for this zone
--- @param zoneId number
local function enterZone(zoneId)
    activeZones[zoneId] = true
    local zone = shared.mining.zones[zoneId]
    if not zone then return end
    ores[zoneId] = ores[zoneId] or {}
    for oreId, _ in pairs(zone.ores) do
        spawnOre(zoneId, oreId)
    end
end

-- Cleanup on zone exit: delete all entities for this zone
--- @param zoneId number
local function exitZone(zoneId)
    activeZones[zoneId] = nil
    if ores[zoneId] then
        for _, data in pairs(ores[zoneId]) do
            if data.entity and DoesEntityExist(data.entity) then
                DeleteEntity(data.entity)
            end
        end
        ores[zoneId] = nil
    end
    local zone = shared.mining.zones[zoneId]
    if zone then
        for _, model in pairs(zone.models) do
            SetModelAsNoLongerNeeded(model)
        end
    end
end

-- Ore respawn management thread
CreateThread(function()
    while true do
        if next(activeZones) then
            for zoneId in pairs(activeZones) do
                if ores[zoneId] then
                    for oreId, data in pairs(ores[zoneId]) do
                        if data.respawn and GetGameTimer() >= data.respawn then
                            spawnOre(zoneId, oreId)
                        end
                    end
                end
            end
            Wait(1000)
        else
            Wait(10000)
        end
    end
end)

-- Setup per-zone sphere triggers on player loaded
AddEventHandler('lation_mining:onPlayerLoaded', function()
    for zoneId, zone in pairs(shared.mining.zones) do
        lib.zones.sphere({
            coords = zone.center,
            radius = zone.radius or 200,
            onEnter = function() enterZone(zoneId) end,
            onExit = function() exitZone(zoneId) end,
            debug = shared.setup.debug
        })
    end
end)

-- Cleanup on resource stop
--- @param resourceName string
AddEventHandler('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end
    for zoneId, oreData in pairs(ores) do
        for _, data in pairs(oreData) do
            if data.entity and DoesEntityExist(data.entity) then
                DeleteEntity(data.entity)
            end
        end
        ores[zoneId] = nil
    end
end)
