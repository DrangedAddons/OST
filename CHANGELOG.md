# Changelog

## 0.2.0

- Track box: a small box fades in when a track starts, with its name, the place, and a star that adds it to Favourites. Top left by default. Settings pick one of eight spots or let you drag it, and set how long it stays, its size, and whether it shows for zone music, everything, or never. `/ost box` shows it now.
- Zone music through OST: the game doesn't report which track its zone music is on, so with no rule playing OST now plays the zone's own tracks itself and can name them. It uses the game's music set for the zone, subzone or named building, day or night, with the place's intro music and the game's silences between tracks. Both parts can be turned off in the settings.
- The rule action "Leave the game's music" is now "Leave it to the game": OST stays out of that place entirely, zone music included.
- Next on a zone track gives another track of the zone. Stop on a zone track hands the place back to the game until the music set changes.
- The settings window has two columns: music, and the track box.

## 0.1.0

- First version.
- Library of the 981 music tracks in the WoW Forever client, by soundtrack folder or by the zone the game plays them in, with search.
- Player: play from any track, previous, next, stop, shuffle, repeat, an optional pause between tracks, and a music volume slider.
- Favourites and playlists.
- Rules: play a playlist, play nothing, or leave the game's music, by zone, subzone and situation (combat, resting, mounted, dungeon, time of day and more). The first matching rule wins.
- `/ost`, minimap button, settings window.
