# Car Battery Drain Multiplier (Build 42)

A small, server-authoritative Project Zomboid Build 42 mod that scales the discharge delta produced by the vanilla server-side vehicle battery update callback. The single sandbox option ranges from **0.1× to 5.0×**, defaulting to **1.0×** (vanilla behavior).

- **Below 1.0:** the battery loses charge more slowly.
- **Above 1.0:** the battery loses charge more quickly.
- **Positive charge changes are never multiplied:** the mod leaves vanilla alternator charging alone.
- The mod does not edit vehicle scripts, item `UseDelta`, fuel consumption, vehicle part condition, or any vanilla files.

## Install

1. Copy the `Car-Battery-Drain-Multiplier` mod folder into your Project Zomboid user mods directory:
   - Windows: `%UserProfile%\\Zomboid\\mods\\`
   - Linux: `~/Zomboid/mods/`
   - macOS: `~/Zomboid/mods/`
2. Confirm the resulting layout includes `Car-Battery-Drain-Multiplier/42.0/mod.info`.
3. Enable **Car Battery Drain Multiplier** in the Mods menu. For multiplayer, enable it on the host/server and make sure clients have the same mod enabled/installed.
4. Start a new game or load an existing save. The mod does not require a new save.

For a dedicated server, put the mod folder where the server's Zomboid user directory scans local mods, then add this mod ID to the server's `Mods=` list:

```ini
Mods=CarBatteryDrainMultiplier
```

For hosted/co-op play, enable the mod in the host's mod list and select it for the save/server. As with other server mods, players joining need the mod available and enabled.

## Configure

In the Sandbox Settings, open the **Car Battery Drain Multiplier** page and set **Vehicle battery drain multiplier**:

| Value | Effect |
|---:|---|
| 0.1 | Ten percent of the vanilla discharge delta |
| 1.0 | Vanilla behavior (default) |
| 2.0 | Twice the vanilla discharge delta |
| 5.0 | Five times the vanilla discharge delta |

The setting is numeric, with minimum **0.1** and maximum **5.0**. The host or dedicated-server administrator chooses the sandbox value. The Build 42.23 runtime expects the sandbox file header as `VERSION = 1,` (including the trailing comma).

## Build 42 layout

```text
Car-Battery-Drain-Multiplier/
├── README.md
└── 42.0/
    ├── mod.info
    └── media/
        ├── sandbox-options.txt
        └── lua/
            ├── server/
            │   └── CarBatteryDrainMultiplier/
            │       └── Server.lua
            └── shared/
                └── Translate/
                    └── EN/
                        └── Sandbox.json
```

No poster or icon is required for this Lua-only mod; the optional `poster` and `icon` fields are intentionally omitted from `mod.info` rather than shipping a fake placeholder image.

## Multiplayer sync and compatibility

The code lives under `media/lua/server`, so a multiplayer client does not independently apply a local battery correction. It wraps the vanilla `Vehicles.Update.Battery(vehicle, part, elapsedMinutes)` callback on the authoritative server/host process, runs the previous callback, then adjusts only a measured negative change to the installed battery item's normalized current-use value. It calls the vehicle's `transmitPartUsedDelta(part)` after making a server-side correction so clients receive the authoritative battery value. Singleplayer also runs this server-side script path; a pure MP client is explicitly excluded as an additional safeguard.

The callback is **wrapped and chained**, not replaced with a new battery implementation. The wrapper preserves the existing callback, re-checks for later callback replacement, guards nil/missing/uninstalled battery cases and clamps both the sandbox value and resulting charge. It only modifies the `Battery` vehicle part and only scales a negative charge delta. It does not modify positive deltas, so alternator charging remains vanilla. The `1.0` default bypasses all charge correction. Mods that wrap this callback are composed through the wrapper; a mod that continually overwrites the callback without calling the existing one can still conflict, as it can with any shared Lua extension point.

## Known limitations / Build 42 verification note

The hook targets the documented vanilla **Lua** battery-part update callback (`Vehicles.Update.Battery`) rather than the Java vehicle update loop. It scales losses occurring inside that callback. Discrete charge deductions performed elsewhere in Java (for example, an engine-start attempt), or a third-party mod that directly changes battery charge outside this callback, are not multiplied by this implementation. It does not affect charging from the alternator or an external charger.

