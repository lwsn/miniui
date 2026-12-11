# TODO

## Unit frames

Built from the player/target style (`unitframes/style.lua`).

- [x] Pet
- [x] Target of target (a role corner on the target frame)
- [x] Focus
- [x] Party
- [x] Raid
- [x] Boss
- [x] Arena

## Upcoming areas

- [x] Tooltips
- [x] Nameplates
- [x] Chat

## Known gaps

Things dropped or deferred along the way.

- [ ] Action buttons: proc glow (spell activation overlay)
- [x] Action buttons: recharge swirl for abilities with charges
- [x] Action buttons: auto-attack flash
- [x] Player auras: weapon enchants (TemporaryEnchantFrame is left as Blizzard's)
- [ ] Minimap: queue status eye, mail and crafting-order indicators, calendar,
      instance difficulty (hidden with the cluster)
- [x] Vehicle override bars may show Blizzard's bar on top of ours
- [ ] Pet bar: confirm right-click autocast isn't blocked

## Auras

- [ ] Player and target: show only combat-relevant buffs and debuffs next to
      the frames
- [x] Missing buffs: my own self buffs that are down (`auras/missing.lua`)
- [ ] Missing buffs: raid buffs the group's comp can provide but I am lacking
- [ ] Party/raid: mini-bars for my combat-relevant buffs on each member
- [ ] Party/raid: indicator when a member is missing my buff(s)
- [ ] Party/raid: indicator when a member has a debuff I can dispel, or
      another (maybe raid-relevant) debuff

## Objective tracker

First pass (`tracker/`): Blizzard's tracker rebuilt with outlined text,
quests grouped by zone and sorted by distance, quest items on their own bar.

- [ ] Scenario: UI widgets (delve status, zone widgets), stage art, spell buttons
- [ ] Find-group (LFG eye) buttons on quests and scenarios
- [ ] Auto-track quests in the current zone (Kaliel's Tracker)
- [ ] "New" marker on recently accepted quests (SylingTracker)
- [ ] Animations, reward toasts and the bonus objective banner
