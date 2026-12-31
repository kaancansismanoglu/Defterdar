# Defterdar

![Defterdar](media/banner.png)

**Raid loot history for World of Warcraft: Forever.** Who got which item, when, in which raid and under which raid leader.

*Defterdar* was the treasurer and keeper of the books in the Ottoman Empire. This one keeps your guild's loot book.

[Türkçe README](README.tr.md)

## How it works

1. **Import your reserves.** Paste the softres.it export before the raid.
2. **Roll.** When loot drops, the raid leader opens the SR, MS or OS roll with one click and sees the valid rolls in order.
3. **It is in the book.** The item is logged with the player, date, raid and raid leader, and shared with the officers you added.

![Raid item history](media/screenshots/1-raid-history.png)

## Features

- **Automatic logging:** when you enter a raid, Defterdar asks if it should log it. Epic and better loot is then logged from chat. Reserved items and items on your own list are logged at any quality. You can turn logging off or ignore single items.
- **SR, MS and OS:** every record has a type. SR and MS are set automatically when the raid leader runs the roll in Defterdar. Otherwise a small window asks.
- **Soft reserves:** see who reserved a dropped item and who already got it before. Reserved drops can be announced by button or automatically.
- **Rolls:** a countdown (15 seconds by default), reservers only for SR, late and invalid rolls left out, tie rerolls, and the top three in raid chat. Several copies of an item are rolled one by one.
- **Disenchanting:** roll for the materials of an unwanted item, pick an enchanter from the raid, and both players are told by whisper. These items are not logged.
- **Master Loot:** give the item from the roll list after a confirmation.
- **SR losses and loot points:** see who rolled on a reserve and lost. An officer can give them +5 with one click. Points count on SR rolls from the next raid on, add up, and reset when the player wins an SR item.
- **Officer sync:** new, edited and deleted records are shared between the officers you choose.
- **Search and history:** search, raid and date filters, a summary per player and per raid, and previous winners in item tooltips.
- **Party Invite:** paste the result from your raffle site, see who is online, and invite or whisper players one by one. Nothing is sent without a click.
- **Demo mode:** try drops, rolls, SR losses and loot points alone in a made-up raid. Nothing is saved or sent.
- **Excel and Google Sheets export**, backup and restore.
- **English and Turkish**, Classic and Modern themes.

| Rolls and announcements | SR losses |
|---|---|
| ![Rolls](media/screenshots/2-rolls.png) | ![SR losses](media/screenshots/3-sr-losses.png) |
| **Loot points and raid summary** | **Player summary and tooltip** |
| ![Loot points](media/screenshots/4-loot-points.png) | ![Player summary](media/screenshots/5-player-and-tooltip.png) |
| **Settings** | **Modern theme** |
| ![Settings](media/screenshots/6-settings.png) | ![Modern theme](media/screenshots/7-modern-theme.png) |

*Images are previews drawn from the addon's own interface code with made-up players. Fonts look slightly different in the game.*

## Commands

| Command | What it does |
|---|---|
| `/defterdar` or `/dd` | Opens or closes the window, same as the minimap button |
| `/defterdar sr` | Opens the soft reserve import |
| `/defterdar party` | Opens Party Invite |
| `/defterdar loot` | Brings back the hidden loot and roll window |
| `/defterdar sync` | Syncs now |
| `/defterdar lider` | Lists the officers you sync with |
| `/defterdar lider ekle Name` | Adds an officer |
| `/defterdar lider sil Name` | Removes an officer |
| `/defterdar enchanter` | Lists the enchanters in your guild |
| `/defterdar aktar` | Copies the shared book from before 1.7.4 to this character |
| `/defterdar demo` | Demo mode: a made-up raid to try everything alone. Nothing is saved or sent |
| `/defterdar demo raid` | Demo: skips to the next raid, a week later |
| `/defterdar test` | Test mode: logs green and better loot anywhere, until you reload |

## Install

Install it from CurseForge, or copy the `Defterdar` folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart the game.

The addon starts in Turkish. To switch, open the window, click the gear icon and change **Dil** (language) to **English**.

## Sync and privacy

- Both officers must add each other, be in the same guild and be online at the same time.
- Only the guild rank named `Officer` and the ranks above it can sync.
- Records are sent as addon whispers, only to the officers on your list. Changes from the last 30 days are sent.
- Each character has its own book. Settings such as language and theme are shared.
- Everything is stored in the SavedVariables file on your own computer. The addon ships with no player data.
- Everyone who receives records keeps a copy. Roll announcements, including loot points, are public in raid chat.

## Change it for your guild

These values are at the top of `Defterdar/Defterdar.lua`. Everyone who syncs should use the same ones.

| Value | Meaning |
|---|---|
| `PUAN` | Points per lost SR roll, 0 turns points off |
| `OFFICER` | Lowest guild rank that can sync |
| `RAIDLER` | Raids in the raid filter |
| `MIN_KALITE` | Lowest item quality to log (4 = epic) |

Code comments are in Turkish.

## Contact

Found a bug or have an idea? Open an issue on [GitHub](https://github.com/kaancansismanoglu/Defterdar/issues) or message me on Discord: **kaenns**

## License

MIT, see [LICENSE](LICENSE).

Defterdar is an independent fan-made addon. It is not affiliated with or endorsed by Blizzard Entertainment, Gargul or softres.it. No Gargul code is included.
