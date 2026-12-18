-- Car Battery Drain Multiplier (Build 42)
--
-- Vanilla's server-side vehicle Lua exposes Vehicles.Update.Battery(vehicle, part,
-- elapsedMinutes) as the per-battery-part update callback. We wrap that callback
-- rather than replacing vehicle logic or editing a vanilla file. The original
-- callback still runs first. We then adjust only a negative change in the
-- battery item's normalized current-uses value; a positive change (including
-- alternator charging) is deliberately left alone.

CarBatteryDrainMultiplier = CarBatteryDrainMultiplier or {}

local CBDM = CarBatteryDrainMultiplier
local MIN_MULTIPLIER = 0.1
local MAX_MULTIPLIER = 5.0
local DEFAULT_MULTIPLIER = 1.0

-- Nested wrappers can happen when another mod wraps this same extension point.
-- The outermost wrapper performs the adjustment once; inner wrappers only run
-- the function they captured. This prevents stacking the multiplier twice.
local callbackDepth = 0

local function getMultiplier()
    local sandbox = SandboxVars
    local modOptions = sandbox and sandbox.CarBatteryDrainMultiplier
    local value = modOptions and modOptions.DrainMultiplier

    if type(value) ~= "number" or value ~= value then -- NaN guard as well as nil/type guard.
        value = DEFAULT_MULTIPLIER
    end

    if value < MIN_MULTIPLIER then
        return MIN_MULTIPLIER
    end
    if value > MAX_MULTIPLIER then
        return MAX_MULTIPLIER
    end
    return value
end

local function isAuthoritativeProcess()
    -- This script is server-side. The explicit check also protects against an
    -- unusual loader running server scripts in a pure multiplayer client.
    if type(isClient) == "function" then
        local ok, client = pcall(isClient)
        if ok and client then
            return false
        end
    end
    return true
end

local function getBatteryItem(vehicle, part)
    if not vehicle or not part then
        return nil
    end

    -- Restrict the wrapper to the vehicle's actual Battery part. B42 exposes
    -- getBattery() on BaseVehicle / VehiclePartOwner; the ID fallback covers
    -- unusual vehicle implementations where that accessor is absent.
    local batteryPart
    if type(vehicle.getBattery) == "function" then
        local ok, result = pcall(function()
            return vehicle:getBattery()
        end)
        if ok then
            batteryPart = result
        end
    end

    if batteryPart ~= nil then
        if batteryPart ~= part then
            return nil
        end
    else
        if type(part.getId) ~= "function" then
            return nil
        end
        local ok, partId = pcall(function()
            return part:getId()
        end)
        if not ok or partId ~= "Battery" then
            return nil
        end
    end

    if type(part.getInventoryItem) ~= "function" then
        return nil
    end
    local ok, item = pcall(function()
        return part:getInventoryItem()
    end)
    if not ok or item == nil then
        return nil
    end

    -- Some vehicle parts can hold an item in an uninstalled/transition state.
    -- Do not treat such a part as an active vehicle battery.
    if type(part.isInventoryItemUninstalled) == "function" then
        local stateOK, isUninstalled = pcall(function()
            return part:isInventoryItemUninstalled()
        end)
        if not stateOK or isUninstalled then
            return nil
        end
    end

    return item
end

local function readCharge(item)
    if not item or type(item.getCurrentUsesFloat) ~= "function" then
        return nil
    end

    local ok, charge = pcall(function()
        return item:getCurrentUsesFloat()
    end)
    if not ok or type(charge) ~= "number" or charge ~= charge then
        return nil
    end
    return math.max(0.0, math.min(1.0, charge))
end

local function scaleDischarge(vehicle, part, item, before, multiplier)
    if before == nil or multiplier == DEFAULT_MULTIPLIER then
        return
    end

    local after = readCharge(item)
    if after == nil then
        return
    end

    local delta = after - before
    -- A positive change is vanilla charging (including alternator charging).
    -- Only an observed loss is multiplied. This avoids touching the vanilla
    -- charging path and avoids editing UseDelta on battery item definitions.
    if delta >= 0.0 then
        return
    end

    local adjusted = math.max(0.0, math.min(1.0, before + delta * multiplier))
    if math.abs(adjusted - after) < 0.0000001 then
        return
    end

    if type(item.setCurrentUsesFloat) ~= "function" then
        return
    end
    local writeOK = pcall(function()
        item:setCurrentUsesFloat(adjusted)
    end)
    if not writeOK then
        return
    end

    -- BaseVehicle exposes this part-level network update in B42. It informs
    -- connected clients of the authoritative server-side charge correction.
    if vehicle and type(vehicle.transmitPartUsedDelta) == "function" then
        pcall(function()
            vehicle:transmitPartUsedDelta(part)
        end)
    end
end

local function installBatteryCallback()
    if not isAuthoritativeProcess() then
        return
    end

    local vehicleCallbacks = Vehicles and Vehicles.Update
    if type(vehicleCallbacks) ~= "table" then
        return
    end

    local previous = vehicleCallbacks.Battery
    if type(previous) ~= "function" or previous == CBDM._installedBatteryCallback then
        return
    end

    local function wrappedBatteryUpdate(vehicle, part, elapsedMinutes, ...)
        local outermost = callbackDepth == 0
        callbackDepth = callbackDepth + 1

        local item
        local before
        local multiplier
        if outermost and isAuthoritativeProcess() then
            multiplier = getMultiplier()
            if multiplier ~= DEFAULT_MULTIPLIER then
                item = getBatteryItem(vehicle, part)
                before = readCharge(item)
            end
        end

        -- Retain the callback that existed immediately before this wrapper.
        -- A pcall here ensures callbackDepth is restored even if another mod's
        -- callback raises an error; the error is then rethrown, not swallowed.
        local result = { pcall(previous, vehicle, part, elapsedMinutes, ...) }
        callbackDepth = callbackDepth - 1
        if not result[1] then
            error(result[2], 0)
        end

        if outermost and item ~= nil and before ~= nil then
            scaleDischarge(vehicle, part, item, before, multiplier)
        end

        -- The vanilla callback's documented contract is void. Return the first
        -- result anyway for compatibility with mods that use a return value.
        return result[2]
    end

    CBDM._installedBatteryCallback = wrappedBatteryUpdate
    vehicleCallbacks.Battery = wrappedBatteryUpdate
end

-- Server/Vehicles/Vehicles.lua creates the documented callback before mod Lua
-- loads in normal B42 order. Retrying from OnTick handles mods/loaders that
-- install or replace that callback later. We only re-wrap when its identity
-- changes; this check itself does no per-vehicle work.
installBatteryCallback()
if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
    Events.OnTick.Add(installBatteryCallback)
end
