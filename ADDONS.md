# Companion addons

Addons used alongside miniui. miniui stays light, so anything that needs a
large database, scanning or syncing is left to one of these. Unchecked
entries are needs with no addon picked yet.

## In use

- [x] Quest givers, objectives and turn-ins on the map → Questie (with QuestieDB)
- [x] Seamless world map → OpenMap
- [x] Loot browser: dungeons, raids, factions, professions → NeedRoll
- [x] Layer display and swapping → LayerSwap
- [x] Lua error capture → BugGrabber + BugSack
- [x] Item upgrade value in tooltips → Pawn (its scales also fill equipment
      sets with the best owned gear: a scale dropdown in the New Set dialog
      and refresh buttons on scale-named sets, `utility/gear.lua`)
- [x] Auction house scan and prices → Auctionator
- [x] Remaining DoT damage estimate → DoesItDie (drawn on miniui's target
      frame and nameplates through its API, `unitframes/dotprediction.lua`;
      turn its own display off in `/did`)

## Reference only

Installed but disabled: features miniui took over, kept to compare against.

- OneForAll: quality-of-life features (chat history, movable windows,
  tooltip lines, quest reward coin)
- MoveAny: movable Blizzard windows
- TipTac, PrettyTooltip, Leatrix Plus: unit tooltip rewrites
- Plater: nameplates
- AuraTimers: aura containers (`auras/procs.lua`)
- Prat: chat formatting
- EUI Damage Meters, Details, DamageReskins: damage meters
  (`meters/damagemeter.lua` draws its own over `C_DamageMeter`, like EUI)

Not needed: the standalone oUF (miniui embeds its own), AtlasBIStooltips
(Pawn covers upgrades).
