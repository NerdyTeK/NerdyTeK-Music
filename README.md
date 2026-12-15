<p align="center"><img src="docs/tek.png" width="96" alt="The TeK logo"></p>

<h1 align="center">NerdyTeK Music</h1>

<p align="center">▶ <a href="https://youtu.be/b1dP_FlbFqk"><b>Watch the 3-minute video of everything</b></a></p>
<p align="center">Shorts: <a href="https://youtube.com/shorts/s_lJos79LuA">The visualizer</a> · <a href="https://youtube.com/shorts/teu97bxVQNc">All three apps together</a> · <a href="https://youtube.com/shorts/zGj213O88WY">Music + Audio</a></p>

<p align="center">A small now-playing bar for Windows that floats on top of your game,<br>so you never have to tab out to skip a song.</p>

<p align="center"><a href="../../releases/latest"><b>Download the latest release</b></a> · made by TeK</p>

It drives the music player you already use, so your playlists stay where they are:

- **Apple Music** (the Microsoft Store app)
- **Spotify**
- **VLC**, with a one-click setup button

<p align="center"><img src="docs/img/bars.png" width="88%" alt="The Music bar, alone and with the other NerdyTeK bars linked under it"></p>

<p align="center"><sub>Pictures are drawn with example names. Yours will show your own.</sub></p>

## What it does

> **Want both apps?** NerdyTeK Music and NerdyTeK GoXLR come together in one download: [NerdyTeK Apps](https://github.com/NerdyTeK/NerdyTeK-Apps/releases/latest). Each works alone, and they link when both are running.

- **The bar:** the album cover, the song and artist, play / pause, previous, next, a volume button with a small slider for the player's own volume, and a line showing how far into the song you are. (Shuffle and repeat buttons can be switched on in the settings.) Song names too long for the bar scroll along.
- **Full screen with visuals:** the full screen button, `Ctrl+Alt+F`, a double-click on the cover or the TeK taskbar button fills the screen with the cover on a soft blurred copy of itself, the song and the time, and visuals that move with your music: bars, mirrored bars, a smooth wave, a ring round the cover, or calm. Pick the colors (yours, the cover's, rainbow), how lively, how smooth, how many bars, the glow, the brightness, floating light and more. Show the cover as it is, or as the label on a **record player** that turns while the music plays. Two speakers can bump with the bass, with **musical notes** floating out of them. `Esc` leaves it.
- **Its own taskbar button:** a TeK button on the taskbar (no PowerShell window). Click it for the full screen.
- **Hotkeys, if you want them (off until you turn them on in Settings > Player):** `Ctrl+Alt+P` play / pause, `Ctrl+Alt+←/→` previous / next, `Ctrl+Alt+↑/↓` volume, `Ctrl+Alt+M` show or hide the bar, `Ctrl+Alt+F` full screen, `Ctrl+Alt+Shift+arrows` move it.
- **Covers that always show:** when a player sends no cover or no song length, the bar can look them up in Apple's free iTunes search (you can turn that off).
- **Make it yours:** eight color themes or your own color, three sizes, how see-through it is, round or square corners, and an animated border (a glow that breathes with the music, a spinning color, or a rainbow).
- **A little dancer:** a dude with headphones, equalizer bars, the TeK logo, or your own picture, GIF or video. It moves while the music plays.
- **Help built in:** Settings > **How to use** shows every button and icon with one line on what it does.
- **Pairs with NerdyTeK GoXLR:** if you also run the NerdyTeK GoXLR mixer panel, its small bar can sit right under this one and move with it. Each app works fine alone.
- **Stays out of the way:** it can pop up when the song changes and hide when nothing is playing. Clicking it never takes the keyboard away from your game.

## Start it

1. Download `NerdyTeK-Music-….zip` from [Releases](../../releases/latest) and unzip it anywhere, for example your Desktop.
2. Double-click **Start NerdyTeK Music.cmd**.
3. Right-click the bar for settings, hide or close. There's also a TeK icon by the clock.

> [!IMPORTANT]
> **Run your game in Borderless Window or Windowed (Fullscreen) mode.** In exclusive Fullscreen the game draws over everything on the screen, including this bar and its full screen view.
> In World of Warcraft: **Options > Graphics > Display Mode > Windowed (Fullscreen)**. Most games call it *Borderless*, *Borderless Window* or *Windowed Fullscreen*.


Works on Windows 10 and 11 with the PowerShell that comes with Windows. Nothing to install.

## Is this safe?

Windows may warn about running a downloaded script. That's normal for any script, and this one is plain text you can open in Notepad and read. Here is everything it touches:

- **Your music player:** it reads what's playing through Windows' own media controls (the same ones behind the volume pop-up) and presses play, pause, next and previous there. For VLC it talks to VLC's web remote on your own PC (`127.0.0.1`), only if you turn it on.
- **The internet:** only Apple's public iTunes search (`itunes.apple.com`), only to find a missing cover or song length, and only the song's name and artist are sent. Turn it off in the settings and it never goes online.
- **Your files:** its settings and a log in `%APPDATA%\NerdyTeK`. If you choose them: a shortcut in your Startup folder ("Start with Windows"), and VLC's settings file when you press "Set up VLC for me" (a backup copy is kept next to it).
- **The sound:** only while the full screen is open, it listens to what your PC is playing (the way a screen recorder does) to move the visuals. Nothing is recorded, saved or sent.
- **Your keyboard:** nothing, unless you turn the hotkeys on. Then only the hotkeys listed above, registered the normal Windows way. It does not read anything else you type. Your keyboard's media keys work without them.

- **The player's volume:** the volume button and slider change only your music player's own volume, the same slider you'd find in Windows' Volume Mixer. No other program, device or Windows setting is changed.

It never touches the game: it doesn't read it, inject anything into it or press anything in it.

## Found a problem?

Open the settings and press **Report a problem**. It builds one block of text (app version, Windows version, your settings without the VLC password, and the last lines of the log; no Windows user name, no PC name). Nothing is sent by itself. Copy it and paste it into a new [issue](../../issues/new), with a line about what went wrong.

## License

© 2026 TeK (NerdyTeK). All rights reserved. Free to download, use and share as the original zip; not to be sold, or republished as someone else's, without permission. See [LICENSE.txt](LICENSE.txt).
Apple Music, Spotify and VLC are the trademarks of their owners; this app is not made or endorsed by any of them.
