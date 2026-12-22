NerdyTeK Music  v1.9.9                             made by TeK / NerdyTeK
==========================================================================
A small music bar that floats on top of World of Warcraft, so you never
have to tab out. It drives the player you already use - Spotify, Apple
Music (the PC app) or VLC - so your own playlists stay where they are.
A little dude with headphones dances on it while your music plays.

NEW IN 1.9.9
  - Fixed: the line that shows how far the song is stayed at the start.
    It moves along with the song now.
  - A new icon of its own, on the taskbar and by the clock.

NEW IN 1.9.8
  - Fixed: after your PC had been on for about 25 days, the bar could
    stop updating the song and time. It keeps going now.
  - Song titles in Japanese, Chinese and other alphabets no longer get
    mixed up when the cover is looked up.
  - Turning cover lookup off stops any lookup that was still waiting.
  - Songs and mixes longer than an hour show the hours (1:02:15).

NEW IN 1.9.7
  - Full screen: musical notes float up out of the two speakers, more of
    them on the beat. (Gear > Full screen: "Two speakers" shows the
    speakers, "Musical notes" turns the notes on or off.)
  - Full screen: "Show the cover as" can be the cover, like before, or a
    record player. The cover is the label on the record, the record turns
    while the music plays, and the arm moves in as the song goes on.

NEW IN 1.9.6
  - Full screen uses far less of your processor and graphics card, and
    stays smooth when you click on another window. It looks the same.

NEW IN 1.8
  - Covers no longer get mixed up when you skip songs: the cover is read
    again for a few seconds after a skip, so a late one still arrives.
  - A volume button on the bar (where shuffle was): click it for a clean slider (or scroll on it) to change
    the PLAYER's volume, click to mute. It is the same as the player's
    slider in Windows' Volume Mixer: the game and every other app (the
    GoXLR software, Discord...) are never touched. Full screen has a
    volume slider too (Up / Down arrows).
  - Shuffle and repeat are off the bar (the player does those). Gear >
    "Show the shuffle and repeat buttons" brings them back.
  - Full screen: hide the cover (just the song and the visuals), use your
    dancer GIF or picture as the background, two speakers that bump with
    the bass, a soft flash on big beats, and your dancer in the corner
    bouncing to the beat. All in gear > Full screen.

NEW IN 1.4
  - Covers from Apple Music show again (a mistake in 1.3 threw every one
    away just after it was read). When Apple Music sends no cover or no
    song length, the bar finds them in Apple's free iTunes search by the
    song's name and artist (gear > "Find missing covers and song lengths
    online" turns that off).
  - The line under the bar no longer vanishes. The bar keeps its own clock:
    it counts while the music plays, holds while it is paused, and only
    listens to the player when it says something new and believable. A
    little dot rides the end of the line.
  - Song names too long for the bar scroll along, wait, and come back.
  - A new song pops its cover in and slides its name in. Buttons squeeze
    when pressed.
  - Animated border (gear > MOTION): Glow (breathes while music plays),
    Spinning color, or Rainbow.
  - The settings window scrolls if your screen is not tall enough.

WHY IT IS NOT AN ADDON
  Blizzard does not let addons talk to other programs at all. So this is a
  tiny Windows program that sits ON TOP of the game window instead. It
  never touches the game, never reads it and never presses anything in it.
  Clicking the bar does not take the keyboard away from WoW.

START IT
  Double-click  "Start NerdyTeK Music.cmd".
  (Windows may ask once whether to run it: it is a plain PowerShell script
  you can open in Notepad and read.)
  To start it with Windows: gear > "Start with Windows".

IN WOW (AND OTHER GAMES)
  Run the game in Borderless Window / Windowed (Fullscreen) mode.
  Exclusive "Fullscreen" draws over everything, so neither the bar nor
  the full screen view could be seen.
  WoW: Game Menu > Options > Graphics > Display Mode: Windowed (Fullscreen).

THE BAR
  dancer | cover (your TeK logo when there is none) | player, song, artist | volume  prev  play  next | gear
  and a thin line under it for how far into the song you are (hover it
  for the time). If the player never says how long the song is, the line
  stays faint and full and the tooltip shows the time so far.
  - Drag it from anywhere that is not a button. It remembers the spot.
    Or Ctrl+Alt+Shift + arrow keys move it without the mouse.
  - It goes see-through when the mouse is not on it.
  - X on the bar closes it. Right-click the bar for a menu (settings,
    hide, move, close). There is also a NerdyTeK icon by the clock:
    click it to show / hide the bar, right-click it for the same menu.
  - The player it follows (Auto, Spotify, Apple Music, VLC) is in the
    gear. Auto follows whatever Windows says is playing - the Apple
    Music app from the Microsoft Store works that way.

