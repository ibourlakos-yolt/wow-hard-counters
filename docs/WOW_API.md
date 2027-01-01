# WoW API used by Hard Counters and Farmer (HC-5)

What the code actually calls, per file group. **Source of truth:** the `read_globals` lists in `.luacheckrc` here and
in each pack's (`packs/Farmer/.luacheckrc`, `packs/CharacterStats/.luacheckrc`, ...); lint fails on any game global not listed. When you add one there, add it here.
Behaviour verdicts live in [`api-surface.md`](api-surface.md); this file is the inventory.
Status: first in-game run read 2026-11-14 (outdoors only): Farmer's events and strings behave as expected, except
`MAIL_CLOSED`, which never fires; run 2's first session added dungeons (chat lines arrive). Verdicts per call are in [`api-surface.md`](api-surface.md). The LibGranaryDB adapter's own calls are verified: see
`../LibGranaryDB/docs/WOW_API.md`.

## Engine (`HardCounters/Core/`): only through `ns.wow` (`Core/WoW.lua`)

| API | Used for |
|---|---|
| `GetServerTime` | every stored timestamp (UTC epoch) |
| `GetTime`, `debugprofilestop` | active-time intervals, snapshot timing |
| `C_Timer.After`, `C_Timer.NewTicker` | the scheduler (the only polling path) |
| `issecretvalue` | the secret guard before any arithmetic or comparison |
| `geterrorhandler` | hand caught errors to BugSack without breaking the caller |
| `UnitGUID`, `UnitName`, `UnitClass`, `GetRealmName`, `UnitFactionGroup` (`"player"`) | LibGranaryDB entity |
| `GetBuildInfo`, `GetLocale`, `GetCurrentRegion` | report, reset-week fallback |
| `UnitIsAFK` | active time (secret-guarded: a secret flag counts as active) |
| `C_Map.GetBestMapForUnit`, `C_Map.GetMapInfo`, `Enum.UIMapType` | the zone key outdoors (0 when unknown; the zone text is no longer used, HC-25) |
| `IsInInstance`, `GetInstanceInfo` | the zone key inside instances: 100000 + instance ID (HC-13; the map API is nil there, run 3) |
| `InCombatLockdown` | diagnostics context |
| `C_AddOns.GetNumAddOns/GetAddOnInfo/IsAddOnLoaded` | opt-in addon list in `/hc report` |
| `C_EncodingUtil.SerializeCBOR/CompressString/EncodeBase64`, `Enum.CompressionMethod` | `/hc report` encoding |
| `hooksecurefunc` | hook sources (`RegisterSource` mode `"hook"`) |
| `GetCursorInfo`, `ClearCursor` | the item the cursor carries, dropped on a board (HC-34; ✅ probed 2026-11-18: `"item"`, id, link) |
| `C_Reputation.GetNumFactions`, `C_Reputation.GetFactionDataByIndex` | the faction picker's list (HC-34; ✅ probed 2026-11-18) |
| `C_Item.GetItemInfoInstant` (with a name) | an item name typed in "Other..." becomes its id (HC-47; ❓ on Forever, and only for items the client has seen) |
| `C_Item.GetItemInfo`, else the global `GetItemInfo` | the item picker (HC-119, 0.7.4-beta2): an item's name, icon and quality by id, nil until its data is loaded; with a name, the id out of the link it gives (❓ on Forever; signature: Blizzard UI source, forever branch) |
| `C_Item.GetItemInfoInstant` (with an id), else the global | the picker: the icon before the name loads, and whether a typed id is an item (HC-119; ❓; signature: Blizzard UI source, forever branch) |
| `C_Item.RequestLoadItemDataByID` | the picker: load an item's name (HC-119; ❓; Blizzard UI source, forever branch) |
| `C_Item.GetItemQualityColor`, else the global | the picker: an item's name in its quality colour (HC-119; ❓; Blizzard UI source, forever branch) |
| `C_Container.GetContainerNumSlots`, `.GetContainerItemInfo` (`itemID`, `stackCount`), `.GetContainerItemID` (each else its old global), `NUM_BAG_SLOTS` | the picker: what is in the bags, with counts (HC-119; ❓; Blizzard UI source, forever branch) |
| `GetInventoryItemID("player", 1 to 19)` | the picker: what the character wears (HC-119; ❓; called in Blizzard UI source, forever branch) |
| `ChatFrameUtil.InsertLink`, `ChatEdit_InsertLink` (post-hooks through `hooksecurefunc`, never called or replaced) | the picker: a Shift-click on an item (HC-119; ❓; the first in Blizzard UI source, forever branch; the second is an older name that may be missing) |
| `ChatFrameUtil.GetActiveWindow`, else `ChatEdit_GetActiveWindow` | is a chat box open: then the link went there (HC-119; ❓; the first in Blizzard UI source, forever branch) |
| `StackSplitFrame:Hide` | the stack split popup a Shift-click opens beside the picker (HC-119; ❓; Blizzard UI source, forever branch) |
| `C_SkillInfo.GetNumSkillLines`, `C_SkillInfo.GetSkillLineInfo`, `C_SkillInfo.GetSkillLineInfoByID` | the skill picker (`param.type = "skill"`, HC-71, 2026-11-24): the character's skill lines under their headers, and a line's name by id (✅ the functions exist and return line tables, CS-8 probe 2026-11-19; the picker's list itself ❓ until seen in game) |
| `UnitClass("player")` (class file name) | the New board dialog lists this character's class board first (HC-57, 2026-11-24) |
| `CreateFrame` (`Core/Events.lua`) | the one event frame |
| Events | `ADDON_LOADED`, `PLAYER_ENTERING_WORLD` (login vs reload), `PLAYER_LOGOUT`, `LOADING_SCREEN_ENABLED/DISABLED`, `PLAYER_FLAGS_CHANGED`, `ZONE_CHANGED`, `ZONE_CHANGED_NEW_AREA`, `ZONE_CHANGED_INDOORS` |

### Other addons' calls (`Core/Prices.lua`, auction prices, 0.7.3)

Not the game's: the public calls of auction addons the player may run, read at each call with `rawget(_G, name)`,
under `pcall`, every answer checked for type and secrecy (`docs/API.md` §4.3). None is needed. **✅ read** means the
call was read in the addon's own source (the copy on the test client, whose TOC lists 16001); ❓ means documentation
and public mirrors only (the survey of 2026-12-25), never run here. Diagnostics' probe "HC-116 price sources" says in a
saved file what each one answers.

| Addon | Calls | Status |
|---|---|---|
| Auctionator | `Auctionator.API.v1.GetAuctionPriceByItemID("HardCounters", itemID)`, `.GetAuctionPriceByItemLink("HardCounters", link)`, `.GetAuctionAgeByItemID`, `.GetAuctionAgeByItemLink` (days), `.RegisterForDBUpdate("HardCounters", fn)` | ✅ read: a caller id that is not a string throws, an item id that is not a number throws, no database yet answers nil. Never its `GetVendorPrice*`: that is what a merchant charges |
| TradeSkillMaster | `TSM_API.GetCustomPriceValue("dbmarket" \| "dbminbuyout", itemString)`, `TSM_API.ToItemString(link)` (else `"i:<itemID>"`) | ❓ throws on a bad item string; `nil, err` for no value |
| OribosExchange | `OEMarketInfo(link or itemID, t)` fills `t.market`, `t.region`, `t.days`; `OEMarketInfo(0)` is true once its data is loaded | ❓ `days` 251 and 252 are marks, not ages |
| Auctioneer (the Forever rewrite) | `Auctioneer:ItemKeyFromLink(link)`, `Auctioneer:Statistics(key)` → `stats["Stats:OverTime"]` or `stats[1]`, `:Best()` | ❓ the key must be a string (a number runs into an error there) |
| Auctioneer (the older suite) | `AucAdvanced.API.GetMarketValue(link or itemID)` | ❓ |
| auxForever | `AuxForeverAPI.IsReady()`, `.GetUsualPrice(link or itemID)`, `.GetLatestPrice(link or itemID)`: both `price, ageDays` | ❓ |

The global `GetAuctionBuyout` is never read: several addons overwrite it.

## UI (`HardCounters/UI/`)

`CreateFrame` (templates `UIPanelButtonTemplate`, `UIPanelCloseButton`, `UIPanelScrollFrameTemplate`), `UIParent`,
`UISpecialFrames`, `tinsert`, `DEFAULT_CHAT_FRAME`, `SlashCmdList`, `StaticPopupDialogs`, `StaticPopup_Show`,
`GameTooltip`, `C_Item.GetItemInfo` / `GetItemInfo`, `C_Item.RequestLoadItemDataByID`, `IsShiftKeyDown`, `GetCursorPosition` (which tile of a grid row was clicked; HC-30's Alt + right-click and its `IsAltKeyDown` / `MODIFIER_STATE_CHANGED` went with HC-41), the event `CURSOR_CHANGED` and the frame script `OnReceiveDrag` (an item dropped on a board, HC-34: the event fires on Forever, the drop is unseen), fonts
`GameFontNormal*`, `GameFontHighlight`, `GameFontHighlightSmall`, `GameFontDisableSmall`, `ChatFontNormal`; Ace3 (`AceDB`, `AceConfig`, `AceConfigDialog` →
Blizzard `Settings`), `LibDataBroker-1.1`.
The item picker (HC-119, 0.7.4-beta2: `UI/ItemPicker.lua`, `K.ItemSlot`; all ❓ on Forever, not seen in game). The
game's item, bag and Shift-click calls are in the Engine table above; these are the events and frame calls:

| API | Used for |
|---|---|
| Events `ITEM_DATA_LOAD_RESULT`, `GET_ITEM_INFO_RECEIVED` (registered in `pcall`) | an item's data has loaded: the open picker draws again, so its name shows (at most a few times a second) |
| `GameTooltip:SetItemByID` (through the kit's tooltip, called in `pcall`; ours alone without it) | the game's own tooltip for an item, on a suggestion and on the slot |
| `OnReceiveDrag` and `OnMouseUp` on our own frames and on an edit box; `OnReceiveDrag` and `OnClick` on buttons | an item let go of over the picker, or clicked onto it while the cursor carries it |
| `EditBox` scripts `OnArrowPressed`, `OnTabPressed`, and `SetAltArrowKeyMode(false)` when present | Down, Up and Tab move through the suggestions |

The colour picker and the game's own HUD (0.7.4, `Core/WoW.lua`: `W.canPickColor`, `W.pickColor`, `W.hudRects`; all ❓
on Forever until seen in game, each asked for with `rawget` and called in `pcall`):

| API | Used for |
|---|---|
| `ColorPickerFrame`: `SetupColorPickerAndShow(info)`, `GetColorRGB`, `GetColorAlpha` | a colour of the player's own for a board or a tile, where the client has the newer call |
| `ColorPickerFrame`: the fields `func`, `opacityFunc`, `cancelFunc`, `hasOpacity`, `opacity` (1 - alpha), `previousValues`, and `SetColorRGB` | the same on the older call shape |
| `OpacitySliderFrame:GetValue` | the opacity on the older call shape (1 - alpha) |
| `ShowUIPanel` (else `Show`) | opens the picker on the older call shape |
| `ColorPickerFrame`: `Hide`, `SetFrameStrata`, `SetClampedToScreen`, `Raise` | over our dialogs and menus, never off the screen |
| `UIParent` and HUD frames by global name: `IsVisible`, `GetRect`, `GetEffectiveScale` (`GetWidth`/`GetHeight` of `UIParent`) | what a new board should not land on: `PlayerFrame`, `TargetFrame`, `FocusFrame`, `PetFrame`, `PartyFrame`, `CompactRaidFrameContainer`, `MinimapCluster`, `MainMenuBar`, `MainActionBar`, `MultiBarBottomLeft`, `MultiBarBottomRight`, `MultiBarRight`, `MultiBarLeft`, `StanceBar`, `PetActionBar`, `MicroMenu`, `MicroButtonAndBagsBar`, `BagsBar`, `ChatFrame1`, `ObjectiveTrackerFrame`, `QuestWatchFrame`, `WatchFrame`, `BuffFrame`, `DebuffFrame`, `CastingBarFrame`, `PlayerCastingBarFrame`, `DurabilityFrame`, `UIWidgetTopCenterContainerFrame`; a missing one is skipped, and so is one over 60 % of the screen |

The quest log (`UI/Quests.lua`, a face of the Problems & Feedback tab; 2026-12-07, all ❓ until seen in game;
`ActiveQuestIcon` is also that tab's icon while a quest is accepted): the textures
`Interface\GossipFrame\AvailableQuestIcon` and `ActiveQuestIcon`, `Interface\RaidFrame\ReadyCheck-Ready`,
`Interface\QuestFrame\UI-QuestTitleHighlight` (`SetHighlightTexture`, `ADD`); the fonts `QuestTitleFont` and
`QuestFont` (read with `rawget`; `GameFontNormalLarge` and `GameFontHighlight` when missing); `SetDesaturated` and
`SetWordWrap` when present; `SetColorTexture` for the parchment (no game art).
Window host (`UI/Windows.lua`, every window and popup): frame `SetResizable`, `SetResizeBounds` (falls back to
`SetMinResize`/`SetMaxResize`), `StartSizing`, `StopMovingOrSizing`, `GetScale`/`SetScale`, `SetParent` +
`SetAllPoints` (content moves between its own frame and the shared frame's tab body), `SetFrameLevel`, the
`UI-ChatIM-SizeGrabber` textures, `UISpecialFrames` (Escape; entries added and removed as tabs change), `LockHighlight`
(the Ledger's selected period). Optional: `BlizzMoveAPI:RegisterAddOnFrames`, once per frame (read with `rawget`, called in
`pcall`; BlizzMove v3.8.8 is installed and lists Forever). ✅ Repeated registrations for one addon stick (run 2
evening: BlizzMove saved scales for both `HardCountersRunPanel` and `HardCountersMain`).
Panel chrome (2026-11-15, all ❓ until seen in game; each guarded, with a plain-frame fallback): `CreateFrame` with
`ButtonFrameTemplate` (children `Inset`, `CloseButton`, `NineSlice`, `PortraitContainer.portrait`,
`TitleContainer.TitleText`; methods `SetTitle`, `SetPortraitToAsset`), `ButtonFrameTemplate_HidePortrait`,
`SetToplevel`, `Raise`, `GetLeft`/`GetTop` (the grip re-anchors by the top-left corner before `StartSizing`).
Minimap button: `LibDBIcon-1.0` (minor 57; it lists Interface 16001), which uses `Minimap`, `GetMinimapShape` and the
addon compartment when present (`AddonCompartmentFrame:RegisterAddon`: the AddOns menu entry, HC-45; the menu
exists on Forever, user's screenshot 2026-11-18; our entry is ❓). Frame strata `LOW` for boards (HC-43).
The Hard Counters window's body (HC-69): a `ScrollFrame` with `SetScrollChild` / `SetVerticalScroll` /
`UpdateScrollChildRect` when present, a plain `Slider` (`SetOrientation`, `SetThumbTexture`, `SetMinMaxValues`,
`SetValueStep`, `SetObeyStepOnDrag` when present) as the scroll bar. Its list of tabs (0.7.2, `K.Rail`): plain
`Button`s in a second `ScrollFrame`, `EnableMouseWheel` while there is something to scroll, `SetParent` (a row moves
between the part that scrolls and the foot); no template. (The two strips of tabs until 0.7.1 used
`PanelTabButtonTemplate`, `LargeSideTabButtonTemplate` and `SetClampRectInsets`: the HC-65 probe below.) The browser
(`UI/Browser.lua`): `InputBoxTemplate`, plain frames and font strings.

## Diagnostics (`HardCounters_Diagnostics/`)

`CreateFrame`, `C_Timer`, `UIErrorsFrame`, `date`, `C_Map`. The probes read many more through `_G` lookups on
purpose (they test existence): see `Probes.lua` `FUNCS`, `EVENTS`, `STRINGS`. HC-42 (c), 2026-11-20: ❓
`EventRegistry:RegisterCallback("EditMode.Enter" / "EditMode.Exit")` and `EditModeManagerFrame:HookScript("OnShow" /
"OnHide")`, read through `_G` as well.

HC-65, 2026-11-23 (`/hc diag ui`, the window probe before the main-window rebuild, DESIGN §17.7; removed with
HC-69): ✅ in game the same day, all of them work; `GetFrameLevel` doesn't reflect a toplevel frame's raise order (both frames read 1):
`LargeSideTabButtonTemplate` (on Forever a `Frame` with `SidePanelTabButtonMixin`: `SetChecked`,
`SetFillToInterior`, `SetCustomOnMouseUpHandler`, `tooltipText`), `C_Texture.GetAtlasInfo("common-sidetab")`, an icon
texture on `PanelTabButtonTemplate` (`selectedTextX` / `deselectedTextX`, read by `PanelTemplates_SelectTab` /
`DeselectTab`), `SetClampRectInsets` / `GetClampRectInsets`, `IsToplevel`, `GetFrameLevel`, `GetChildren`, `GameTooltip`.

HC-119, 2026-12-28 (the item picker, 0.7.4-beta2; ❓ until a `/hc report` answers), read through `_G`: the picker's
calls in the Engine table above (types, counts, yes or no), `C_CVar.GetCVarBool("loadDeprecationFallbacks")` (else the
global `GetCVarBool`), `C_Item.IsItemDataCachedByID`, and the events `ITEM_DATA_LOAD_RESULT` and
`GET_ITEM_INFO_RECEIVED` for one item asked for once per load.
**Answered 2027-01-01** (a saved Diagnostics file, five runs on Forever, 12:21 to 16:26): `ChatFrameUtil.InsertLink`
and `ChatEdit_InsertLink` are both functions and not the same one (`loadDeprecationFallbacks` is on), with
`GetActiveWindow` under both names and `StackSplitFrame:Hide` ✅; `C_Container.GetContainerNumSlots` and
`GetContainerItemInfo` (`itemID`, `stackCount`: numbers) ✅, `NUM_BAG_SLOTS` a number; `GetItemInfoInstant(name)` and
`GetItemInfo(name)` both give the item for a name of something in the bags ✅; `RequestLoadItemDataByID` is answered
by `ITEM_DATA_LOAD_RESULT` after about 0.2 s, and **`GET_ITEM_INFO_RECEIVED` never came for it**. What a drop, a
Shift-click and the keys do in the picker itself is still ❓ (checklist 5.65 to 5.68).

CS-28, 2027-01-01 (gear score and item level sum, 0.7.4-beta2; ❓): "CS-28 item levels" reads what is worn through
`GetInventoryItemLink`, `GetItemInfo` and `GetDetailedItemLevelInfo` and gives counts only: slots filled of 17, a
two-hander or not, in how many slots the shown level differs from `GetItemInfo`'s, and the divisor the game's own
`GetAverageItemLevel` implies (17, or 16 with a two-hander, by the wiki: unproven on Forever).

Planned packs (2026-12-16, probes only, nothing built on them; all ❓ until a `/hc report` from Forever answers),
read through `_G` like the rest:
- AD-1 (Adventurer): `C_QuestLog.GetNumQuestLogEntries`, `.GetInfo`, `.GetQuestObjectives`, `.IsQuestFlaggedCompleted`,
  `.GetAllCompletedQuestIDs` (count only), `.GetQuestsOnMap` (count only), `.IsFailed`, `.IsComplete`; the legacy
  `GetNumQuestLogEntries`, `GetQuestLogTitle`, `GetNumQuestLeaderBoards`, `GetQuestLogLeaderBoard`;
  `C_SuperTrack.GetSuperTrackedQuestID`, `C_GossipInfo`; `GetStatistic`, `GetStatisticsCategoryList`,
  `GetComparisonStatistic`; the globals `Questie`, `QuestieLoader`, `LibQuestieDB` (type only). Events
  `QUEST_LOG_UPDATE`, `QUEST_LOG_CRITERIA_UPDATE`, `QUEST_WATCH_LIST_CHANGED`, `QUEST_DETAIL`, `UI_INFO_MESSAGE` (its
  message type counted), `SUPER_TRACKING_CHANGED`.
- SO-1 (Soldier): `GetPVPSessionStats`, `GetPVPYesterdayStats`, `GetPVPLifetimeStats`, `UnitHonor`, `UnitHonorMax`,
  `UnitPVPRank`, `UnitIsPVP`, `C_PvP.GetScoreInfo`, `C_DeathRecap.GetRecapEvents`, `CanInspect`, `NotifyInspect` (not
  called); a player target's `UnitGUID`, `UnitClass`, `UnitName`, `UnitLevel`, `UnitRace` (plain, secret or nil only),
  `UnitIsEnemy`, `C_Secrets.ShouldUnitIdentityBeSecret`. Events `PLAYER_PVP_KILLS_CHANGED`, `HONOR_XP_UPDATE`,
  `CHAT_MSG_COMBAT_HONOR_GAIN`, `PVP_MATCH_COMPLETE`, `PVP_MATCH_ACTIVE`, `UPDATE_BATTLEFIELD_STATUS`,
  `UPDATE_BATTLEFIELD_SCORE`, `INSPECT_READY`, `PLAYER_PVP_RANK_CHANGED`, `PARTY_KILL`, `UNIT_DIED` (the last two may
  be combat-log subevents only). Strings `DUEL_WINNER_KNOCKOUT`, `DUEL_WINNER_RETREAT`, `COMBATLOG_HONORGAIN`,
  `COMBATLOG_HONORAWARD`.
- AB-1 (Abilities): `C_SpellBook.GetSpellBookItemInfo`, `.GetNumSpellBookSkillLines`, `.GetSpellBookSkillLineInfo`,
  `.HasPetSpells`, `Enum.SpellBookSpellBank`, the legacy `GetSpellBookItemInfo`, `GetNumSpellTabs`, `GetSpellTabInfo`;
  `C_Spell.GetSpellInfo` / `GetSpellInfo`, `C_Spell.GetSpellPowerCost` / `GetSpellPowerCost`, `GetSpellSubtext`,
  `IsSpellBookItemLowRank`, `HasPetSpells`, `C_Spell.GetSpellCooldown` / `GetSpellCooldown`, `GetSpellCharges`,
  `UnitPower`; `C_DamageMeter` (function names, `IsDamageMeterAvailable`, `GetAvailableCombatSessions`: counts and
  field types). Unit events (player) `UNIT_SPELLCAST_START/STOP/FAILED/FAILED_QUIET/INTERRUPTED/DELAYED`,
  `UNIT_SPELLCAST_CHANNEL_START/STOP/UPDATE`, `UNIT_POWER_UPDATE`, `UNIT_PET`, and `UNIT_SPELLCAST_SUCCEEDED` for
  `"pet"` (`RegisterUnitEvent`); events `SPELL_UPDATE_COOLDOWN`, `SPELLS_CHANGED`.
- CD-1 (Countdowns): `GetItemCooldown`, `C_Container.GetItemCooldown`, `C_UnitAuras.GetAuraDuration`,
  `C_Spell.GetSpellCooldownDuration`, the frame methods `StatusBar:SetTimerDuration` and
  `Cooldown:SetCooldownFromDurationObject` (looked up on hidden frames, never called), `GetNumSavedInstances`,
  `GetSavedInstanceInfo`, `C_DateAndTime.GetSecondsUntilDailyReset`, `GetQuestResetTime`, `RequestRaidInfo` (not
  called), `C_Calendar`, `IsResting`, `GetInboxNumItems`, `MailFrame:IsShown`, `C_AuctionHouse.GetNumOwnedAuctions`,
  `GetNumAuctionItems`, `GetInventoryItemCount("player", 0)`, `GetInventorySlotInfo("AmmoSlot")`. Events
  `BAG_UPDATE_COOLDOWN`, `UPDATE_INSTANCE_INFO`, `MAIL_INBOX_UPDATE`, `PLAYER_UPDATE_RESTING`, `UPDATE_EXHAUSTION`,
  `UPDATE_PENDING_MAIL`.
- Farmer: `GetNumLootItems` with `GetLootSourceInfo(1)` (FM-5, types only); the auction addons' globals (FM-7 until
  0.7.2, "HC-116 price sources" since 0.7.3: "Other addons' calls" above; types, and how many of six common items have
  a price); `UI_ERROR_MESSAGE`'s message type counted (at most 60 values); event `CHAT_MSG_SKILL`; strings
  `ERR_SKILL_UP_SI`, `INSTANCE_RESET_SUCCESS`, `INSTANCE_RESET_FAILED`, `INSTANCE_RESET_FAILED_OFFLINE`,
  `INSTANCE_RESET_FAILED_ZONING`.

Since HC-42 the launcher (`UI/Broker.lua`) also reads `CreateFrame`, `UIParent` and `GetCursorPosition`: its
right-click menu opens at the cursor.

## Basics (`HardCounters/Basics/`, v2 M4)

| API | Used for |
|---|---|
| `GetMoney` | the money truth (diff), gold owned |
| `UnitXP`, `UnitXPMax`, `UnitLevel` | the XP truth (diff across one level-up); time to level; the Level reading (`hc:level`, 2026-11-24); Journey's End (`hc:ttcap`, 2026-12-19: XP left to the cap, later levels scaled by `UnitXPMax` against the Classic table) and which pocket a new character gets |
| `GetMaxPlayerLevel` (else `MAX_PLAYER_LEVEL`, else 60) | the level cap: Journey's End, the Journeyman's pocket (2026-12-19; nil-guarded, unprobed on Forever) |
| `GetXPExhaustion` | rested XP (probed in the Probes tab since v2 M0) |
| `GetTime`, `C_Timer.After` | the attributor timeout (5 s) |
| Events | `PLAYER_MONEY`, `PLAYER_XP_UPDATE`, `PLAYER_ENTERING_WORLD` (through `RegisterSource`); `PLAYER_LEVEL_UP` (the Level reading's `refresh`) |

## Farmer (`packs/Farmer/HardCounters_Farmer/`)

| API | Used for |
|---|---|
| `GetMoney` | (moved to Basics, v2 M4) |
| `UnitXP`, `UnitXPMax`, `UnitLevel` | (moved to Basics, v2 M4) |
| `C_Item.GetItemInfo` / `GetItemInfo` | quality and vendor price at loot time |
| `C_Item.GetItemInfoInstant` / `GetItemInfoInstant` | class and subclass (farm category) |
| `GetInboxInvoiceInfo` | auction-house income from mail (seller invoices) |
| `GetInboxHeaderInfo`, `GetSendMailMoney` | FM-16: the sender of mail whose money is taken, the amount on the send form (own characters' mail books under `alts`) |
| `C_Reputation.GetNumFactions`, `C_Reputation.GetFactionDataByIndex` | faction name → ID |
| `GetTime`, `C_Timer.After` | attribution windows |
| Global strings | `LOOT_ITEM_SELF(_MULTIPLE)`, `YOU_LOOT_MONEY`, `LOOT_MONEY_SPLIT`, `GOLD/SILVER/COPPER_AMOUNT`, `COMBATLOG_XPGAIN_FIRSTPERSON(_UNNAMED)`, `FACTION_STANDING_INCREASED` |
| Hooks | `RepairAllItems`, `TakeInboxMoney`, `AutoLootMailItem`, `SendMail` (post-hooks through `RegisterSource`) |
| Events | `PLAYER_MONEY`, `CHAT_MSG_MONEY`, `CHAT_MSG_LOOT`, `GET_ITEM_INFO_RECEIVED`, `PLAYER_XP_UPDATE`, `CHAT_MSG_COMBAT_XP_GAIN`, `QUEST_TURNED_IN`, `CHAT_MSG_COMBAT_FACTION_CHANGE`, `PLAYER_ENTERING_WORLD`, `PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE` (with `Enum.PlayerInteractionType`), `MERCHANT_SHOW/CLOSED`, `MAIL_SHOW/CLOSED`, `AUCTION_HOUSE_SHOW/CLOSED`, `TRAINER_SHOW/CLOSED`, `TAXIMAP_OPENED/CLOSED`, `TRADE_SHOW/CLOSED` |
| UI | `CreateFrame` (the Ledger's content; Hard Counters hosts the window), `SlashCmdList` (the `/hcf` alias) |

## Character Stats (`packs/CharacterStats/HardCounters_CharacterStats/`)

The calls added on 2026-11-24 (the pack's full list is the `read_globals` in `packs/CharacterStats/.luacheckrc`; the
earlier ones are not inventoried here yet). Each is guarded: a missing call gives no value. ✅ means it exists and
returns numbers out of combat in Diagnostics' CS-1 probes on Forever (2026-11-24); in combat a stat comes back
secret and the reading shows its last value (Character Stats DESIGN §5).

| API | Used for |
|---|---|
| `UnitDamage("player")` | Main-hand and Off-hand DPS: the average of the damage range over the speed (✅) |
| `UnitAttackSpeed("player")` | Main-hand and Off-hand speed, and the DPS above (✅) |
| `UnitRangedDamage("player")` | Ranged DPS and Ranged speed (✅) |
| `GetSpellPenetration` | Spell penetration (✅) |
| `UnitResistance("player", school)` | Resistance, one school picked (2 fire, 3 nature, 4 frost, 5 shadow, 6 arcane), the buffed total (✅; never secret, CS-1 run 3) |
| `GetInventoryItemDurability(slot)` | Lowest durability: slots 1 to 18, the lowest current / max in % (✅) |
| `GetAverageItemLevel` | Average item level: the equipped value, else the overall one (✅; never secret, CS-1 run 3) |
| `GetInventoryItemLink("player", slot)`, then `C_Item.GetItemInfo(link)` (else the global): quality, item level, equip location | Gear score and Item level sum (CS-28, 0.7.4-beta2): what is worn in the 17 slots that count (❓ for these three returns on Forever; the link itself ✅, the sheet reads it) |
| `C_Item.GetDetailedItemLevelInfo(link)` (else the global) | the item level an item's tooltip shows, before `GetItemInfo`'s (CS-28; ❓; listed for Forever on warcraft.wiki.gg) |
| Events | `UNIT_RANGEDDAMAGE`, `UPDATE_INVENTORY_DURABILITY` (refresh, with the pack's earlier stat events) |
