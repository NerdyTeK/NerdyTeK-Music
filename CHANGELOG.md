# What's new

## 2026-12-22: NerdyTeK Music 1.9.9

- **Fixed: the line that shows how far the song is stayed at the start.** It moves along with the song now.
- **A new icon of its own,** on the taskbar and by the clock.
- Your settings are kept.

## 2026-12-21: NerdyTeK Music 1.9.8

- **Fixed: the bar could stop after your PC had been on for about 25 days.** The song and time froze until you restarted the app. It keeps going now.
- Song titles in Japanese, Chinese and other alphabets no longer get mixed up when the cover is looked up, and a title with a broken character no longer trips the lookup.
- Turning cover lookup off stops any lookup that was still waiting.
- Songs and mixes longer than an hour show the hours (1:02:15).
- Your settings are kept.

## 2026-12-14: NerdyTeK Music 1.9.7

- **Much lighter full screen:** it now draws a steady 30 pictures a second and prepares the heavy parts once instead of on every picture. On our test PC it went from about one whole processor core to about a seventh of one, and from 6.8% to 2.6% of the graphics card. It looks the same.
- Full screen stays smooth when you click on another window, and it now tidies up its memory while it is open.
- **New: musical notes** float up out of the two speakers, more of them on the beat. (Settings > Full screen. Turn on "Two speakers" to see them.)
- **New: a record player.** Settings > Full screen > "Show the cover as". The cover is the label on the record, it turns while the music plays, and the arm moves in as the song goes on.
- A first start puts the bar at the top middle of the screen again (it had been landing in the top left corner).
- Your settings are kept.

## 2026-12-07: NerdyTeK Music 1.9.5

- Full screen no longer freezes for a moment every few seconds (the app looked up program names over and over; now it remembers them)
- Uses about a third of the memory it did (it now hands back memory it is not using)
- The bar's animations draw 30 times a second: same look, much less work for the graphics card

## 2026-12-06: NerdyTeK Music 1.9.4

- **Your settings can't be lost to a crash:** settings are saved to a temp file first and then swapped in. If the file is ever damaged, it's kept as a copy instead of being overwritten, so nothing is lost.
- **Remembers a bar on your left screen:** a bar on a screen to the left of (or above) your main screen used to jump back to the main screen every time Music started. It now stays where you put it.
- Sliders in Settings save once you let go, instead of many times a second while you drag.
- Settings are saved as UTF-8, so a picture path with any letters in it comes back the same.
- Your settings are kept.

## 2026-12-03: NerdyTeK Music 1.9.3

- Every label, tooltip and message now uses American spelling.
- Nothing else changed. Your settings are kept.

## 2026-12-03: NerdyTeK Music 1.9.2

- Bars linked under the Music bar (NerdyTeK GoXLR, NerdyTeK Audio) now move with it as you drag, instead of trailing behind. The bar says where it is the moment it moves.
- Fixed: a position that failed to save is tried again, so a linked bar can no longer be left a little out of place.

## 2026-12-03: NerdyTeK Music 1.9.1

- Hotkeys are now OFF unless you turn them on (Settings > Player). The buttons on the bar and your keyboard's media keys work without them, and the bar no longer takes Ctrl+Alt keys away from other programs.
- If you had them on, they are switched off once by this update. Turn them back on in Settings if you use them.

## 2026-12-03: NerdyTeK Music 1.9.0

- A volume button and a small slider on the bar for the player's own volume (click the button to mute). Nothing else on your PC changes.
- Settings > How to use: every button and icon explained.
- Settings > Report a problem: builds a report you can copy into a GitHub issue. Nothing is sent by itself.
- Full screen: hide the cover, use your own GIF or picture as the background, two speakers that bump with the bass, a soft flash on big beats, song name fades away when idle.
- Full screen visuals start on the speakers your music is really playing on (no more 2 second wait).
- Covers no longer get mixed up when you skip quickly.
- The taskbar icon loads properly.
- Can pair with NerdyTeK GoXLR: its small mixer bar sits right under this one.

## 2026-12-02: NerdyTeK Music 1.7

- Full screen looks: bars, mirrored bars, a smooth wave, a ring round the cover, or calm. Colors: yours, the cover's own color, rainbow, or fading to white.
- Sliders for how lively, snappy or silky, how many bars, the glow round the cover and the background brightness; switches for caps on the bars, floating light, the cover beating with the bass, turning the ring (now off by default), the drifting background and the clock. A gear on the full screen opens them, and changes show straight away.
- Smoother: the blurred background is made once per song instead of every frame, and the glow is a soft shape that only changes size, so the motion no longer stutters.
- No more short dashes along the bottom: bars only appear when there is something to show.
- The cover now shows on the bar when it is found online (the bar kept the TeK logo before).
- A full screen button on the bar, and the double-click on the cover works.
- Its own TeK button on the taskbar instead of a PowerShell window: click it for the full screen.
- The GitHub page says clearly: run your game in Borderless Window / Windowed (Fullscreen), exclusive Fullscreen covers everything.

## 2026-12-02: NerdyTeK Music 1.6

- The bars now listen to whichever speakers or headphones the music is actually coming out of, and switch by themselves when the sound moves. 1.5 only listened to the main output, the most likely reason the bars stayed flat.
- If a player hides its sound from other programs, the bars follow the volume instead of lying flat.
- Smooth everything: the full screen fades in and out, the cover grows into place, a new cover fades over the old one, the song name slides up, the background crossfades, and the progress line glides instead of stepping.
- New motion: the cover beats with the bass, falling caps on top of the bars, and soft specks of light that float up faster when the music is loud.
- No more cut-off purple dashes along the bottom: quiet bars disappear and the bars rise from a soft dark floor.

## 2026-12-01: NerdyTeK Music 1.5

- Full screen with visuals: Ctrl+Alt+F, double-click the cover, or right-click the bar. The cover big on a blurred copy of itself, the song, the time and the buttons.
- Three looks: bars along the bottom, a ring round the cover, or calm (only the glow moves). They follow the sound your PC is playing.
- The buttons and the pointer step aside after three seconds; Esc, a double-click or Ctrl+Alt+F leaves it. Space plays / pauses, Left / Right skip.
- Covers found online are now fetched at 600 x 600, so they stay sharp full screen.