FULL SCREEN WITH VISUALS
  Open it with the full screen button on the bar, Ctrl+Alt+F, a
  double-click on the cover, the TeK button on the taskbar, or the
  right-click menu. Esc, a double-click or Ctrl+Alt+F leaves it.
  Space plays / pauses, Left / Right go to the previous / next song.
  The cover, big, on a soft blurred copy of itself, with the song, the
  time and the buttons. The visuals follow the sound your PC is playing,
  from whichever speakers or headphones the music comes out of.
  The gear (top right) has every look, and changes show straight away:
    Look         bars, mirrored bars, a smooth wave, a ring round the
                 cover, or calm (only the glow and the light move)
    Colors      your color, the cover's color, rainbow, or your
                 color fading to white
    Sliders      how lively, snappy or silky, how many bars, the glow
                 round the cover, how bright the background is
    Switches     caps on the bars, floating light, the cover beating
                 with the bass, turning the ring, the background
                 drifting, the clock, the cover on / off, your GIF as
                 the background, speakers, musical notes, beat flash,
                 dancer corner
    Show the     the cover, or a record player with the cover as its
    cover as     label
  After three seconds without the mouse moving, the buttons and the
  pointer fade away. It covers the screen the bar is on.

THE TASKBAR
  NerdyTeK Music has its own TeK button on the taskbar (no PowerShell
  window). Click it to open or close the full screen. Right-click it >
  Close window closes NerdyTeK Music. The TeK icon by the clock does the
  rest (show / hide the bar, settings, close).

THE GEAR (SETTINGS) - everything is here, nothing needs typing
  Look        Theme: the same eight as the NerdyTeK addons (Horde,
              Alliance, Forsaken, Goblin, Void, Forest, Frost, Graphite)
              or "Player colors" (green for Spotify, red for Apple Music,
              orange for VLC). Size: small, normal, large.
              Who dances: the little dude, dancing bars, your animated
              TeK logo, YOUR OWN picture / GIF / short video (press
              "Choose my own..."), or nobody. It moves while music plays.
              How see-through it is. Cover, progress line, shuffle/repeat
              buttons on or off.
  Customize   Your own color (swatches, or type one like #FF8800) for
              the border, the dude, the bars and the progress line; how
              solid the background is; round, soft or square corners;
              the border on or off; the artist line on or off.
  Full screen Go full screen now, and every full screen look (see
              FULL SCREEN WITH VISUALS above).
  When        Pop up for 5 seconds when the song changes (even when you
              hid it), hide when nothing is playing, lock it in place.
  Where       Six buttons: top left / middle / right, bottom left /
              middle / right.
  Player      Which player it controls, hotkeys on or off, start with
              Windows.
  VLC         The web remote password (see below).
  Buttons     Open the log, open the settings folder, back to default,
              close NerdyTeK Music.

HOTKEYS (OFF unless you turn them on: Settings > Player. The buttons on
the bar and your keyboard's media keys work without them.)
  Ctrl+Alt+Space   play / pause   (Ctrl+Alt+P does the same - handy
                   when another program already uses Space)
  Ctrl+Alt+Right   next song            Ctrl+Alt+Left   previous song
  Ctrl+Alt+Up      volume up            Ctrl+Alt+Down   volume down
  Ctrl+Alt+M       hide / show the bar
  Ctrl+Alt+F       full screen with visuals (again to leave)
  Ctrl+Alt+Shift + arrows   move the bar
  (Volume is the Windows volume. If your keyboard has media keys, they
  work in the game too.)

VLC
  Plain VLC does not tell other programs whether it is paused, so the
  play / pause button cannot follow it. One click fixes that:
    gear > "Set up VLC for me", then close VLC and open it again.
  (It switches on VLC's own web remote with a password only your PC
  knows, and keeps a copy of VLC's settings file as
  vlcrc.nerdytek-backup.) After that, play / pause, shuffle, repeat
  and the progress line follow VLC exactly.

IF SOMETHING IS WRONG
  Gear > "Open the log", and attach that file to a GitHub issue.
  (It is %APPDATA%\NerdyTeK\music.log ; settings are music.json there.)

HELP INSIDE THE APP (1.9)
  Settings > How to use shows every button and icon with one line on what it does.

IF SOMETHING GOES WRONG (1.9)
  Settings > Report a problem builds one block of text: the app version, your Windows version, your
  settings (never the VLC password) and the last lines of the log. No Windows user name, no PC name.
  Nothing is sent by itself: you copy it, or save it to your Desktop, and send it in.

USING IT WITH NerdyTeK GoXLR (1.9)
  Each app works on its own. If you also run NerdyTeK GoXLR, its small mixer bar can sit right under this
  bar and move with it (that is a setting in NerdyTeK GoXLR). This app only writes where its bar is to
  %APPDATA%\NerdyTeK\music.bar.json so the other one can follow.
