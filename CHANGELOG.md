# Changelog

## 1.7.6

**New**

- **DE button in the loot window.** When nobody needs an item, open a roll for its disenchant materials.
  - Press Give next to the winner to see the enchanters in your raid, then give the item to one of them. The game only shows professions of guild members, so pick anyone else from Whole raid.
  - The enchanter and the winner each get a whisper that says who has the item and who gets the materials.
  - `/dd enchanter` lists the enchanters in your guild.

**Changed**

- Disenchanted items are no longer logged. Older DE records stay until you delete them.

## 1.7.5

**New**

- **Defterdar now asks before logging a raid.** Logging is off by default. When you enter a raid instance with a raid group, a small window asks if this raid should be logged.
  - Your answer counts for that raid night. You are not asked again after a death or a reload.
  - Loot that drops before you answer is held and added if you press Yes.
  - Changed your mind? Right-click the minimap button, or use the Logging button in the main window.
  - To log every raid automatically as before, turn off "Ask about logging when entering a raid" in the settings.

**Fixed**

- With logging off, items that were already handed out stayed in the loot window.

**Important**

- The raid leader should press Yes. SR losses are only recorded by the raid leader's addon, so loot points depend on it.

## 1.7.4

**New**

- **Each character has its own loot book.** Records, loot points, raid leaders, the soft reserve list and the item lists are now kept per character, so nothing you do on an alt can change your raid book. Language, theme and other settings are still shared.
  - After the update, log in with the character you raid with and press Yes when asked to copy your old book. If you missed it, type `/dd aktar`. The old data is kept.

**Changed**

- **Much faster sync:** officers now compare a short summary first and send only the records that differ, instead of the whole history every time.
- New drops, edits and points go ahead of older records in the queue.
- Officers without the addon, or who have not added you, are no longer sent any records.

**Important**

- All officers should update. Sync still works with 1.7.3 and older, but at the old speed.
- Close the game completely before updating.

## 1.7.3

**New**

- **Always Logged Items:** a new list in the settings. Add the green and blue items you want to log by item ID, item link or Wowhead address. Several IDs can be added at once, separated by commas.
  - Epic items are logged as before. Green and blue items that are neither on this list nor reserved are still left out.
  - Items on the list also show up in the loot window, so you can open MS and OS rolls for them.
  - Copy list copies the IDs, so your officers can paste the same list.

**Fixed**

- A reserved item could be missed when the game had not loaded its data yet.

## 1.7.2

**New**

- **Party Invite:** the new Party Invite button or `/dd party` opens it. Copy the result from your raffle site and paste it in.
  - Shows who is online, offline or already in your group. Guild members, friends and group members update on their own. For anyone else, press Check.
  - Invite and Whisper buttons for each player. Nothing is sent without a click.
  - Shows whether an invite was declined, not answered, or the player is in another group.

**Changed**

- The buttons and filters in the main window moved slightly to make room for the new button.

## 1.7.1

**New**

- **Demo mode:** type `/dd demo` or use the button in the settings. It opens a made-up raid with drops, reserves, rolls, SR losses and loot points, so you can try everything alone. Nothing is saved or sent. `/dd demo raid` skips to the next raid.
- `/dd loot` brings back a hidden loot window.

**Changed**

- Closing the loot or roll window only hides it. Rolls keep running, and the window comes back when you open the corpse again.
- Starting a roll over again asks first when players have already rolled.

**Fixed**

- Turkish letters showed as boxes with some fonts. Plain letters are used when the font does not have them.

## 1.7.0

First public release.

- Automatic raid loot history with SR, MS, OS and DE types
- Soft reserve import from softres.it
- SR, MS and OS rolls with countdown, tie rerolls and result message
- Master Loot hand-out from the roll list
- SR losses and loot points
- Officer sync
- Player and raid summaries, item tooltips
- Excel / Google Sheets export, backup and restore
- English and Turkish, Classic and Modern themes
