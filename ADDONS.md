# Companion addons

Third-party addons used alongside my own (miniui, PawnSets). miniui stays light, so anything that needs a
large database, scanning or syncing is left to one of these. Unchecked
entries are needs with no addon picked yet.

Each addon links its CurseForge page, then other sources: GitHub releases
(a Forever build, downloadable with `gh release download`) or Wago.

## In use

- [x] Quest givers, objectives and turn-ins on the map → [Questie](https://www.curseforge.com/wow/addons/questie/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) (with [QuestieDB](https://www.curseforge.com/wow/addons/questiedb/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide)) · [GitHub](https://github.com/Questie/Questie/releases) (one zip with both)
- [x] Seamless world map → [OpenMap](https://www.curseforge.com/wow/addons/openmap/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) · [GitHub](https://github.com/openmap-world/openmap/releases)
- [x] Loot browser: dungeons, raids, factions, professions → [NeedRoll](https://www.curseforge.com/wow/addons/needroll/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) · [Wago](https://addons.wago.io/addons/needroll)
- [x] Group finder with filters → [LFG Forever](https://www.curseforge.com/wow/addons/lfg-forever/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) · [GitHub](https://github.com/Book-of-Medivh/LFGForever/releases)
- [x] Layer display and swapping → [LayerSwap](https://www.curseforge.com/wow/addons/layer/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) · [Wago](https://addons.wago.io/addons/layerswap)
- [x] Lua error capture → BugGrabber ([Wago](https://addons.wago.io/addons/buggrabber)) + BugSack
      ([GitHub](https://github.com/funkydude/BugSack/releases))
- [x] Item upgrade value in tooltips → [Pawn](https://www.curseforge.com/wow/addons/pawn/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide) · [Wago](https://addons.wago.io/addons/pawn) (its scales also fill equipment
      sets with the best owned gear: a scale dropdown in the New Set dialog
      and refresh buttons on scale-named sets, in `PawnSets/`; miniui's copy,
      `miniui/utility/gear.lua`, stands down when PawnSets is loaded)
- [x] Auction house scan and prices → Auctionator ([Wago](https://addons.wago.io/addons/auctionator))
- [x] Remaining DoT damage estimate → DoesItDie ([GitHub](https://github.com/swirllyman/DoesItDie/releases);
      drawn on miniui's target frame and nameplates through its API, `miniui/unitframes/dotprediction.lua`;
      turn its own display off in `/did`)

## Reference only

Installed but disabled: features miniui took over, kept to compare against.

- OneForAll: quality-of-life features (chat history, movable windows,
  tooltip lines, quest reward coin)
- MoveAny: movable Blizzard windows
- TipTac, PrettyTooltip, Leatrix Plus: unit tooltip rewrites
- Plater: nameplates
- AuraTimers: aura containers (`miniui/auras/procs.lua`)
- Prat: chat formatting
- EUI Damage Meters, Details, DamageReskins: damage meters
  (`miniui/meters/damagemeter.lua` draws its own over `C_DamageMeter`, like EUI)

Not needed: the standalone oUF (miniui embeds its own), AtlasBIStooltips
(Pawn covers upgrades).