The current PZ API pages available during development identify Build 42.23.0 as current and document the `BaseVehicle` / `VehiclePart` accessors and `InventoryItem` current-use API. The detailed community Lua reference for `Vehicles.Update.Battery` was indexed for 42.20.3, not 42.23.0; the exact Lua callback is therefore a version-sensitive seam and should be rechecked against `media/lua/server/Vehicles/Vehicles.lua` shipped with each future game update. The proprietary Java implementation that performs discrete starter draw is not exposed as a documented Lua override point. This distinction is deliberate: no unsupported Java patching or client-side prediction is used.

## Test checklist

Use a test save with the same vehicle and a known installed battery, ideally starting at a mid-range charge. Check the battery's **remaining charge**, not its condition.

### Singleplayer

- Verify the option appears on the custom Sandbox Settings page, accepts 0.1–5.0, and defaults to 1.0.
- At 1.0, compare repeated battery-updating behavior with the mod disabled; there should be no additional correction.
- At a lower value (for example 0.5), test vanilla battery discharge while the engine is off and confirm it is slower.
- At a higher value (for example 2.0), test the same conditions and confirm it is faster.
- Leave the engine running and confirm alternator charge gain remains unchanged at all multipliers.
- Remove the battery, remove/uninstall the battery part, and test a vehicle with no battery: no Lua errors and no phantom charge changes.
- Test a depleted battery and a charge near full; charge must remain within 0–100% and never become negative or exceed full.
- Confirm fuel level and unrelated part condition do not change differently.

### Hosted co-op

- Set the value on the host, load a vehicle with an installed battery, and compare host and joining-client charge readings.
- Test 0.5 and 2.0 with the engine off; confirm there is a single authoritative adjustment rather than host/client double application.
- Run the engine to charge the battery and confirm both peers see normal alternator charging.
- Repeat missing-battery and uninstalled-battery cases and check both host and client logs for errors.

### Dedicated server

- Put the mod ID in `Mods=` and ensure the mod is loaded by the server and distributed to clients.
- Set the multiplier in the server sandbox configuration, restart, and verify the intended value is in effect.
- Test an unoccupied loaded vehicle as well as one occupied by a player, with the engine off and running.
- Confirm corrected charge is transmitted to clients, survives reconnect/reload, and is not applied twice.
- Check server logs with missing/uninstalled battery parts and at multiplier boundaries 0.1, 1.0, and 5.0.

## Research sources

Implementation was checked against the current B42 API documentation and the modding references available during development:

- [PZwiki Modding overview](https://pzwiki.net/wiki/Modding#Modding_guides) and [Modding guides category](https://pzwiki.net/wiki/Category:Modding_guides)
- [Sandbox options guide](https://pzwiki.net/wiki/Sandbox_options) and the current [ROOT-SandboxOptions schema](https://pz-wiki-modding.github.io/PZ-API-Docs/scripts/root_files/root_sandboxoptions.html), [double option schema](https://pz-wiki-modding.github.io/PZ-API-Docs/scripts/option/option_double.html)
- [B42 mod.info schema](https://pz-wiki-modding.github.io/PZ-API-Docs/scripts/root_files/root_modinfo.html) and [translation file formats](https://pz-wiki-modding.github.io/PZ-API-Docs/translations/translation_files.html)
- [Current Project Zomboid Java API: BaseVehicle](https://projectzomboid.com/modding/zombie/vehicles/BaseVehicle.html), [VehiclePart](https://projectzomboid.com/modding/zombie/vehicles/VehiclePart.html), and [InventoryItem](https://projectzomboid.com/modding/zombie/inventory/InventoryItem.html)
- [Vehicles Lua callback reference](https://demiurgequantified.github.io/ProjectZomboidLuaDocs/classVehicles_1_1Update.html) (indexed against B42.20.3; see version note above)

PZwiki currently lists 31 articles in the linked Modding Guides category. The accessible page renderer did not provide the body of every linked guide consistently, so this implementation does not claim that all 31 unrelated asset/UI guides were read in full. The vehicle callback detail is based on the Lua API reference; its version difference from current B42 is explicitly called out above rather than assuming all B41-era information is current.
