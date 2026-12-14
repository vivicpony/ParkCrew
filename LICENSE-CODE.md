# Park Crew: source code license

## Scope

The MIT License below applies only to original source code by Victor Polyakov in the files listed below, as published in commit `2d8c69bd3163d635cd49326e2b201bc3b2650402`. Third-party material, including any third-party code incorporated into those files, remains subject to its own terms. This notice does not grant rights to any such material.

The license does not cover any other repository material. In particular, it does not cover art, models, textures, audio, logos, the Park Crew name or other branding, design documents, reference materials, or Godot scene and resource files. No rights to these materials are granted by this notice. Unlisted files and future changes are not covered unless expressly licensed.

## MIT License

For this notice, the Software is limited to the source code defined above. No standalone documentation files are included.

Copyright (c) 2026 Victor Polyakov

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without
limitation the rights to use, copy, modify, merge, publish, distribute,
sublicense, and/or sell copies of the Software, and to permit persons to whom
the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Covered source files

- `core/identity/persistent_id_allocator.gd`
- `core/input/input_bootstrap.gd`
- `core/world/gdd_coordinates.gd`
- `core/world/tests/run_yaw_only_orientation_tests.gd`
- `core/world/yaw_only_orientation.gd`
- `gameplay/buildings/drink_kiosk.gd`
- `gameplay/buildings/drink_kiosk_counter.gd`
- `gameplay/buildings/drink_kiosk_definition.gd`
- `gameplay/buildings/toilet_block.gd`
- `gameplay/buildings/toilet_block_definition.gd`
- `gameplay/buildings/toilet_service_panel.gd`
- `gameplay/buildings/workshop_definition.gd`
- `gameplay/buildings/workshop_inventory.gd`
- `gameplay/buildings/workshop_pickup.gd`
- `gameplay/construction/buildable_definition.gd`
- `gameplay/construction/construction_manager.gd`
- `gameplay/construction/props/park_bench.gd`
- `gameplay/construction/props/park_trash_bin.gd`
- `gameplay/construction/props/powered_park_lamp.gd`
- `gameplay/construction/props/trash_bin_interaction.gd`
- `gameplay/day_cycle/day_schedule_definition.gd`
- `gameplay/day_cycle/game_phase_manager.gd`
- `gameplay/economy/daily_finance_ledger.gd`
- `gameplay/economy/park_economy.gd`
- `gameplay/economy/prototype_park_flow.gd`
- `gameplay/guests/guest_crowd_definition.gd`
- `gameplay/guests/guest_crowd_simulator.gd`
- `gameplay/interactions/interactable_3d.gd`
- `gameplay/interactions/spatial/interaction_action_definition.gd`
- `gameplay/interactions/spatial/interaction_feedback_definition.gd`
- `gameplay/interactions/spatial/interaction_feedback_phase_definition.gd`
- `gameplay/interactions/spatial/interaction_intent.gd`
- `gameplay/interactions/spatial/interaction_intent_outcome.gd`
- `gameplay/interactions/spatial/interaction_lifecycle.gd`
- `gameplay/interactions/spatial/interaction_lifecycle_event.gd`
- `gameplay/interactions/spatial/interaction_point_3d.gd`
- `gameplay/interactions/spatial/interaction_point_claim.gd`
- `gameplay/interactions/spatial/interaction_point_claim_registry.gd`
- `gameplay/interactions/spatial/interaction_prerequisite_definition.gd`
- `gameplay/interactions/spatial/interaction_procedure_definition.gd`
- `gameplay/interactions/spatial/interaction_procedure_step_definition.gd`
- `gameplay/interactions/spatial/interaction_revision.gd`
- `gameplay/interactions/spatial/interaction_transaction_ledger.gd`
- `gameplay/interactions/spatial/tests/activation_probe_interactable.gd`
- `gameplay/interactions/spatial/tests/legacy_hold_probe_interactable.gd`
- `gameplay/interactions/spatial/tests/run_spatial_interaction_tests.gd`
- `gameplay/objectives/vertical_slice_objective_manager.gd`
- `gameplay/player/player_controller.gd`
- `gameplay/player/player_movement_settings.gd`
- `gameplay/power/generator_control_panel.gd`
- `gameplay/power/park_power_grid.gd`
- `gameplay/power/power_consumer_definition.gd`
- `gameplay/power/powered_object_consumer.gd`
- `gameplay/rides/carousel/carousel_active_interaction.gd`
- `gameplay/rides/carousel/carousel_interaction_point.gd`
- `gameplay/rides/carousel/carousel_maintenance_controller.gd`
- `gameplay/rides/carousel/carousel_maintenance_definition.gd`
- `gameplay/rides/carousel/carousel_presentation_controller.gd`
- `gameplay/rides/carousel/tests/run_carousel_gate1_tests.gd`
- `gameplay/rides/ride_control_panel.gd`
- `gameplay/rides/ride_definition.gd`
- `gameplay/rides/ride_passenger_station.gd`
- `gameplay/rides/ride_state_extension.gd`
- `gameplay/rides/ride_state_machine.gd`
- `gameplay/staff/staff_balance_definition.gd`
- `gameplay/staff/staff_member.gd`
- `gameplay/upgrades/upgrade_manager.gd`
- `gameplay/vehicles/tests/run_utility_cart_network_test.gd`
- `gameplay/vehicles/tests/run_utility_cart_tests.gd`
- `gameplay/vehicles/utility_cart.gd`
- `gameplay/vehicles/utility_cart_definition.gd`
- `gameplay/vehicles/utility_cart_driver_seat.gd`
- `gameplay/vehicles/utility_cart_motion_model.gd`
- `gameplay/weather/weather_manager.gd`
- `main/main.gd`
- `multiplayer/network_session.gd`
- `multiplayer/park_operations_replicator.gd`
- `multiplayer/remote_player_avatar.gd`
- `multiplayer/remote_player_replicator.gd`
- `persistence/save_game_manager.gd`
- `persistence/save_migrations.gd`
- `persistence/save_repository.gd`
- `persistence/save_schema.gd`
- `tests/run_all.gd`
- `tests/save_integration_test.gd`
- `tests/service_power_test.gd`
- `tools/benchmark_gate1.gd`
- `tools/benchmark_gate1.ps1`
- `tools/blender/build_vertical_slice_assets.py`
- `tools/test_network.ps1`
- `tools/test_network_resilience.ps1`
- `tools/verify.ps1`
- `ui/hud/prototype_hud.gd`
