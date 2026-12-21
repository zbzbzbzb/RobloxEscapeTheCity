# Healing items are now consumed

**Change:** `HealthService.useHealingItem` returns false (no `Healing` attribute, no `HealingStarted`) when `InventoryService.countOf(player, itemName) < 1`. When a heal completes, it calls `InventoryService.consume(player, itemName, 1)` once. If that returns less than 1, no health is applied. Cancelled heals consume nothing. README updated (Health section, Loot containers line, removed the open question about consuming).

**Cycle check:** `grep HealthService InventoryService.luau` finds nothing, so there is no cycle. `HealthService` requires `InventoryService`, not the reverse.

**Known quirk:** the heal cooldown starts at heal start, so a heal that fails at consume still uses the cooldown.

**Not run:** nothing was run in Studio. See the lint note in the commit report.

## [HUMAN] Studio checklist
- [ ] Keys 4/5 with 0 bandages/medkits are refused (no heal bar, no `Healing` attribute).
- [ ] With 2 bandages, two heals leave 0; a third is refused.
- [ ] A heal cancelled by damage leaves the count unchanged.
