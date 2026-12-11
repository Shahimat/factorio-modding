import assert from 'node:assert/strict';
import { test } from 'node:test';

import { FATAL_CLASSES, fatalClassOf, type FatalClass } from '../../src/fatal-lines.ts';

const HEALTHY_LINES = [
  '   0.000 Error SteamContextInterface.cpp:60: Steam API could not be initialized: Cannot create IPC pipe to Steam client process.  Steam is probably not running.',
  '   0.958 Error PlayerData.cpp:216: Failed to load player data: Unexpected character () at ?:1',
  '   0.907 Error PlayerData.cpp:254: Failed to load achievement data: Map version 0.0.0-0 cannot be loaded because it is lower than the minimum input version (1.0.0-0).',
  '   0.290 Info ModManager.cpp:455: FeatureFlag: expansion, expansion-shaders, freezing, quality, rail-bridges, segmented-units, space-travel, spoiling',
  '   0.341 Loading mod shm-orbital-logistics 0.1.1 (settings.lua)',
  '   0.851 Estimated VRAM usage for textures: 2909.69 MB (Atlases: 2809.87 MB, Textures: 99.82 MB)',
  '  25.791 Script @__shm-ui-test-engine__/scenario.lua:23: OL-PROBE age=168 G1 set character returned <error: Expected LuaEntity but non-object was provided.>',
  '  19.741 Script @__shm-ui-test-engine__/scenario.lua:451: PODS_ERROR probe stopped after 20 failed ticks',
  '  18.984 Script @__shm-orbital-logistics__/tests/ui/adapter.lua:40: OL_PERF slice saturated total=Duration: 0.071811ms',
  '  41.224 Script @__shm-ui-test-engine__/control.lua:13: SHM_UI_TEST {"type":"result","checks":[{"name":"reserve from planets: no invariant violation","expected":"","actual":""},{"name":"reserve from planets: no reservations left","expected":0,"actual":0}]}',
  // A failing test is reported by the protocol; its words are not a journal failure.
  '   8.239 Script @__shm-ui-test-engine__/spec-driver.lua:15: SHM_UI_TEST {"type":"test-end","id":"9","name":"Broken render › a failed render resets only its root and the next pass rebuilds the tree","checks":[{"name":"the error reaches the caller","passed":true,"detail":"expected false, actual false"}],"duration":12,"passed":true,"tick":33,"run_id":"run-Y16xkz-after","protocol":1}',
  '  14.501 Script @__shm-ui-test-engine__/spec-driver.lua:15: SHM_UI_TEST {"type":"test-end","id":"1","name":"Counter — native input и PNG","checks":[{"name":"execution","passed":false,"detail":"[e2e] click timed out after 180 ticks"}],"duration":181,"passed":false,"error":"[e2e] click timed out after 180 ticks","tick":212,"run_id":"run-lYOheN-after","protocol":1}',
  '   0.807 Script @__shm-ui-test-engine__/control.lua:6: ORBITAL_SAVE run-save-load-0yzPbP autosave verified',
  '  19.283 Info AppManagerStates.cpp:2131: Saving finished',
  '   0.807 Info RunTest.cpp:105: Test passed at tick 62',
  ' 179.982 Received SIGTERM, shutting down',
  ' 240.237 Quitting: signal.',
  '   0.637 Goodbye',
];

const FATAL_LINES: readonly (readonly [FatalClass, string])[] = [
  ['game-crash', 'Factorio crashed. Generating symbolized stacktrace, please wait ...'],
  ['game-crash', '   1.203 Error CrashHandler.cpp:616: Received 6'],
  ['game-crash', '   1.203 Error SDLWindow.cpp:191: SDL couldn\'t be initialized. SDL_Error: No available video device'],
  ['game-crash', '   1.168 Error ShaderOpenGL.cpp:15: Failed to create shader \'__core__/graphics/shaders/sprite.vert\'.'],
  ['mod-load', '   0.683 Error ModManager.cpp:1786: Error while loading gui-style prototype "shm_ol_board_count" (gui-style$textbox_style): Parent style not found: textfield.'],
  ['mod-load', '   0.860 Error Util.cpp:81: Mods failed to load and loading minimal mode failed. The mod error can be found in the log file.'],
  ['mod-load', 'Failed to load mods: Error while loading custom-input prototype "shm-ol-probe-linked" (custom-input): Key "key_sequence" not found in property tree at ROOT.custom-input.shm-ol-probe-linked'],
  ['mod-load', '   15.940 Error AppManagerStates.cpp:2736: shm-ui-test-engine 0.1.0 errored when running a required file.'],
  ['mod-handler', '  18.301 Script @__shm-orbital-logistics__/src/gui/events/on_gui_click.lua:13: OL-GUI-ERROR on_gui_click: Unknown filter type: accumulator'],
  ['mod-handler', '   16.216 Script @__shm-orbital-logistics__/control.lua:68: OL-MODEL-ERROR on_space_platform_changed_state: __shm-orbital-logistics__/prototypes/dispatcher.lua:344: attempt to call global \'read\' (a nil value)'],
  ['mod-handler', '   16.216 Script @__shm-orbital-logistics__/src/gui/tick.lua:29: OL-TICK-ERROR on_tick: attempt to index a nil value'],
  ['mod-handler', 'Error while running event shm-orbital-logistics::on_nth_tick(10)'],
  ['mod-handler', 'Error while running event shm-ui-test-engine::on_tick (ID 0)'],
  ['mod-handler', '   34.449 Error MainLoop.cpp:1509: Exception at tick 0: The mod Orbital Logistics (0.1.1) caused a non-recoverable error.'],
  ['mod-handler', '   19.594 Script @__shm-ui-test-engine__/scenario-driver.lua:144: SIM-TICK consumer shm-orbital-logistics failed: Error when running interface function shm-orbital-logistics.on_sim_tick: Gui element with name shm_ol_v2_from_1_1__nauvis already present in the parent element.'],
];

test('every failure class is recognized by the journal lines the game and the mod guards print', () => {
  for (const [fatalClass, line] of FATAL_LINES) assert.equal(fatalClassOf(line), fatalClass, line);
  assert.deepEqual(FATAL_LINES.map(([fatalClass]) => fatalClass).filter((fatalClass, index, all) => all.indexOf(fatalClass) === index).sort(), [...FATAL_CLASSES].sort());
});

test('lines of healthy and merely failing runs never pass for a journal failure', () => {
  for (const line of HEALTHY_LINES) assert.equal(fatalClassOf(line), undefined, line);
  for (const fragment of ['Failed to load player data', 'Info ModManager.cpp', 'OL-PROBE', 'PODS_ERROR', 'Failed to load achievement data']) {
    assert.equal(fatalClassOf(`   1.000 Script @__shm-ui-test-engine__/scenario.lua:40: ${fragment}: record kept`), undefined, fragment);
  }
});
