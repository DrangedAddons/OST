# OST

WoW Forever addon. A music player for the game's own soundtrack: browse every music track in the client, keep favourites and playlists, and set rules for which playlist plays where and when in place of the zone's music.

`/ost` opens the window.

## Library

981 tracks, about 24 hours, read from the Forever client's files.

- **Soundtrack** lists them by where they come from: Forever's new zones, Forever's versions of the classic themes, the original zone, city and tavern music, events, login screens, and the tracks from later expansions that ship in the client.
- **Zones** lists what the game itself plays in each zone, dungeon, raid and battleground.
- **Search** filters across everything as you type.

Click a track to play from there. The star adds it to Favourites, `+` adds it to a playlist, and "Add all to..." adds the whole list.

## Playlists

Favourites is a playlist. Make as many more as you like, rename them, reorder tracks with `^` and `v`, take tracks out with `x`. Double-click a playlist to play it.

## Rules

A rule says: in this place, in this situation, do this.

- **Place**: a zone, a subzone, or nowhere in particular. "Use current" fills in where you're standing. A dungeon's name goes in Zone.
- **When**: any time, in combat, resting, mounted, on a flight path, swimming, stealthed, dead, indoors, in a group, in a dungeon, raid or battleground, by day or by night.
- **Do**: play a playlist (shuffled or in order), play nothing, or leave it to the game.

Rules are checked top to bottom and the first match wins, so a "Stormwind, in combat" rule goes above a plain "Stormwind" rule. A rule with nothing in Zone or Subzone and "Any time" replaces all of the game's music.

While a rule's playlist plays, the zone's own music stays off. When no rule matches you hear the zone's own music (see below). A change of rule has to hold for two seconds before the music switches (combat switches at once), and a rule you come back to carries on with its next track.

Anything you start by hand overrides the rules until it finishes or you press Stop. Stop on a rule's music holds that rule off until a different one has matched.

## Zone music and the track box

The game doesn't tell an addon which track its zone music is on. So when none of your rules is playing, OST plays the zone's own music itself: the same set of tracks the game uses for the place you're in (zone, subzone, or a named building such as an inn), the day or night half, the intro music some places have, and the game's 3 to 5 minutes of silence between tracks.

Because OST started the track, it knows its name. A small box fades in at the top left of the screen with the track and the place, stays a few seconds and fades out. The star in it adds the track to Favourites. Click the box to open the window; drag it to move it.

In the settings:

- when the box shows: for the zone's own music, for everything that plays, or never
- where: eight preset spots, or wherever you dragged it
- how long it stays and how big it is
- whether OST plays the zone's music at all, and whether it keeps the game's silences

What OST's version of the zone music can't match:

- A building or cave with no name of its own keeps the music of the place around it. The game may play something else in there.
- Music the server starts by script is covered while an OST track plays.
- Day and night switch at 6:00 and 18:00 server time, which may not be the game's own hour.

A rule with "Leave it to the game" keeps OST out of a place or situation altogether, zone music included. You hear exactly what the game plays there, without a name. Stop on a zone track does the same until you reach a place with different music.

## Commands

- `/ost` opens or closes the window
- `/ost play <playlist>` plays a playlist by name
- `/ost next`, `/ost prev`, `/ost stop`
- `/ost rules on` / `/ost rules off`
- `/ost box` shows the track box now
- `/ost config` opens the settings

## Limits

- The game has no pause or seek for music. There is stop, previous and next.
- Music plays on the game's music channel. If music is off in the sound options you hear nothing; the window says so and offers to turn it on.
- The game doesn't report when a track ends. OST times each track from its measured length and moves on.
- Zone and subzone names in rules have to match the game's text for your language.

## Rebuilding the track list

`Data.lua` is generated. After a patch that adds music:

```
python tools/build_data.py --refresh
```

It reads the installed client (which files exist, and each track's length), the community listfile for names (a 150 MB download into `tools/cache/`) and wago.tools' Forever tables for the zone and building music. `--game` points it at another install folder.

## Test

```
python tools/test/run.py <folder holding lupa>
```

Runs the addon against a mock of the frame API: queue, shuffle, pauses, playlists, the rule engine, zone mode and the track box. Layout and sound need checking in game.
