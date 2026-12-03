# Companion addons

Addons used alongside miniui. miniui stays light, so anything that needs a
large database, scanning or syncing is left to one of these. Unchecked
entries are needs with no addon picked yet.

## In use

- [x] Quest givers, objectives and turn-ins on the map → [Questie](https://www.curseforge.com/wow/addons/questie/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) (with [QuestieDB](https://www.curseforge.com/wow/addons/questiedb/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide))
- [x] Seamless world map → [OpenMap](https://www.curseforge.com/wow/addons/openmap/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide)
- [x] Loot browser: dungeons, raids, factions, professions → [NeedRoll](https://www.curseforge.com/wow/addons/needroll/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide)
- [x] Layer display and swapping → [LayerSwap](https://www.curseforge.com/wow/addons/layer/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide)
- [x] Lua error capture → BugGrabber + BugSack
- [x] Item upgrade value in tooltips → [Pawn](https://www.curseforge.com/wow/addons/pawn/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) (its scales also fill equipment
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
