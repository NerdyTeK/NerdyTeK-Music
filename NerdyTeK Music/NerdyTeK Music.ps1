# NerdyTeK Music - a small music bar that floats on top of World of Warcraft (or anything else).
# Made by TeK / NerdyTeK.
#
# Plays nothing itself: it drives the player you already use - Spotify, Apple Music, or VLC - so your
# playlists stay where they are. Previous / play-pause / next, shuffle and repeat, what is playing, the cover,
# how far into the song you are, and hotkeys that work while the game has the keyboard:
#
#   Ctrl+Alt+Space   play / pause         Ctrl+Alt+Right   next          Ctrl+Alt+Left   previous
#   Ctrl+Alt+Up      volume up            Ctrl+Alt+Down    volume down   Ctrl+Alt+M      show / hide the bar
#   Ctrl+Alt+F       full screen with visuals (also: double-click the cover, or right-click the bar)
#
# The gear on the bar opens the settings: the same eight themes as the NerdyTeK addons (or the colors of
# the player you are using), size, see-through, cover, progress bar, shuffle/repeat buttons, pop-up when the
# song changes, hide when nothing plays, lock in place, where on screen, hotkeys, start with Windows, VLC.
#
# It never touches the game: it is its own little window. Clicking the bar does not take the keyboard away
# from WoW. Use WoW's "Windowed (Fullscreen)" display mode so the bar can sit on top of it.
#
# Settings and a log are kept in %APPDATA%\NerdyTeK\ (music.json, music.log).

$ErrorActionPreference = 'Stop'
$Dir = Join-Path $env:APPDATA 'NerdyTeK'
if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir | Out-Null }
$LogFile = Join-Path $Dir 'music.log'
$CfgFile = Join-Path $Dir 'music.json'
$Version = '1.9.9'
$MediaDir = Join-Path $PSScriptRoot 'Media'

function Log([string]$msg) {
    try { Add-Content -Path $LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $msg) } catch { }
}
Log "---- start $Version (PowerShell $($PSVersionTable.PSVersion))"

# (1.9) "Report a problem" and "How to use": the same helper file every NerdyTeK Windows app carries.
# If it is missing the bar still runs; those two buttons just say so.
$script:SharedOk = $false
try { . (Join-Path $PSScriptRoot 'NerdyTeK.Shared.ps1'); $script:SharedOk = $true } catch { Log "shared helpers not loaded: $($_.Exception.Message)" }
$ReportWhere = 'paste it into a new issue on GitHub (the button below opens that page)'
$ReportUrl = 'https://github.com/NerdyTeK/NerdyTeK-Music/issues/new'

# only one copy at a time
$mutex = New-Object System.Threading.Mutex($false, 'Local\NerdyTeKMusic')
$gotMutex = $false
# (an earlier copy that crashed leaves it "abandoned": WaitOne then throws, but this copy owns it now)
try { $gotMutex = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $gotMutex = $true }
if (-not $gotMutex) { Log 'already running - this copy exits'; exit }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms, System.Drawing
# (1.9.5) every animation here draws at most 30 times a second instead of WPF's 60: it looks the same and the bar
# costs the graphics card about half as much. It has to be set before the first animation exists.
try { [System.Windows.Media.Animation.Timeline]::DesiredFrameRateProperty.OverrideMetadata([System.Windows.Media.Animation.Timeline], (New-Object System.Windows.FrameworkPropertyMetadata ([object][int]30))) } catch { }

# --- settings --------------------------------------------------------------------------------------------
$Defaults = [ordered]@{
    x = -1; y = 40; source = 'auto'; vlcPassword = ''; vlcPort = 8080
    theme = 'horde'; size = 'normal'; idleOpacity = 0.6
    showCover = $true; showProgress = $true; showShuffle = $false; showVolume = $true
    popOnChange = $true; hideWhenIdle = $false; locked = $false; hotkeys = $false; hidden = $false; dancer = 'dude'; dancerFile = ''
    accent = ''; bgAlpha = 0.94; corners = 'round'; border = $true; showArtist = $true
    scrollTitle = $true; animations = $true; borderFx = 'none'; lookupCovers = $true
    fsViz = 'bars'; fsDrift = $true; fsColor = 'theme'; fsLively = 1.0; fsSmooth = 0.6; fsCount = 64; fsGlow = 1.0; fsBright = 0.55
    fsCaps = $true; fsDust = $true; fsBeat = $true; fsSpin = $false; fsClock = $true
    fsShowCover = $true; fsFadeText = $true; fsGifBg = $false; fsSpeakers = $false; fsFlash = $false; fsDancer = $false
    fsNotes = $true; fsCoverAs = 'cover'      # (1.9.7) notes out of the speakers; the cover as a picture or on a record player
}
# (1.9.4) Settings are written to a temp file first and then swapped in, so a crash or a full disk can never leave a
# half-written music.json. Another NerdyTeK app may be reading it at that moment, so the swap is tried again.
# Written as UTF-8, so a picture path with any letters in it comes back the same.
function Write-SafeFile([string]$path, [string]$text) {
    $tmp = "$path.tmp"
    [IO.File]::WriteAllText($tmp, $text, (New-Object Text.UTF8Encoding($true)))
    for ($i = 0; $i -lt 10; $i++) {
        try {
            if ([IO.File]::Exists($path)) { [IO.File]::Replace($tmp, $path, [NullString]::Value) } else { [IO.File]::Move($tmp, $path) }
            return
        } catch { if ($i -eq 9) { throw }; Start-Sleep -Milliseconds 30 }
    }
}
# A settings file that cannot be read is kept as music.json.bad-<date> before anything else is saved, so your
# settings are never lost to a damaged file: they can still be copied back by hand.
function Keep-BadFile([string]$path) {
    try { $bad = '{0}.bad-{1:yyyyMMdd-HHmmss}' -f $path, (Get-Date); Copy-Item -LiteralPath $path -Destination $bad; Log "kept the unreadable settings file as $bad" }
    catch { Log "could not keep the unreadable settings file: $_" }
}
$Cfg = New-Object psobject
foreach ($k in $Defaults.Keys) { $Cfg | Add-Member -NotePropertyName $k -NotePropertyValue $Defaults[$k] }
if (Test-Path $CfgFile) {
    try {
        $saved = Get-Content $CfgFile -Raw | ConvertFrom-Json
        if ($null -eq $saved -or $saved -isnot [System.Management.Automation.PSCustomObject]) { throw 'the file is empty or not settings' }
        foreach ($p in $saved.PSObject.Properties) { $Cfg | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force }
    } catch { Log "settings could not be read: $_"; Keep-BadFile $CfgFile }
}
if ([int]$(if ($Cfg.PSObject.Properties['cfgVersion']) { $Cfg.cfgVersion } else { 0 }) -lt 3) {
    $Cfg | Add-Member -NotePropertyName cfgVersion -NotePropertyValue 3 -Force
    $Cfg.source = 'auto'
}
# 1.8: shuffle and repeat are off the bar (TeK, 3 Dec 2026: the player does those). The setting can bring them back.
if ([int]$Cfg.cfgVersion -lt 4) {
    $Cfg.cfgVersion = 4
    $Cfg | Add-Member -NotePropertyName showShuffle -NotePropertyValue $false -Force
}
# 1.9.1: hotkeys are OFF unless you turn them on (TeK, 3 Dec 2026: "we dont need hotkeys ... people can click or
# use media keys"). They grabbed Ctrl+Alt keys from every other program, which is not a thing to do unasked.
if ([int]$Cfg.cfgVersion -lt 5) {
    $Cfg.cfgVersion = 5
    $Cfg | Add-Member -NotePropertyName hotkeys -NotePropertyValue $false -Force
}
function Save-Cfg {
    if ($script:SaveTimer) { $script:SaveTimer.Stop() }
    try { Write-SafeFile $CfgFile ($Cfg | ConvertTo-Json) } catch { Log "settings could not be saved: $_" }
}
# (1.9.4) a slider being dragged changes its value many times a second: save once, a moment after it stops moving
$script:SaveTimer = $null
function Save-CfgSoon {
    if (-not $script:SaveTimer) {
        $script:SaveTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:SaveTimer.Interval = [TimeSpan]::FromMilliseconds(600)
        $script:SaveTimer.Add_Tick({ Save-Cfg })
    }
    $script:SaveTimer.Stop(); $script:SaveTimer.Start()
}

# --- the bits of Windows that PowerShell cannot reach on its own -------------------------------------------
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class NtWin {
    // (perf) hand back to Windows the memory this app is holding but not using. Windows does the same by itself
    // when a game needs memory; this just does it before anyone has to ask.
    [DllImport("psapi.dll")] static extern bool EmptyWorkingSet(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    // (1.9.6) Windows slows down programs you are not looking at, which made the full screen stutter while a game was in
    // front. This asks for normal speed for this app only; nothing else on the PC changes.
    [StructLayout(LayoutKind.Sequential)] struct Throttle { public uint Version, Control, State; }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetProcessInformation(IntPtr h, int what, ref Throttle t, int size);
    public static bool FullSpeed() {
        try { var t = new Throttle(); t.Version = 1; t.Control = 1; t.State = 0; return SetProcessInformation(GetCurrentProcess(), 4, ref t, Marshal.SizeOf(typeof(Throttle))); }
        catch { return false; }
    }
    public static void Trim() { try { EmptyWorkingSet(GetCurrentProcess()); } catch { } }
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    public static void Key(byte vk) { keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero); }
    // its own name on the taskbar, so it gets its own button with the TeK icon instead of sitting under PowerShell
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    // a window that can be clicked without taking the keyboard from the game, and is not on the taskbar
    public static void NoActivate(IntPtr h) {
        int ex = GetWindowLong(h, -20);
        SetWindowLong(h, -20, ex | 0x08000000 | 0x00000080);
    }
}

// global hotkeys: a hidden window that hears WM_HOTKEY, on the same thread as the bar
public class NtHotkeys : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    public Action<int> OnPress;
    int count = 0;
    public NtHotkeys() { CreateHandle(new CreateParams()); }
    public bool Add(int id, uint mod, uint vk) { count = Math.Max(count, id); return RegisterHotKey(Handle, id, mod | 0x4000, vk); }
    public void Clear() { for (int i = 1; i <= count; i++) UnregisterHotKey(Handle, i); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x0312 && OnPress != null) { try { OnPress(m.WParam.ToInt32()); } catch { } }
        base.WndProc(ref m);
    }
    public void Dispose() { Clear(); DestroyHandle(); }
}
'@

try { $null = [NtWin]::SetCurrentProcessExplicitAppUserModelID('NerdyTeK.Music') } catch { }
if (-not [NtWin]::FullSpeed()) { Log 'could not opt out of background slow-down (the app still works)' }

# --- full screen visuals: the sound reader and the drawing are C# (Stage.cs, next to this file) -------------
# Compiled here, so there is nothing extra to install. If it cannot be compiled the full screen still works,
# just without bars: the reason is in the log.
$script:StageOk = $false
try {
    $cs = Join-Path $PSScriptRoot 'Stage.cs'
    $refs = @([System.Windows.Window].Assembly.Location, [System.Windows.UIElement].Assembly.Location,
              [System.Windows.DependencyObject].Assembly.Location, [System.Xaml.XamlSchemaContext].Assembly.Location,
              [System.Diagnostics.Stopwatch].Assembly.Location)
    Add-Type -TypeDefinition (Get-Content -LiteralPath $cs -Raw) -ReferencedAssemblies $refs -IgnoreWarnings
    $script:StageOk = $true
} catch { Log "full screen visuals not available (full screen still works, without bars): $_" }

# --- the player's volume (Volume.cs): ONLY the player's own entry in Windows' Volume Mixer ------------------
# Never the master volume, a device, a driver or any other app (the game, Discord, the GoXLR software).
# (1.8.2: it is part of Stage.cs. As its own file in 1.8 it clashed with the sound reader and switched BOTH off.)
$script:VolOk = $script:StageOk
$VolNames = @{ apple = @('AppleMusic', 'iTunes', 'AMP*'); spotify = @('Spotify'); vlc = @('vlc') }
$script:VolLogged = $false
function Vol-Names {
    $k = [string]$script:Kind
    if ($script:VolOk -and $VolNames.ContainsKey($k)) { return ,([string[]]$VolNames[$k]) }   # (the comma keeps a one-name list a list)
    return $null
}
function Vol-Get { $n = Vol-Names; if (-not $n) { return -1 }; try { return [double][NtStage.AppVolume]::Get($n) } catch { return -1 } }
function Vol-Set([double]$v) { $n = Vol-Names; if (-not $n) { return 0 }; try { return [NtStage.AppVolume]::Set($n, [single]$v) } catch { return 0 } }
function Vol-Muted { $n = Vol-Names; if (-not $n) { return $false }; try { return ([NtStage.AppVolume]::GetMute($n) -eq 1) } catch { return $false } }
$script:VolMsg = ''; $script:VolMsgUntil = 0; $script:VolLogAt = -5000
function Show-Vol {
    $v = Vol-Get
    $who = $Names[[string]$script:Kind]
    if ($v -lt 0) {
        $el.Vol.Content = [string][char]0xE767; $el.Vol.Opacity = 0.45
        $el.Vol.ToolTip = 'Player volume: start the music first (this player has no volume Windows can reach yet)'
        $script:VolMsg = "Can't reach $who's volume yet"
        if (-not $script:VolLogged -and $script:VolOk) {
            $script:VolLogged = $true
            try { Log ("volume: no mixer entry for '" + [string]$script:Kind + "'. Programs with one: " + [NtStage.AppVolume]::List() + $(if ([NtStage.AppVolume]::Error) { ' (' + [NtStage.AppVolume]::Error + ')' } else { '' })) } catch { Log "volume: $_" }
        }
        return -1
    }
    $muted = Vol-Muted
    $glyph = $(if ($muted -or $v -le 0.001) { 0xE74F } elseif ($v -lt 0.34) { 0xE993 } elseif ($v -lt 0.67) { 0xE994 } else { 0xE995 })
    $el.Vol.Content = [string][char]$glyph; $el.Vol.Opacity = 1.0
    $pct = [int][Math]::Round($v * 100)
    $el.Vol.ToolTip = "$who volume: $pct%$(if ($muted) { ' (muted)' } else { '' }). Click to mute; drag or scroll the little slider beside it. Only $who changes - not the game or anything else."
    $script:VolMsg = "$who volume  $pct%$(if ($muted) { '  (muted)' } else { '' })"
    if ($script:BarVol -and -not $script:BarVol.IsMouseCaptured) {
        VolSlider-Show $script:BarVol $v
        $script:BarVol.Tag.fill.Background = $el.Progress.Background
    }
    return $v
}

# --- themes: the same eight as the NerdyTeK addons, plus the colors of the player you are using ------------
#   bg, card (buttons), hover, accent (border, progress), gold (the small line), text, dim
$Themes = [ordered]@{
    horde    = @{ name = 'Horde';    bg = '#0F0D0D'; card = '#2A2223'; hover = '#662E2B'; accent = '#FF4D4D'; gold = '#FFD12E'; text = '#F5F0E6'; dim = '#B8ADA3' }
    alliance = @{ name = 'Alliance'; bg = '#0D0E13'; card = '#1F2433'; hover = '#334D80'; accent = '#5B9BFF'; gold = '#F5D166'; text = '#EDF2FC'; dim = '#ADB5C7' }
    forsaken = @{ name = 'Forsaken'; bg = '#0B0F0D'; card = '#1C2620'; hover = '#36613F'; accent = '#7AE06A'; gold = '#B8FF9E'; text = '#E6F7E6'; dim = '#A8C2AD' }
    goblin   = @{ name = 'Goblin';   bg = '#0F0E0A'; card = '#29251A'; hover = '#66591F'; accent = '#FFD633'; gold = '#FFD633'; text = '#FAF2D6'; dim = '#C7BD99' }
    void     = @{ name = 'Void';     bg = '#0F0B14'; card = '#241C30'; hover = '#5C388A'; accent = '#B37DFF'; gold = '#D6A8FF'; text = '#F2EBFC'; dim = '#BDADD1' }
    forest   = @{ name = 'Forest';   bg = '#0B110B'; card = '#1C281B'; hover = '#3D6B38'; accent = '#8FCB5A'; gold = '#DBEB73'; text = '#EDFAE0'; dim = '#B3C7A3' }
    frost    = @{ name = 'Frost';    bg = '#0B0F14'; card = '#1A2430'; hover = '#33638C'; accent = '#66C8FF'; gold = '#B3EBFF'; text = '#EDF7FF'; dim = '#ADC2D1' }
    graphite = @{ name = 'Graphite'; bg = '#121214'; card = '#25262B'; hover = '#575C6B'; accent = '#C8C8D2'; gold = '#E6E6F0'; text = '#F2F4FA'; dim = '#B3B5C2' }
    player   = @{ name = 'Player colors (changes with the player)' }
}
# the "player colors" theme: the accent follows whatever is playing
$PlayerAccent = @{ spotify = '#1ED760'; apple = '#FA2D48'; vlc = '#FF8800'; other = '#FFD12E' }
$Sizes = [ordered]@{ small = 0.85; normal = 1.0; large = 1.25 }
$Dancers = [ordered]@{ dude = 'The little dude'; bars = 'Dancing bars'; tek = 'My TeK logo (animated)'; mine = 'My own picture, GIF or video'; none = 'Nobody' }
$Corners = [ordered]@{ round = 18; soft = 10; square = 3 }
$StageVizes = [ordered]@{ bars = 'Bars along the bottom'; mirror = 'Mirrored bars (low notes in the middle)'; wave = 'A smooth wave'; ring = 'A ring round the cover'; calm = 'Calm (only the glow and the light move)' }
$StageCovers = [ordered]@{ cover = 'The cover'; vinyl = 'A record player (the cover is the label)' }
$StageColors = [ordered]@{ theme = 'My color (the theme)'; cover = 'The color of the cover'; rainbow = 'Rainbow'; white = 'My color fading to white' }
$BorderFxs = [ordered]@{ none = 'Off'; glow = 'Glow (pulses while music plays)'; spin = 'Spinning color'; rainbow = 'Rainbow' }
$Swatches = [ordered]@{ '' = 'Theme'; '#FF4D4D' = 'Red'; '#FF8A1F' = 'Orange'; '#FFD12E' = 'Gold'; '#5BE05B' = 'Green'; '#3FD6E0' = 'Cyan'; '#5B9BFF' = 'Blue'; '#B37DFF' = 'Purple'; '#FF6FB5' = 'Pink'; '#F2F2F2' = 'White' }

# --- the helper that talks to the players -----------------------------------------------------------------
# Everything that asks Windows' media controls or VLC something runs on its OWN thread. The bar only reads
# the answers. (1.2 asked from the bar's own thread: when Windows was slow to answer, the bar froze and
# stopped following play / pause until it was restarted.)
$Shared = [hashtable]::Synchronized(@{
    clock = [Diagnostics.Stopwatch]::StartNew()
    lookupGate = New-Object object
    lookupGeneration = 0
    lookupClient = $null
    stop = $false; source = [string]$Cfg.source; vlcPassword = [string]$Cfg.vlcPassword; vlcPort = [int]$Cfg.vlcPort
    logFile = $LogFile; state = $null; art = $null; lookup = [bool]$Cfg.lookupCovers; extra = $null
    cmds = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
})
$WorkerScript = @'
$ErrorActionPreference = 'Stop'
function WLog([string]$m) { try { Add-Content -Path $Shared.logFile -Value ("{0:yyyy-MM-dd HH:mm:ss}  [player] {1}" -f (Get-Date), $m) } catch { } }
$script:Smtc = $null
$script:AsTaskOp = $null
function Await($op, [Type]$type, [int]$ms = 3000) {
    $t = $script:AsTaskOp.MakeGenericMethod($type).Invoke($null, @($op))
    if (-not $t.Wait($ms)) { throw 'Windows did not answer in time' }
    $t.Result
}
function Init-Smtc {
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
        $null = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]
        $script:AsTaskOp = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $script:Smtc = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
        WLog 'Windows media controls: ready'
    } catch { WLog "Windows media controls not available: $_"; $script:Smtc = $null }
}
function Kind-Of([string]$appId) {
    $a = $appId.ToLower()
    if ($a -like '*spotify*') { return 'spotify' }
    if ($a -like '*applemusic*' -or $a -like '*itunes*' -or $a -like '*appleinc*') { return 'apple' }
    if ($a -like '*vlc*') { return 'vlc' }
    return 'other'
}
function Get-Sessions {
    $list = @()
    if ($script:Smtc) { foreach ($x in $script:Smtc.GetSessions()) { $list += [pscustomobject]@{ kind = (Kind-Of $x.SourceAppUserModelId); session = $x } } }
    ,$list
}
function Vlc-Running { [bool](Get-Process -Name vlc -ErrorAction SilentlyContinue) }
function Vlc-Web([string]$query) {
    if (-not $Shared.vlcPassword) { return $null }
    $pair = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(':' + $Shared.vlcPassword))
    $url = "http://127.0.0.1:$($Shared.vlcPort)/requests/status.json" + $(if ($query) { "?$query" } else { '' })
    try { Invoke-RestMethod -Uri $url -Headers @{ Authorization = "Basic $pair" } -TimeoutSec 2 } catch { $null }
}
# which player: the one you picked, or (Auto) whatever Windows says is playing
function Pick {
    $all = Get-Sessions
    $want = [string]$Shared.source
    if ($want -ne 'auto') {
        foreach ($x in $all) { if ($x.kind -eq $want) { return $x } }
        if ($want -eq 'vlc' -and (Vlc-Running)) { return [pscustomobject]@{ kind = 'vlc'; session = $null } }
        # the player you picked is not open: rather than show nothing, follow whatever IS playing
    }
    if ($script:Smtc) {
        $cur = $script:Smtc.GetCurrentSession()
        if ($cur) { return [pscustomobject]@{ kind = (Kind-Of $cur.SourceAppUserModelId); session = $cur } }
    }
    if ($all.Count -gt 0) { return $all[0] }
    if (Vlc-Running) { return [pscustomobject]@{ kind = 'vlc'; session = $null } }
    $null
}
function Read-Art($props) {
    if (-not $props.Thumbnail) { return $null }
    $ras = Await ($props.Thumbnail.OpenReadAsync()) ([Windows.Storage.Streams.IRandomAccessStreamWithContentType])
    try {
        $size = [uint32]$ras.Size
        if ($size -eq 0 -or $size -gt 8000000) { return $null }
        $reader = [Windows.Storage.Streams.DataReader]::new($ras.GetInputStreamAt(0))
        $null = Await ($reader.LoadAsync($size)) ([uint32])
        $bytes = New-Object byte[] $size
        $reader.ReadBytes($bytes)
        # (1.3 called Dispose() here: Windows' stream objects do not have it in PowerShell, and the error
        # threw away every cover just after it was read)
        try { $null = $reader.DetachStream() } catch { }
        return ,$bytes
    } finally { try { $ras.Close() } catch { } }
}

# --- covers and song lengths the player does not give: Apple's public music search ------------------------
# Apple Music's Windows app often hands Windows no cover and no song length. When that happens (and the
# setting is on) the song's name and artist are looked up in Apple's free iTunes search - the same catalog
# Apple Music uses - and the cover and length from there are used. Asked once per song, without waiting:
# the bar keeps following play / pause while the answer comes.
$script:Http = $null
$script:Look = $null
$script:LookCache = @{}
$script:LookWarned = $false
function Init-Http {
    try {
        Add-Type -AssemblyName System.Net.Http
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $script:Http = New-Object System.Net.Http.HttpClient
        $script:Http.Timeout = [TimeSpan]::FromSeconds(8)
        $null = $script:Http.DefaultRequestHeaders.UserAgent.TryParseAdd('NerdyTeKMusic/1.4')
    } catch { WLog "online lookup not available: $_"; $script:Http = $null }
}
function Plain([string]$t) {
    # (Dec 21) a broken character in a title makes Normalize() throw; fall back to the plain text
    try { $t = $t.Normalize() } catch { }
    $t = $t.ToLowerInvariant()
    $t = [regex]::Replace($t, '\s*[\(\[][^\)\]]*[\)\]]', '')
    [regex]::Replace($t, '[^\p{L}\p{M}\p{Nd}]', '')
}
function Start-Lookup([string]$key, [string]$title, [string]$artist, [bool]$needArt, [bool]$needLen) {
    if (-not $Shared.lookup -or -not $title -or -not (Plain $title)) { return }
    $generation = $Shared.lookupGeneration
    if ($script:LookCache.ContainsKey($key)) {
        $c = $script:LookCache[$key]
        if ($needArt -and $c.bytes) { $Shared.art = @{ key = $key; bytes = $c.bytes; online = $true; sig = 'online:' + $c.bytes.Length } }
        $Shared.extra = @{ key = $key; len = $c.len }
        return
    }
    if (-not $script:Http) { Init-Http }
    if (-not $script:Http) { return }
    # Apple Music writes "Artist - Album" (with a long dash) in the artist field: the artist is the first part
    $who = ($artist -split [string][char]0x2014)[0]
    $who = ($who -split ' - ')[0].Trim()
    $term = [Uri]::EscapeDataString(("$title $who").Trim())
    $url = "https://itunes.apple.com/search?media=music&entity=song&limit=8&term=$term"
    try {
        [Threading.Monitor]::Enter($Shared.lookupGate)
        try {
            if (-not $Shared.lookup -or $generation -ne $Shared.lookupGeneration -or $Shared.stop) { return }
            $Shared.lookupClient = $script:Http
            $script:Look = @{ generation = $generation; key = $key; title = $title; who = $who; stage = 'search'; needArt = $needArt; needLen = $needLen
                              task = $script:Http.GetStringAsync($url); started = $Shared.clock.ElapsedMilliseconds }
        } finally { [Threading.Monitor]::Exit($Shared.lookupGate) }
    } catch { WLog "lookup: $_"; $script:Look = $null }
}
function Step-Lookup {
    if (-not $script:Look) { return }
    [Threading.Monitor]::Enter($Shared.lookupGate)
    try {
        if (-not $Shared.lookup -or $Shared.stop -or $script:Look.generation -ne $Shared.lookupGeneration -or $script:Look.key -ne $script:LastKey) {
            $script:Look = $null
            return
        }
        Complete-Lookup
    } finally { [Threading.Monitor]::Exit($Shared.lookupGate) }
}
function Complete-Lookup {
    $L = $script:Look
    if (-not $L) { return }
    if (-not $L.task.IsCompleted) {
        if ($Shared.clock.ElapsedMilliseconds - $L.started -gt 12000) { $script:Look = $null }
        return
    }
    if ($L.task.IsFaulted -or $L.task.IsCanceled) {
        if (-not $script:LookWarned) { $script:LookWarned = $true; WLog "online cover lookup failed (no internet, or blocked): $($L.task.Exception.InnerException.Message)" }
        $script:LookCache[$L.key] = @{ len = 0; bytes = $null }
        $script:Look = $null
        return
    }
    if ($L.stage -eq 'search') {
        $pick = $null
        try {
            $res = ($L.task.Result | ConvertFrom-Json).results
            $want = Plain $L.title; $wantWho = Plain $L.who
            foreach ($r in $res) {
                if (-not $want -or (Plain ([string]$r.trackName)) -cne $want) { continue }
                $candidate = Plain ([string]$r.artistName)
                if (-not $wantWho -or ($candidate -and ($candidate.Contains($wantWho) -or $wantWho.Contains($candidate)))) { $pick = $r; break }
            }
            if ($want -and -not $pick) { foreach ($r in $res) { if ((Plain ([string]$r.trackName)) -eq $want) { $pick = $r; break } } }
        } catch { WLog "lookup answer: $_" }
        $len = $(if ($pick -and $pick.trackTimeMillis) { [double]$pick.trackTimeMillis / 1000.0 } else { 0 })
        $script:LookCache[$L.key] = @{ len = $len; bytes = $null }
        $Shared.extra = @{ key = $L.key; len = $len }
        if ($pick -and $L.needArt -and $pick.artworkUrl100) {
            $art = ([string]$pick.artworkUrl100) -replace '100x100bb', '600x600bb'
            try { $L.task = $script:Http.GetByteArrayAsync($art); $L.stage = 'art'; $L.started = $Shared.clock.ElapsedMilliseconds; return } catch { }
        }
        $script:Look = $null
        return
    }
    if ($L.stage -eq 'art') {
        $bytes = $L.task.Result
        if ($bytes -and $bytes.Length -gt 0) {
            $script:LookCache[$L.key].bytes = $bytes
            # only if that song is still the one playing and the player has not sent its own cover since
            if ($script:LastKey -eq $L.key -and (-not $Shared.art -or $Shared.art.key -ne $L.key -or -not $Shared.art.bytes)) {
                $Shared.art = @{ key = $L.key; bytes = $bytes; online = $true; sig = 'online:' + $bytes.Length }
            }
        }
        if ($script:LookCache.Count -gt 300) { $script:LookCache = @{} }
        $script:Look = $null
    }
}
$script:LastKey = $null
# a short fingerprint of a cover, to tell two covers apart cheaply
function Art-Sig($b) {
    if (-not $b -or $b.Length -eq 0) { return '' }
    $h = [long]0
    for ($i = 0; $i -lt $b.Length; $i += 211) { $h = ($h * 31 + [long]$b[$i]) % 1000000007 }
    return ([string]$b.Length + ':' + [string]$h)
}
$script:PrevSig = ''; $script:CurSig = ''; $script:ArtAt = 0; $script:Doubt = $false
$script:ArtChecks = New-Object System.Collections.ArrayList
function Poll-Once {
    $c = Pick
    $st = @{ kind = 'none'; title = ''; artist = ''; playing = $false; pos = 0; len = 0; at = $Shared.clock.ElapsedMilliseconds
             shuffle = $false; repeat = 'None'; canShuffle = $false; canRepeat = $false; key = ''; note = ''; vlcWeb = $false; tlStamp = '' }
    if (-not $c) { $Shared.state = $st; return }
    $st.kind = $c.kind
    if ($c.session) {
        $s = $c.session
        $props = Await ($s.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
        $st.title = [string]$props.Title
        $st.artist = (@($props.Artist, $props.AlbumTitle) | Where-Object { $_ }) -join '  -  '
        $info = $s.GetPlaybackInfo()
        $st.playing = ([string]$info.PlaybackStatus -eq 'Playing')
        $st.shuffle = [bool]$info.IsShuffleActive
        $st.repeat = [string]$info.AutoRepeatMode
        $st.canShuffle = [bool]$info.Controls.IsShuffleEnabled
        $st.canRepeat = [bool]$info.Controls.IsRepeatEnabled
        try {
            $tl = $s.GetTimelineProperties()
            $pos = $tl.Position.TotalSeconds
            if ($st.playing) { $pos += ([DateTimeOffset]::Now - $tl.LastUpdatedTime).TotalSeconds }
            $st.pos = $pos; $st.len = ($tl.EndTime - $tl.StartTime).TotalSeconds
            # when the player last said where it was: a new stamp means a real answer (or a seek)
            $st.tlStamp = [string]$tl.LastUpdatedTime.UtcTicks + '/' + [string]$tl.Position.Ticks
        } catch { }
        $st.key = "$($props.Title)|$($props.Artist)"
        if ($st.key -ne $script:LastKey) {
            $script:LastKey = $st.key
            $script:PrevSig = $script:CurSig
            $bytes = $null
            try { $bytes = Read-Art $props } catch { WLog "cover: $_" }
            $sig = Art-Sig $bytes
            # SKIPPING SONGS (1.8): right after a skip Windows can still hand back the LAST song's cover, and 1.7
            # kept that wrong cover for the whole song. A cover identical to the last song's is not trusted yet,
            # and the cover is read again a few times in the next seconds (below).
            # (1.8.1) ...but it stays ON SCREEN meanwhile: two songs off one album share a cover, and blanking it
            # showed the logo for four seconds on every skip inside an album. Only the online lookup is held back.
            $doubt = [bool]($sig -and $sig -eq $script:PrevSig)
            $script:Doubt = $doubt
            $script:CurSig = $(if ($doubt) { '' } else { $sig })
            $Shared.art = @{ key = $st.key; bytes = $bytes; sig = $sig }
            if ($doubt) { $bytes = $true }      # (so no online cover is fetched over what may be the right one)
            $script:ArtAt = $Shared.clock.ElapsedMilliseconds
            $script:ArtChecks.Clear(); $null = $script:ArtChecks.Add(700); $null = $script:ArtChecks.Add(1800); $null = $script:ArtChecks.Add(4000)
            if (-not $bytes -or $st.len -le 0) { Start-Lookup $st.key $st.title ([string]$props.Artist) (-not $bytes) ($st.len -le 0) }
        } elseif ($script:ArtChecks.Count -gt 0 -and ($Shared.clock.ElapsedMilliseconds - $script:ArtAt) -ge [int]$script:ArtChecks[0]) {
            $script:ArtChecks.RemoveAt(0)
            $lastLook = ($script:ArtChecks.Count -eq 0)
            $bytes = $null
            try { $bytes = Read-Art $props } catch { }
            $sig = Art-Sig $bytes
            # a different cover from the one shown: the real one has arrived. (The same cover as the last song is
            # only believed on the last look: two songs off one album share a cover.)
            if ($sig -and $sig -ne $script:CurSig -and ($sig -ne $script:PrevSig -or $lastLook)) {
                $script:CurSig = $sig
                if ($sig -ne [string]$Shared.art.sig) { $Shared.art = @{ key = $st.key; bytes = $bytes; sig = $sig } }
            } elseif ($lastLook -and -not $sig -and $script:Doubt) {
                # the player never sent a cover of its own for this song: the old one comes down, look online
                $Shared.art = @{ key = $st.key; bytes = $null; sig = '' }
                Start-Lookup $st.key $st.title ([string]$props.Artist) $true $false
            }
        }
    } else {
        $w = Vlc-Web ''
        if ($w) {
            $m = $w.information.category.meta
            $st.title = $(if ($m.title) { [string]$m.title } elseif ($m.filename) { [string]$m.filename } else { 'VLC' })
            $st.artist = [string]$m.artist
            $st.playing = ([string]$w.state -eq 'playing')
            $st.pos = [double]$w.time; $st.len = [double]$w.length; $st.tlStamp = [string]$w.time
            $st.shuffle = [bool]$w.random
            $st.repeat = $(if ($w.repeat) { 'Track' } elseif ($w.loop) { 'List' } else { 'None' })
            $st.canShuffle = $true; $st.canRepeat = $true; $st.vlcWeb = $true
        } else {
            $p = Get-Process -Name vlc -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle } | Select-Object -First 1
            $t = $(if ($p) { $p.MainWindowTitle -replace ' - VLC media player$', '' } else { '' })
            if ($t -eq 'VLC media player') { $t = '' }
            $st.title = $(if ($t) { $t } else { 'VLC' })
            $st.playing = $null          # plain VLC does not say whether it is paused
            $st.note = $(if ($Shared.vlcPassword) { 'VLC web remote not answering - restart VLC' } else { 'Gear > Set up VLC for me: play / pause will follow VLC' })
        }
        $st.key = $st.title
        if ($st.key -ne $script:LastKey) { $script:LastKey = $st.key; $Shared.art = @{ key = $st.key; bytes = $null } }
    }
    $st.at = $Shared.clock.ElapsedMilliseconds
    $Shared.state = $st
    try { Step-Lookup } catch { WLog "lookup: $_"; $script:Look = $null }
}
function Do-Command([string]$what) {
    try {
        $c = Pick
        if ($c -and $c.session) {
            $s = $c.session
            switch ($what) {
                'toggle'  { $null = Await ($s.TryTogglePlayPauseAsync()) ([bool]) }
                'next'    { $null = Await ($s.TrySkipNextAsync()) ([bool]) }
                'prev'    { $null = Await ($s.TrySkipPreviousAsync()) ([bool]) }
                'shuffle' { $null = Await ($s.TryChangeShuffleActiveAsync(-not [bool]$s.GetPlaybackInfo().IsShuffleActive)) ([bool]) }
                'repeat'  {
                    $now = [string]$s.GetPlaybackInfo().AutoRepeatMode
                    $next = switch ($now) { 'List' { 'Track' } 'Track' { 'None' } default { 'List' } }
                    $type = [Windows.Media.MediaPlaybackAutoRepeatMode, Windows.Media, ContentType = WindowsRuntime]
                    $null = Await ($s.TryChangeAutoRepeatModeAsync([Enum]::Parse($type, $next))) ([bool])
                }
            }
        } elseif ($c -and $c.kind -eq 'vlc' -and $Shared.vlcPassword -and (Vlc-Web '')) {
            $q = @{ toggle = 'command=pl_pause'; next = 'command=pl_next'; prev = 'command=pl_previous'; shuffle = 'command=pl_random'; repeat = 'command=pl_loop' }[$what]
            if ($q) { $null = Vlc-Web $q }
        } else {
            $vk = @{ toggle = 0xB3; next = 0xB0; prev = 0xB1 }[$what]
            if ($vk) { [NtWin]::Key([byte]$vk) }
        }
    } catch { WLog "$what failed: $_" }
}
Init-Smtc
$nextPoll = 0; $fails = 0
while (-not $Shared.stop) {
    $cmd = $null
    while ($Shared.cmds.TryDequeue([ref]$cmd)) { Do-Command $cmd; $nextPoll = $Shared.clock.ElapsedMilliseconds + 150 }
    if ($Shared.clock.ElapsedMilliseconds -ge $nextPoll) {
        $nextPoll = $Shared.clock.ElapsedMilliseconds + 500
        try { Poll-Once; $fails = 0 }
        catch {
            $fails++
            if ($fails -le 3 -or $fails % 20 -eq 0) { WLog "reading the player: $_" }
            # something got stuck (a player restarted, Windows lost track): start over
            if ($fails % 6 -eq 0) { Init-Smtc; $script:LastKey = $null }
        }
    }
    Start-Sleep -Milliseconds 40
}
'@

function Start-Worker {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'MTA'
    $rs.ThreadOptions = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Shared', $Shared)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $null = $ps.AddScript($WorkerScript)
    $script:WorkerPS = $ps
    $script:WorkerHandle = $ps.BeginInvoke()
}

$Names = @{ spotify = 'Spotify'; apple = 'Apple Music'; vlc = 'VLC'; other = 'Media'; auto = 'Auto'; none = 'NerdyTeK Music' }

# a button press: the helper does it, and the bar shows the change straight away (then follows the player)
function Do-Action([string]$what) {
    $Shared.cmds.Enqueue($what)
    if ($what -eq 'toggle') { Animate-Press $el.PlayZoom }
    if ($what -eq 'toggle' -and $script:Known) {
        $script:Playing = -not $script:Playing
        $el.Play.Content = [string][char]$(if ($script:Playing) { 0xE769 } else { 0xE768 })
        $script:HoldUntil = $Shared.clock.ElapsedMilliseconds + 1200
        Sync-Dance
        Sync-Glow
    }
}

# --- the bar ----------------------------------------------------------------------------------------------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="NerdyTeK Music" SizeToContent="WidthAndHeight" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ShowInTaskbar="False" ShowActivated="False" ResizeMode="NoResize">
  <Window.Resources>
    <SolidColorBrush x:Key="BtnBrush" Color="#2A2223"/>
    <SolidColorBrush x:Key="HoverBrush" Color="#662E2B"/>
    <SolidColorBrush x:Key="PressBrush" Color="#FF4D4D"/>
    <SolidColorBrush x:Key="TextBrush" Color="#F5F0E6"/>
    <SolidColorBrush x:Key="AccentBrush" Color="#FF4D4D"/>
    <SolidColorBrush x:Key="InkBrush" Color="#1A1416"/>
    <!-- THE LITTLE DUDE: dances while music plays (head bob, sway, arms, feet, notes), idles when paused -->
    <Storyboard x:Key="DanceSB" RepeatBehavior="Forever">
      <DoubleAnimation Storyboard.TargetName="HeadBob" Storyboard.TargetProperty="Y" From="0" To="-2.5" Duration="0:0:0.24" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Sway" Storyboard.TargetProperty="Angle" From="-7" To="7" Duration="0:0:0.48" AutoReverse="True" RepeatBehavior="Forever">
        <DoubleAnimation.EasingFunction><SineEase EasingMode="EaseInOut"/></DoubleAnimation.EasingFunction>
      </DoubleAnimation>
      <DoubleAnimation Storyboard.TargetName="ArmL" Storyboard.TargetProperty="Angle" From="15" To="100" Duration="0:0:0.24" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="ArmR" Storyboard.TargetProperty="Angle" From="-100" To="-15" Duration="0:0:0.24" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="LegL" Storyboard.TargetProperty="Angle" From="-12" To="12" Duration="0:0:0.24" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="LegR" Storyboard.TargetProperty="Angle" From="12" To="-12" Duration="0:0:0.24" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Note1Up" Storyboard.TargetProperty="Y" From="0" To="-16" Duration="0:0:1.2" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Note1" Storyboard.TargetProperty="Opacity" From="1" To="0" Duration="0:0:1.2" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Note2Up" Storyboard.TargetProperty="Y" From="0" To="-16" Duration="0:0:1.2" BeginTime="0:0:0.6" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Note2" Storyboard.TargetProperty="Opacity" From="1" To="0" Duration="0:0:1.2" BeginTime="0:0:0.6" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Bar1" Storyboard.TargetProperty="ScaleY" From="0.25" To="1" Duration="0:0:0.31" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Bar2" Storyboard.TargetProperty="ScaleY" From="0.9" To="0.2" Duration="0:0:0.23" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Bar3" Storyboard.TargetProperty="ScaleY" From="0.35" To="0.95" Duration="0:0:0.37" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimation Storyboard.TargetName="Bar4" Storyboard.TargetProperty="ScaleY" From="0.8" To="0.3" Duration="0:0:0.27" AutoReverse="True" RepeatBehavior="Forever"/>
    </Storyboard>
    <Storyboard x:Key="IdleSB" RepeatBehavior="Forever">
      <!-- breathing, and a blink every few seconds -->
      <DoubleAnimation Storyboard.TargetName="HeadBob" Storyboard.TargetProperty="Y" From="0" To="-0.8" Duration="0:0:1.6" AutoReverse="True" RepeatBehavior="Forever"/>
      <DoubleAnimationUsingKeyFrames Storyboard.TargetName="Blink" Storyboard.TargetProperty="ScaleY" Duration="0:0:3.6" RepeatBehavior="Forever">
        <DiscreteDoubleKeyFrame KeyTime="0:0:0" Value="1"/>
        <DiscreteDoubleKeyFrame KeyTime="0:0:3.3" Value="0.1"/>
        <DiscreteDoubleKeyFrame KeyTime="0:0:3.45" Value="1"/>
      </DoubleAnimationUsingKeyFrames>
    </Storyboard>
    <Style x:Key="Mini" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{DynamicResource BtnBrush}" CornerRadius="11" Width="22" Height="22">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource HoverBrush}"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource PressBrush}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{DynamicResource BtnBrush}" CornerRadius="16" Width="32" Height="32">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource HoverBrush}"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource PressBrush}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border x:Name="Card" Width="468" CornerRadius="18" Background="#F00F0D0D" BorderBrush="#FF4D4D" BorderThickness="1" Padding="10,8,10,6">
    <Border.LayoutTransform><ScaleTransform x:Name="Zoom" ScaleX="1" ScaleY="1"/></Border.LayoutTransform>
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <!-- the dancer: drawn here from simple shapes, nothing borrowed -->
      <Grid x:Name="DancerBox" Grid.Column="0" Height="54" Margin="0,0,8,0" VerticalAlignment="Center">
        <MediaElement x:Name="Vid" Height="52" MaxWidth="96" Stretch="Uniform" LoadedBehavior="Manual" UnloadedBehavior="Manual" IsMuted="True" Visibility="Collapsed"/>
        <Image x:Name="Pic" Height="52" MaxWidth="96" Stretch="Uniform" Visibility="Collapsed"/>
        <Canvas x:Name="Dude" Width="40" Height="54">
          <TextBlock x:Name="Note1" Text="&#x266A;" FontSize="11" Foreground="{DynamicResource AccentBrush}" Canvas.Left="30" Canvas.Top="6" Opacity="0">
            <TextBlock.RenderTransform><TranslateTransform x:Name="Note1Up"/></TextBlock.RenderTransform>
          </TextBlock>
          <TextBlock x:Name="Note2" Text="&#x266B;" FontSize="10" Foreground="{DynamicResource AccentBrush}" Canvas.Left="1" Canvas.Top="10" Opacity="0">
            <TextBlock.RenderTransform><TranslateTransform x:Name="Note2Up"/></TextBlock.RenderTransform>
          </TextBlock>
          <Canvas Width="40" Height="54" RenderTransformOrigin="0.5,1">
            <Canvas.RenderTransform><RotateTransform x:Name="Sway"/></Canvas.RenderTransform>
            <!-- legs -->
            <Rectangle Canvas.Left="15" Canvas.Top="40" Width="3.5" Height="12" RadiusX="1.7" RadiusY="1.7" Fill="{DynamicResource TextBrush}" RenderTransformOrigin="0.5,0">
              <Rectangle.RenderTransform><RotateTransform x:Name="LegL"/></Rectangle.RenderTransform>
            </Rectangle>
            <Rectangle Canvas.Left="21.5" Canvas.Top="40" Width="3.5" Height="12" RadiusX="1.7" RadiusY="1.7" Fill="{DynamicResource TextBrush}" RenderTransformOrigin="0.5,0">
              <Rectangle.RenderTransform><RotateTransform x:Name="LegR"/></Rectangle.RenderTransform>
            </Rectangle>
            <!-- arms -->
            <Rectangle Canvas.Left="10" Canvas.Top="27" Width="3.2" Height="11" RadiusX="1.6" RadiusY="1.6" Fill="{DynamicResource TextBrush}" RenderTransformOrigin="0.5,0">
              <Rectangle.RenderTransform><RotateTransform x:Name="ArmL"/></Rectangle.RenderTransform>
            </Rectangle>
            <Rectangle Canvas.Left="26.8" Canvas.Top="27" Width="3.2" Height="11" RadiusX="1.6" RadiusY="1.6" Fill="{DynamicResource TextBrush}" RenderTransformOrigin="0.5,0">
              <Rectangle.RenderTransform><RotateTransform x:Name="ArmR"/></Rectangle.RenderTransform>
            </Rectangle>
            <!-- body: a hoodie in the theme color -->
            <Rectangle Canvas.Left="12" Canvas.Top="25" Width="16" Height="17" RadiusX="6" RadiusY="6" Fill="{DynamicResource AccentBrush}"/>
            <!-- head, face and headphones -->
            <Canvas>
              <Canvas.RenderTransform><TranslateTransform x:Name="HeadBob"/></Canvas.RenderTransform>
              <Ellipse Canvas.Left="10" Canvas.Top="6" Width="20" Height="20" Fill="{DynamicResource TextBrush}"/>
              <Path Data="M 9,15 A 11,11 0 0 1 31,15" Stroke="{DynamicResource AccentBrush}" StrokeThickness="2.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              <Rectangle Canvas.Left="7.5" Canvas.Top="12" Width="5" Height="8" RadiusX="2.2" RadiusY="2.2" Fill="{DynamicResource AccentBrush}"/>
              <Rectangle Canvas.Left="27.5" Canvas.Top="12" Width="5" Height="8" RadiusX="2.2" RadiusY="2.2" Fill="{DynamicResource AccentBrush}"/>
              <Canvas RenderTransformOrigin="0,0">
                <Canvas.RenderTransform><ScaleTransform x:Name="Blink" CenterY="15" ScaleY="1"/></Canvas.RenderTransform>
                <Ellipse Canvas.Left="15" Canvas.Top="13.5" Width="2.6" Height="3" Fill="{DynamicResource InkBrush}"/>
                <Ellipse Canvas.Left="22.4" Canvas.Top="13.5" Width="2.6" Height="3" Fill="{DynamicResource InkBrush}"/>
              </Canvas>
              <Path Data="M 16.5,19.5 Q 20,22.5 23.5,19.5" Stroke="{DynamicResource InkBrush}" StrokeThickness="1.3" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
            </Canvas>
          </Canvas>
        </Canvas>
        <!-- or four dancing bars -->
        <Grid x:Name="Bars" Width="34" Height="40" VerticalAlignment="Center" Visibility="Collapsed">
          <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
          <Rectangle Grid.Column="0" Margin="1.5,0" RadiusX="2" RadiusY="2" Fill="{DynamicResource AccentBrush}" RenderTransformOrigin="0.5,1">
            <Rectangle.RenderTransform><ScaleTransform x:Name="Bar1" ScaleY="0.3"/></Rectangle.RenderTransform></Rectangle>
          <Rectangle Grid.Column="1" Margin="1.5,0" RadiusX="2" RadiusY="2" Fill="{DynamicResource AccentBrush}" RenderTransformOrigin="0.5,1">
            <Rectangle.RenderTransform><ScaleTransform x:Name="Bar2" ScaleY="0.5"/></Rectangle.RenderTransform></Rectangle>
          <Rectangle Grid.Column="2" Margin="1.5,0" RadiusX="2" RadiusY="2" Fill="{DynamicResource AccentBrush}" RenderTransformOrigin="0.5,1">
            <Rectangle.RenderTransform><ScaleTransform x:Name="Bar3" ScaleY="0.4"/></Rectangle.RenderTransform></Rectangle>
          <Rectangle Grid.Column="3" Margin="1.5,0" RadiusX="2" RadiusY="2" Fill="{DynamicResource AccentBrush}" RenderTransformOrigin="0.5,1">
            <Rectangle.RenderTransform><ScaleTransform x:Name="Bar4" ScaleY="0.6"/></Rectangle.RenderTransform></Rectangle>
        </Grid>
      </Grid>
      <Border x:Name="Cover" Grid.Column="1" Width="52" Height="52" CornerRadius="10" Background="{DynamicResource BtnBrush}" ClipToBounds="True" Margin="0,0,10,0"
              RenderTransformOrigin="0.5,0.5">
        <Border.RenderTransform><ScaleTransform x:Name="CoverZoom" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
        <Grid>
          <TextBlock x:Name="NoArt" Text="&#xE8D6;" FontFamily="Segoe MDL2 Assets" FontSize="22" Foreground="#FFD12E"
                     HorizontalAlignment="Center" VerticalAlignment="Center"/>
          <Image x:Name="Logo" Stretch="UniformToFill"/>
          <Image x:Name="Art" Stretch="UniformToFill"/>
        </Grid>
      </Border>
      <StackPanel Grid.Column="2" Margin="0,1,6,0" VerticalAlignment="Center" x:Name="Grip" Background="Transparent">
        <StackPanel.RenderTransform><TranslateTransform x:Name="GripShift"/></StackPanel.RenderTransform>
        <TextBlock x:Name="Source" Text="NerdyTeK Music" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11"
                   Cursor="Hand" ToolTip="The player it is following. Change it in the gear. Drag the bar from anywhere that is not a button."/>
        <Canvas x:Name="TitleClip" Height="20" ClipToBounds="True">
          <TextBlock x:Name="Title" Text="Nothing playing" Foreground="{DynamicResource TextBrush}" FontFamily="Segoe UI Semibold" FontSize="14">
            <TextBlock.RenderTransform><TranslateTransform x:Name="TitleShift"/></TextBlock.RenderTransform>
          </TextBlock>
        </Canvas>
        <TextBlock x:Name="Artist" Text="Start Spotify, Apple Music or VLC" Foreground="#B8ADA3" FontFamily="Segoe UI" FontSize="12"
                   TextTrimming="CharacterEllipsis"/>
      </StackPanel>
      <StackPanel Grid.Column="3" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="Vol" Style="{StaticResource Btn}" Content="&#xE995;" FontSize="13" Margin="0,0,4,0" ToolTip="Player volume: scroll on it to change, click to mute"/>
        <Button x:Name="Shuffle" Style="{StaticResource Btn}" Content="&#xE8B1;" FontSize="13" Margin="0,0,4,0" ToolTip="Shuffle on / off"/>
        <Button x:Name="Prev" Style="{StaticResource Btn}" Content="&#xE892;" Margin="0,0,4,0" ToolTip="Previous  (Ctrl+Alt+Left)"/>
        <Button x:Name="Play" Style="{StaticResource Btn}" Content="&#xE768;" Margin="0,0,4,0" ToolTip="Play / pause  (Ctrl+Alt+Space)"
                RenderTransformOrigin="0.5,0.5">
          <Button.RenderTransform><ScaleTransform x:Name="PlayZoom" ScaleX="1" ScaleY="1"/></Button.RenderTransform>
        </Button>
        <Button x:Name="Next" Style="{StaticResource Btn}" Content="&#xE893;" Margin="0,0,4,0" ToolTip="Next  (Ctrl+Alt+Right)"/>
        <Button x:Name="Repeat" Style="{StaticResource Btn}" Content="&#xE8EE;" FontSize="13" Margin="0,0,4,0" ToolTip="Repeat: off, whole list, this song"/>
        <Button x:Name="Full" Style="{StaticResource Btn}" Content="&#xE740;" FontSize="13" Margin="0,0,4,0" ToolTip="Full screen with visuals  (Ctrl+Alt+F, or double-click the cover)"/>
        <StackPanel Orientation="Vertical" VerticalAlignment="Center">
          <Button x:Name="Close" Style="{StaticResource Mini}" Content="&#xE711;" Margin="0,0,0,3" ToolTip="Close NerdyTeK Music"/>
          <Button x:Name="Gear" Style="{StaticResource Mini}" Content="&#xE713;" ToolTip="Settings: themes, colors, dancer, size, hotkeys, VLC"/>
        </StackPanel>
      </StackPanel>
      <Grid x:Name="ProgressRow" Grid.Row="1" Grid.ColumnSpan="4" Margin="2,7,2,0" Height="7" Background="Transparent">
        <Border Background="{DynamicResource BtnBrush}" CornerRadius="1.5" Height="3"/>
        <Border x:Name="Progress" Background="#FF4D4D" CornerRadius="1.5" Height="3" HorizontalAlignment="Left" Width="0"/>
        <Ellipse x:Name="Head" Width="7" Height="7" Fill="#FF4D4D" HorizontalAlignment="Left" Visibility="Collapsed"/>
      </Grid>
    </Grid>
  </Border>
</Window>
'@
$Win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$el = @{}
foreach ($n in 'Close', 'Card', 'Zoom', 'DancerBox', 'Dude', 'Bars', 'Vid', 'Pic', 'Logo', 'Cover', 'Art', 'NoArt', 'Source', 'Title', 'Artist', 'Vol', 'Shuffle', 'Prev', 'Play', 'Next', 'Repeat', 'Gear', 'Grip', 'ProgressRow', 'Progress',
             'TitleClip', 'TitleShift', 'GripShift', 'CoverZoom', 'PlayZoom', 'Head', 'Full') {
    $el[$n] = $Win.FindName($n)
}
$BC = New-Object System.Windows.Media.BrushConverter
function Brush([string]$hex) { $BC.ConvertFromString($hex) }

$script:Kind = 'other'
# the color of the border, the dude's hoodie, the bars and the progress line: your own color if you picked
# one, else the player's (Player colors theme), else the theme's
function Accent-Of($t) {
    if ([string]$Cfg.accent -match '^#[0-9A-Fa-f]{6}$') { return [string]$Cfg.accent }
    if ([string]$Cfg.theme -eq 'player') { $a = $PlayerAccent[$script:Kind]; if ($a) { return $a } else { return $PlayerAccent.other } }
    return $t.accent
}
function Apply-Theme {
    $t = $Themes[[string]$Cfg.theme]
    if (-not $t -or -not $t.bg) { $t = $Themes.horde }
    $accent = Accent-Of $t
    $a = [int][Math]::Round(255 * [Math]::Max(0.3, [Math]::Min(1.0, [double]$Cfg.bgAlpha)))
    $el.Card.Background = Brush ('#' + $a.ToString('X2') + $t.bg.Substring(1))
    $el.Card.BorderBrush = Brush $accent
    $lead = $(if ([string]$Cfg.theme -eq 'player' -or [string]$Cfg.accent) { $accent } else { $t.gold })
    $el.Source.Foreground = Brush $lead
    $el.NoArt.Foreground = Brush $lead
    $el.Artist.Foreground = Brush $t.dim
    $el.Progress.Background = Brush $accent
    $el.Head.Fill = Brush $accent
    $Win.Resources['BtnBrush'] = Brush $t.card
    $Win.Resources['HoverBrush'] = Brush $t.hover
    $Win.Resources['PressBrush'] = Brush $accent
    $Win.Resources['TextBrush'] = Brush $t.text
    $Win.Resources['AccentBrush'] = Brush $accent
    $Win.Resources['InkBrush'] = Brush $t.bg
    Apply-BorderFx
    if ($script:StageWin) { Paint-Stage }
}

# --- motion -----------------------------------------------------------------------------------------------
# All of it is WPF's own animation: it runs by itself once started and costs this script nothing per frame.
$Anim = 'System.Windows.Media.Animation'
function Ease-Out { $e = New-Object "$Anim.CubicEase"; $e.EasingMode = 'EaseOut'; $e }
function Tween($from, $to, [double]$ms, $ease) {
    $a = New-Object "$Anim.DoubleAnimation" ([double]$from), ([double]$to), (New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($ms)))
    if ($ease) { $a.EasingFunction = $ease }
    $a
}

# the animated border: a glow that breathes with the music, a color that runs round the edge, or a rainbow
$script:GlowFx = $null
function Apply-BorderFx {
    $fx = [string]$Cfg.borderFx
    $t = $Themes[[string]$Cfg.theme]; if (-not $t -or -not $t.bg) { $t = $Themes.horde }
    $accent = Accent-Of $t
    $el.Card.Effect = $null; $script:GlowFx = $null
    $el.Card.Margin = New-Object System.Windows.Thickness 0
    if ($fx -eq 'none' -or -not $fx) { $el.Card.BorderBrush = Brush $accent; return }
    $el.Card.BorderThickness = New-Object System.Windows.Thickness 1.5
    if ($fx -eq 'glow') {
        $el.Card.BorderBrush = Brush $accent
        $g = New-Object System.Windows.Media.Effects.DropShadowEffect
        $g.Color = [System.Windows.Media.ColorConverter]::ConvertFromString($accent)
        $g.ShadowDepth = 0; $g.BlurRadius = 10; $g.Opacity = 0.55
        $el.Card.Effect = $g
        $el.Card.Margin = New-Object System.Windows.Thickness 12      # room for the glow inside the window
        $script:GlowFx = $g
        Sync-Glow
        return
    }
    $b = New-Object System.Windows.Media.LinearGradientBrush
    $b.StartPoint = New-Object System.Windows.Point 0, 0
    $b.EndPoint = New-Object System.Windows.Point 1, 1
    $stops = $(if ($fx -eq 'rainbow') { @('#FF4D4D', '#FF9F1C', '#FFE14D', '#5BE05B', '#3FD6E0', '#5B9BFF', '#B37DFF', '#FF4D4D') }
              else { @($accent, ($t.bg), $accent, ($t.bg), $accent) })
    for ($i = 0; $i -lt $stops.Count; $i++) {
        $null = $b.GradientStops.Add((New-Object System.Windows.Media.GradientStop ([System.Windows.Media.ColorConverter]::ConvertFromString($stops[$i])), ($i / ($stops.Count - 1))))
    }
    $rt = New-Object System.Windows.Media.RotateTransform 0, 0.5, 0.5
    $b.RelativeTransform = $rt
    $el.Card.BorderBrush = $b
    $spin = Tween 0 360 $(if ($fx -eq 'rainbow') { 4000 } else { 2600 }) $null
    $spin.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $rt.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $spin)
}
# the glow breathes while the music plays and rests while it does not
function Sync-Glow {
    $g = $script:GlowFx
    if (-not $g) { return }
    if ($script:Playing) {
        $a = Tween 8 20 700 (New-Object "$Anim.SineEase"); $a.AutoReverse = $true; $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
        $o = Tween 0.45 0.95 700 (New-Object "$Anim.SineEase"); $o.AutoReverse = $true; $o.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
        $g.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::BlurRadiusProperty, $a)
        $g.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::OpacityProperty, $o)
    } else {
        $g.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::BlurRadiusProperty, $null)
        $g.BeginAnimation([System.Windows.Media.Effects.DropShadowEffect]::OpacityProperty, $null)
        $g.BlurRadius = 10; $g.Opacity = 0.5
    }
}

# a song name too long for the bar slides along to show the rest, waits, and slides back
$script:MarqueeFor = $null
function Update-Marquee([bool]$force = $false) {
    $avail = $el.TitleClip.ActualWidth
    $key = "$($el.Title.Text)|$avail|$($Cfg.scrollTitle)|$($Cfg.size)"
    if (-not $force -and $key -eq $script:MarqueeFor) { return }
    $script:MarqueeFor = $key
    $el.TitleShift.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null)
    $el.TitleShift.X = 0
    if ($avail -le 0) { $script:MarqueeFor = $null; return }
    if (-not $Cfg.scrollTitle) {
        $el.Title.TextTrimming = 'CharacterEllipsis'; $el.Title.MaxWidth = $avail
        return
    }
    $el.Title.TextTrimming = 'None'; $el.Title.MaxWidth = [double]::PositiveInfinity
    $el.Title.Measure((New-Object System.Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
    $w = $el.Title.DesiredSize.Width
    if ($w -le $avail + 1) { return }
    $over = $w - $avail + 14
    $go = [Math]::Max(1.5, $over / 32.0)
    $a = New-Object "$Anim.DoubleAnimationUsingKeyFrames"
    $kt = { param($s) [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds($s)) }
    $null = $a.KeyFrames.Add((New-Object "$Anim.DiscreteDoubleKeyFrame" 0, (& $kt 0)))
    $null = $a.KeyFrames.Add((New-Object "$Anim.LinearDoubleKeyFrame" 0, (& $kt 2.4)))
    $null = $a.KeyFrames.Add((New-Object "$Anim.LinearDoubleKeyFrame" (-$over), (& $kt (2.4 + $go))))
    $null = $a.KeyFrames.Add((New-Object "$Anim.LinearDoubleKeyFrame" (-$over), (& $kt (4.2 + $go))))
    $null = $a.KeyFrames.Add((New-Object "$Anim.EasingDoubleKeyFrame" 0, (& $kt (4.9 + $go)), (Ease-Out)))
    $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $el.TitleShift.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $a)
}

# a new song: the cover pops in and the words slide in
function Animate-NewSong {
    if (-not $Cfg.animations) { return }
    try {
        $back = New-Object "$Anim.BackEase"; $back.EasingMode = 'EaseOut'; $back.Amplitude = 0.5
        $el.CoverZoom.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, (Tween 0.6 1 420 $back))
        $el.CoverZoom.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, (Tween 0.6 1 420 $back))
        $el.Cover.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween 0 1 300 $null))
        $el.GripShift.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, (Tween 18 0 380 (Ease-Out)))
        $el.Grip.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween 0 1 380 $null))
    } catch { Log "animation: $_" }
}
# a button press: a quick squeeze
function Animate-Press($zoom) {
    if (-not $Cfg.animations -or -not $zoom) { return }
    try {
        $back = New-Object "$Anim.BackEase"; $back.EasingMode = 'EaseOut'
        $zoom.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, (Tween 0.8 1 300 $back))
        $zoom.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, (Tween 0.8 1 300 $back))
    } catch { }
}
# the player colors theme repaints with the player, so it keeps its own base look
$Themes.player.bg = $Themes.graphite.bg; $Themes.player.card = $Themes.graphite.card; $Themes.player.hover = $Themes.graphite.hover
$Themes.player.gold = $Themes.graphite.gold; $Themes.player.text = $Themes.graphite.text; $Themes.player.dim = $Themes.graphite.dim

# The setting and both outbound dispatches use the same gate. A quick off/on
# invalidates old results even when an HTTP task finished before cancellation.
function Set-CoverLookup([bool]$enabled) {
    [Threading.Monitor]::Enter($Shared.lookupGate)
    try {
        if ($enabled -eq $Shared.lookup) { return }
        $Shared.lookup = $enabled
        $Shared.lookupGeneration++
        if (-not $enabled -and $Shared.lookupClient) {
            try { $Shared.lookupClient.CancelPendingRequests() } catch { }
        }
    } finally { [Threading.Monitor]::Exit($Shared.lookupGate) }
}
function Apply-Layout {
    $z = $Sizes[[string]$Cfg.size]; if (-not $z) { $z = 1.0 }
    $el.Zoom.ScaleX = $z; $el.Zoom.ScaleY = $z
    $el.Cover.Visibility = $(if ($Cfg.showCover) { 'Visible' } else { 'Collapsed' })
    $el.ProgressRow.Visibility = $(if ($Cfg.showProgress) { 'Visible' } else { 'Collapsed' })
    $el.Shuffle.Visibility = $(if ($Cfg.showShuffle) { 'Visible' } else { 'Collapsed' })
    $el.Repeat.Visibility = $(if ($Cfg.showShuffle) { 'Visible' } else { 'Collapsed' })
    $el.Vol.Visibility = $(if ($Cfg.showVolume -and $script:VolOk) { 'Visible' } else { 'Collapsed' })
    if ($script:BarVol) { $script:BarVol.Visibility = $el.Vol.Visibility }
    $el.Grip.Cursor = $(if ($Cfg.locked) { [System.Windows.Input.Cursors]::Arrow } else { [System.Windows.Input.Cursors]::SizeAll })
    $Win.Opacity = [double]$Cfg.idleOpacity
    $r = $Corners[[string]$Cfg.corners]; if (-not $r) { $r = 18 }
    $el.Card.CornerRadius = New-Object System.Windows.CornerRadius $r
    $el.Cover.CornerRadius = New-Object System.Windows.CornerRadius ([Math]::Min(10, $r))
    $el.Card.BorderThickness = New-Object System.Windows.Thickness $(if ($Cfg.border) { 1 } else { 0 })
    Set-CoverLookup ([bool]$Cfg.lookupCovers)
    Apply-BorderFx
    $script:MarqueeFor = $null
    $el.Artist.Visibility = $(if ($Cfg.showArtist) { 'Visible' } else { 'Collapsed' })
    $d = [string]$Cfg.dancer
    $el.Dude.Visibility = $(if ($d -eq 'dude') { 'Visible' } else { 'Collapsed' })
    $el.Bars.Visibility = $(if ($d -eq 'bars') { 'Visible' } else { 'Collapsed' })
    Load-DancerMedia
    $el.DancerBox.Visibility = $(if ($d -eq 'none' -or ($d -eq 'mine' -and -not $script:LoadedMedia)) { 'Collapsed' } else { 'Visible' })
    $script:DanceState = ''
    Sync-Dance
}

# --- the dancer can also be your TeK logo, or your own picture, GIF or video --------------------------------
$script:LoadedMedia = $null
$script:GifSB = $null
$script:GifAnim = $null
$script:GifStarted = $false
function Load-Gif([string]$path) {
    $dec = New-Object System.Windows.Media.Imaging.GifBitmapDecoder((New-Object Uri $path), 'PreservePixelFormat', 'OnLoad')
    $frames = $dec.Frames
    if ($frames.Count -le 1) { $el.Pic.Source = $frames[0]; $el.Pic.Visibility = 'Visible'; return }
    $W = $frames[0].PixelWidth; $H = $frames[0].PixelHeight
    try { $W = [int]$dec.Metadata.GetQuery('/logscrdesc/Width'); $H = [int]$dec.Metadata.GetQuery('/logscrdesc/Height') } catch { }
    $anim = New-Object System.Windows.Media.Animation.ObjectAnimationUsingKeyFrames
    $t = 0.0; $prev = $null; $prevDispose = 0
    foreach ($f in $frames) {
        $left = 0; $top = 0; $delay = 10; $dispose = 0
        try { $left = [int]$f.Metadata.GetQuery('/imgdesc/Left'); $top = [int]$f.Metadata.GetQuery('/imgdesc/Top') } catch { }
        try { $delay = [int]$f.Metadata.GetQuery('/grctlext/Delay') } catch { }
        try { $dispose = [int]$f.Metadata.GetQuery('/grctlext/Disposal') } catch { }
        if ($delay -lt 2) { $delay = 10 }
        # each GIF frame can be a patch on top of the one before: paint them together
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        if ($prev -and $prevDispose -ne 2) { $dc.DrawImage($prev, (New-Object System.Windows.Rect 0, 0, $W, $H)) }
        $dc.DrawImage($f, (New-Object System.Windows.Rect $left, $top, $f.PixelWidth, $f.PixelHeight))
        $dc.Close()
        $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $W, $H, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($dv); $rtb.Freeze()
        $kf = New-Object System.Windows.Media.Animation.DiscreteObjectKeyFrame $rtb, ([System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($t)))
        $null = $anim.KeyFrames.Add($kf)
        $t += $delay * 10
        $prev = $rtb; $prevDispose = $dispose
    }
    $anim.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($t))
    $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $sb = New-Object System.Windows.Media.Animation.Storyboard
    [System.Windows.Media.Animation.Storyboard]::SetTarget($anim, $el.Pic)
    [System.Windows.Media.Animation.Storyboard]::SetTargetProperty($anim, (New-Object System.Windows.PropertyPath ([System.Windows.Controls.Image]::SourceProperty)))
    $sb.Children.Add($anim)
    $el.Pic.Source = $anim.KeyFrames[0].Value
    $el.Pic.Visibility = 'Visible'
    $script:GifSB = $sb
    $script:GifAnim = $anim
    $script:GifStarted = $false
}
function Load-DancerMedia {
    $d = [string]$Cfg.dancer
    $file = $(if ($d -eq 'tek') { Join-Path $MediaDir 'tek_logo.mp4' } elseif ($d -eq 'mine') { [string]$Cfg.dancerFile } else { '' })
    if ($file -eq $script:LoadedMedia) { return }
    try { $el.Vid.Stop() } catch { }
    $el.Vid.Source = $null; $el.Vid.Visibility = 'Collapsed'
    if ($script:GifSB) { try { $script:GifSB.Stop($el.Pic) } catch { }; $script:GifSB = $null; $script:GifStarted = $false }
    $el.Pic.Source = $null; $el.Pic.Visibility = 'Collapsed'
    $script:GifAnim = $null
    $script:LoadedMedia = ''
    if (-not $file) { return }
    if (-not (Test-Path -LiteralPath $file)) { Log "dancer file not found: $file"; return }
    try {
        $ext = [IO.Path]::GetExtension($file).ToLower()
        if (@('.mp4', '.m4v', '.wmv', '.avi', '.mov', '.webm') -contains $ext) {
            $el.Vid.Source = New-Object Uri $file
            $el.Vid.Visibility = 'Visible'
            $el.Vid.Play(); $el.Vid.Pause()      # shows its first picture straight away
        } elseif ($ext -eq '.gif') {
            Load-Gif $file
        } else {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.UriSource = New-Object Uri $file; $bmp.DecodePixelHeight = 104; $bmp.EndInit(); $bmp.Freeze()
            $el.Pic.Source = $bmp; $el.Pic.Visibility = 'Visible'
        }
        $script:LoadedMedia = $file
    } catch { Log "dancer file: $_" }
}

# dancing while the music plays, idling (breathing and blinking) while it does not. The animation is WPF's own,
# so it costs nothing in this script while it runs.
$script:DanceState = ''
function Sync-Dance {
    $want = $(if ([string]$Cfg.dancer -eq 'none') { 'off' } elseif ($script:Playing) { 'dance' } else { 'idle' })
    if ($want -eq $script:DanceState) { return }
    $script:DanceState = $want
    try {
        $dance = $Win.Resources['DanceSB']; $idle = $Win.Resources['IdleSB']
        $dance.Stop($Win); $idle.Stop($Win)
        $d = [string]$Cfg.dancer
        if ($d -eq 'dude' -or $d -eq 'bars') {
            if ($want -eq 'dance') { $dance.Begin($Win, $true) }
            elseif ($want -eq 'idle') { $idle.Begin($Win, $true) }
        }
        # your logo, picture or video moves while the music plays and holds still while it does not
        if ($el.Vid.Source) { if ($want -eq 'dance') { $el.Vid.Play() } else { $el.Vid.Pause() } }
        if ($script:GifSB) {
            if ($want -eq 'dance') {
                if ($script:GifStarted) { $script:GifSB.Resume($el.Pic) } else { $script:GifSB.Begin($el.Pic, $true); $script:GifStarted = $true }
            } elseif ($script:GifStarted) { $script:GifSB.Pause($el.Pic) }
        }
    } catch { Log "dancer: $_" }
}

# where it sits: last place you dragged it to, or the top middle of the main screen
$wa = [System.Windows.SystemParameters]::WorkArea
function Place-At([string]$where) {
    $w = [Math]::Max(200, $Win.ActualWidth); $h = [Math]::Max(60, $Win.ActualHeight)
    $m = 12
    switch ($where) {
        'tl' { $Win.Left = $wa.Left + $m; $Win.Top = $wa.Top + $m }
        't'  { $Win.Left = $wa.Left + ($wa.Width - $w) / 2; $Win.Top = $wa.Top + $m }
        'tr' { $Win.Left = $wa.Right - $w - $m; $Win.Top = $wa.Top + $m }
        'bl' { $Win.Left = $wa.Left + $m; $Win.Top = $wa.Bottom - $h - $m }
        'b'  { $Win.Left = $wa.Left + ($wa.Width - $w) / 2; $Win.Top = $wa.Bottom - $h - $m }
        'br' { $Win.Left = $wa.Right - $w - $m; $Win.Top = $wa.Bottom - $h - $m }
    }
    $Cfg.x = [int]$Win.Left; $Cfg.y = [int]$Win.Top; Save-Cfg
}
# (1.9.4) Every screen counts, not just the main one. A screen to the left of or above the main screen has negative
# positions, and before 1.9.4 any negative spot was treated as off-screen, so a bar kept there jumped back to the main
# screen at every start. Windows gives screens in pixels and WPF places windows in its own units: $k converts.
function Get-WorkAreas {
    $k = 1.0
    try { $k = [System.Windows.SystemParameters]::PrimaryScreenWidth / [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width } catch { }
    foreach ($s in [System.Windows.Forms.Screen]::AllScreens) {
        $r = $s.WorkingArea
        [System.Windows.Rect]::new($r.X * $k, $r.Y * $k, $r.Width * $k, $r.Height * $k)
    }
}
# the screen area that shows most of the bar's top strip (40 units tall, where you grab it), if at least a 40 by 40
# piece of that strip is on it; nothing if the bar is on no screen. A bar across two screens counts.
function Find-WorkArea([double]$x, [double]$y, [double]$w = 468) {
    $best = $null; $most = 0
    try {
        $strip = [System.Windows.Rect]::new($x, $y, $w, 40)
        foreach ($a in @(Get-WorkAreas)) {
            $i = [System.Windows.Rect]::Intersect($strip, $a)
            if (-not $i.IsEmpty -and $i.Width -ge 39.5 -and $i.Height -ge 39.5 -and $i.Width -gt $most) { $best = $a; $most = $i.Width }
        }
    } catch { Log "screens: $_" }
    return $best
}
# (1.9.7) -1,40 is what it starts with, not a place you chose: that means the top middle
if (-not ([int]$Cfg.x -eq -1 -and [int]$Cfg.y -eq 40) -and (Find-WorkArea $Cfg.x $Cfg.y)) { $Win.Left = $Cfg.x; $Win.Top = $Cfg.y }
else { $Win.Left = $wa.Left + ($wa.Width - 468) / 2; $Win.Top = 40 }

Apply-Theme
Apply-Layout

$Win.Add_SourceInitialized({
    try { [NtWin]::NoActivate((New-Object System.Windows.Interop.WindowInteropHelper $Win).Handle) } catch { Log "no-activate: $_" }
})
$Win.Add_Loaded({ $script:DanceState = ''; Sync-Dance; Update-Marquee $true })
$el.TitleClip.Add_SizeChanged({ Update-Marquee })
$el.Vid.Add_MediaEnded({ $el.Vid.Position = [TimeSpan]::Zero; if ($script:DanceState -eq 'dance') { $el.Vid.Play() } })
# the TeK logo stands in for a cover when there is none
$script:LogoImg = $null
try {
    $lp = Join-Path $MediaDir 'tek.png'
    if (Test-Path -LiteralPath $lp) {
        $script:LogoImg = New-Object System.Windows.Media.Imaging.BitmapImage
        $script:LogoImg.BeginInit(); $script:LogoImg.CacheOption = 'OnLoad'; $script:LogoImg.UriSource = New-Object Uri $lp; $script:LogoImg.EndInit(); $script:LogoImg.Freeze()
        $el.Logo.Source = $script:LogoImg
        $el.NoArt.Visibility = 'Collapsed'
    }
} catch { Log "logo: $_" }
$Win.Add_MouseEnter({ $Win.Opacity = 1.0 })
$Win.Add_MouseLeave({ $Win.Opacity = [double]$Cfg.idleOpacity })
# drag it from ANYWHERE that is not a button (the buttons keep their clicks to themselves)
# a double-click on the cover opens the full screen. (1.5 asked WPF for the click count, but the drag that
# starts on the first click swallows it, so the second click never counted as a double-click: timed here.)
$script:LastDown = -500
$el.Card.Add_MouseLeftButtonDown({
    $now = $Shared.clock.ElapsedMilliseconds
    if ($el.Cover.IsMouseOver -and ($now - $script:LastDown) -lt 450) { $script:LastDown = -500; Toggle-Stage; return }
    $script:LastDown = $now
    if ($Cfg.locked) { return }
    try { $Win.DragMove() } catch { }
    $Cfg.x = [int]$Win.Left; $Cfg.y = [int]$Win.Top; Save-Cfg
})
$el.Close.Add_Click({ Quit-App })
$el.Prev.Add_Click({ Do-Action 'prev' })
$el.Play.Add_Click({ Do-Action 'toggle' })
$el.Next.Add_Click({ Do-Action 'next' })
$el.Shuffle.Add_Click({ Do-Action 'shuffle' })
$el.Repeat.Add_Click({ Do-Action 'repeat' })
# volume: scroll on the button (5% a notch), click to mute or unmute. The new level shows in the artist line for a moment.
$el.Vol.Add_PreviewMouseWheel({
    param($sender, $e)
    $e.Handled = $true
    $v = Vol-Get
    if ($v -lt 0) { $null = Show-Vol; return }
    $step = $(if ($e.Delta -gt 0) { 0.05 } else { -0.05 })
    $null = Vol-Set ([Math]::Round([Math]::Max(0.0, [Math]::Min(1.0, $v + $step)), 2))
    $null = Show-Vol
    $script:VolMsgUntil = $Shared.clock.ElapsedMilliseconds + 1600
    $el.Artist.Text = $script:VolMsg
})
# --- a clean volume slider (1.8.3): a thin line with a round knob. Drag it, click anywhere on it, or scroll. -----
function VolSlider-Show($g, [double]$v) {
    $p = $g.Tag; $x = [Math]::Max(0.0, [Math]::Min(1.0, $v))
    $p.fill.Width = $x * $p.w
    $kw = [double]$p.knob.Width      # (1.8.6) the knob travels edge to edge whatever its size, so 100% reaches the end
    $p.knob.Margin = New-Object System.Windows.Thickness ([Math]::Max(0, [Math]::Min($p.w - $kw, $x * ($p.w - $kw)))), 0, 0, 0
    $p.fill.Width = [Math]::Max(0, [Math]::Min($p.w, $x * ($p.w - $kw) + $kw / 2))
    if ($p.pct) { $p.pct.Text = "$([int][Math]::Round($x * 100))%" }
}
function VolSlider-Set($g, [double]$x) {
    $x = [Math]::Round([Math]::Max(0.0, [Math]::Min(1.0, $x)), 2)
    $n = Vol-Set $x
    VolSlider-Show $g $x
    $script:VolDirty = $true
    # (1.8.7) for the log: how many mixer entries were set, and what has an entry (at most once every few seconds)
    if ($Shared.clock.ElapsedMilliseconds - $script:VolLogAt -gt 4000 -or $Shared.clock.ElapsedMilliseconds -lt $script:VolLogAt) {
        $script:VolLogAt = $Shared.clock.ElapsedMilliseconds
        try { Log ("volume: set " + [int]($x * 100) + "% on $n mixer entr" + $(if ($n -eq 1) { 'y' } else { 'ies' }) + " for '" + [string]$script:Kind + "' (" + ((Vol-Names) -join ', ') + "). Programs with one: " + [NtStage.AppVolume]::List()) } catch { }
    }
}
function New-VolSlider([double]$w, $brush) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Width = $w; $g.Height = 28; $g.Background = [System.Windows.Media.Brushes]::Transparent
    $g.Cursor = [System.Windows.Input.Cursors]::Hand; $g.VerticalAlignment = 'Center'
    $track = New-Object System.Windows.Controls.Border; $track.Height = 6; $track.CornerRadius = New-Object System.Windows.CornerRadius 3
    $track.Background = Brush '#40FFFFFF'; $track.VerticalAlignment = 'Center'
    $fill = New-Object System.Windows.Controls.Border; $fill.Height = 6; $fill.CornerRadius = New-Object System.Windows.CornerRadius 3
    $fill.Background = $brush; $fill.VerticalAlignment = 'Center'; $fill.HorizontalAlignment = 'Left'; $fill.Width = 0
    $knob = New-Object System.Windows.Shapes.Ellipse; $knob.Width = 16; $knob.Height = 16; $knob.Fill = [System.Windows.Media.Brushes]::White
    $knob.HorizontalAlignment = 'Left'; $knob.VerticalAlignment = 'Center'
    $null = $g.Children.Add($track); $null = $g.Children.Add($fill); $null = $g.Children.Add($knob)
    $g.Tag = @{ fill = $fill; knob = $knob; w = $w; pct = $null }
    $g.Add_MouseLeftButtonDown({ param($s, $e) $null = $s.CaptureMouse(); VolSlider-Set $s ($e.GetPosition($s).X / $s.Tag.w); $e.Handled = $true })
    $g.Add_MouseMove({ param($s, $e) if ($s.IsMouseCaptured) { VolSlider-Set $s ($e.GetPosition($s).X / $s.Tag.w) } })
    $g.Add_MouseLeftButtonUp({ param($s, $e) $s.ReleaseMouseCapture() })
    $g.Add_MouseWheel({ param($s, $e)
        $v = Vol-Get; if ($v -ge 0) { VolSlider-Set $s ($v + $(if ($e.Delta -gt 0) { 0.05 } else { -0.05 })) }
        $e.Handled = $true
    })
    return $g
}
# the bar: click the volume button and the slider pops up next to it; it tucks itself away when you move off
$script:VolDirty = $false; $script:VolTick = 0
$script:VolPop = $null; $script:VolPopSlider = $null; $script:VolPopCard = $null; $script:VolPopMute = $null; $script:VolAway = 0
function Paint-VolPop {
    if (-not $script:VolPop) { return }
    $v = Vol-Get
    if ($v -ge 0) { VolSlider-Show $script:VolPopSlider $v }
    $script:VolPopMute.Content = [string][char]$(if (Vol-Muted) { 0xE74F } else { 0xE767 })
    $script:VolPopSlider.Tag.fill.Background = $el.Progress.Background
}
function Toggle-VolPop {
    if ($script:VolPop -and $script:VolPop.IsOpen) { $script:VolPop.IsOpen = $false; return }
    if ((Show-Vol) -lt 0) { $script:VolMsgUntil = $Shared.clock.ElapsedMilliseconds + 1800; $el.Artist.Text = $script:VolMsg; return }
    if (-not $script:VolPop) {
        $pop = New-Object System.Windows.Controls.Primitives.Popup
        $pop.PlacementTarget = $el.Vol; $pop.Placement = 'Top'; $pop.VerticalOffset = -8; $pop.HorizontalOffset = -70
        $pop.AllowsTransparency = $true; $pop.StaysOpen = $true
        $card = New-Object System.Windows.Controls.Border
        $card.CornerRadius = New-Object System.Windows.CornerRadius 16; $card.Padding = New-Object System.Windows.Thickness 8, 6, 14, 6
        $card.Background = Brush '#F21A1A22'; $card.BorderBrush = Brush '#40FFFFFF'; $card.BorderThickness = New-Object System.Windows.Thickness 1
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $mute = New-Object System.Windows.Controls.Button; $mute.Style = $Win.Resources['Btn']; $mute.FontSize = 13; $mute.Focusable = $false
        $mute.Margin = New-Object System.Windows.Thickness 0, 0, 8, 0; $mute.ToolTip = 'Mute / unmute the player'
        $mute.Add_Click({ $n = Vol-Names; if ($n) { try { $null = [NtStage.AppVolume]::SetMute($n, -not (Vol-Muted)) } catch { } }; $null = Show-Vol; Paint-VolPop })
        $sl = New-VolSlider 170 $el.Progress.Background
        $pct = New-Object System.Windows.Controls.TextBlock; $pct.Width = 44; $pct.TextAlignment = 'Right'; $pct.VerticalAlignment = 'Center'
        $pct.Foreground = [System.Windows.Media.Brushes]::White; $pct.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe UI Semibold'; $pct.FontSize = 13
        $sl.Tag.pct = $pct
        $null = $row.Children.Add($mute); $null = $row.Children.Add($sl); $null = $row.Children.Add($pct)
        $card.Child = $row; $pop.Child = $card
        $script:VolPop = $pop; $script:VolPopSlider = $sl; $script:VolPopCard = $card; $script:VolPopMute = $mute
    }
    Paint-VolPop
    $script:VolAway = $Shared.clock.ElapsedMilliseconds
    $script:VolPop.IsOpen = $true
}
# (1.8.5) the pop-up was slow and awkward: a small slider now sits on the bar itself, right of the volume button.
# Drag it, click on it or scroll on it (or on the button). The button mutes.
$script:BarVol = $null
try {
    $script:BarVol = New-VolSlider 58 $el.Progress.Background
    $script:BarVol.Margin = New-Object System.Windows.Thickness 0, 0, 8, 0
    $script:BarVol.Tag.knob.Width = 12; $script:BarVol.Tag.knob.Height = 12
    $script:BarVol.ToolTip = "The player's volume: drag, click or scroll. Only the player changes."
    $panel = $el.Vol.Parent
    $panel.Children.Insert($panel.Children.IndexOf($el.Vol) + 1, $script:BarVol)
} catch { Log "volume slider: $_"; $script:BarVol = $null }
$el.Vol.Add_Click({
    $n = Vol-Names
    if ($n) { try { $null = [NtStage.AppVolume]::SetMute($n, -not (Vol-Muted)) } catch { } }
    $null = Show-Vol
    $script:VolMsgUntil = $Shared.clock.ElapsedMilliseconds + 1600
    $el.Artist.Text = $script:VolMsg
})
$el.Vol.Add_MouseEnter({ $null = Show-Vol })
$el.Full.Add_Click({ Toggle-Stage })
$el.Gear.Add_Click({ Show-Settings })

# --- getting out, and getting at it: the X, a right-click menu on the bar, and an icon by the clock -----------
$script:Quitting = $false
function Quit-App {
    if ($script:Quitting) { return }
    $script:Quitting = $true
    try { $Win.Close() } catch { }
}
function Toggle-Bar { $Cfg.hidden = -not $Cfg.hidden; $script:PopUntil = 0; Save-Cfg; Sync-Visible $script:Playing }
function New-Menu {
    $m = New-Object System.Windows.Controls.ContextMenu
    $items = @(
        @('Full screen with visuals  (Ctrl+Alt+F)', { Toggle-Stage }),
        @('Settings...', { Show-Settings }),
        @('Hide the bar  (Ctrl+Alt+M brings it back)', { Toggle-Bar }),
        @('Put it at the top middle', { Place-At 't' }),
        @('Put it at the bottom middle', { Place-At 'b' }),
        @('-', $null),
        @('Close NerdyTeK Music', { Quit-App })
    )
    foreach ($it in $items) {
        if ($it[0] -eq '-') { $null = $m.Items.Add((New-Object System.Windows.Controls.Separator)); continue }
        $mi = New-Object System.Windows.Controls.MenuItem
        $mi.Header = $it[0]
        $mi.Add_Click($it[1])
        $null = $m.Items.Add($mi)
    }
    $m
}
$el.Card.ContextMenu = New-Menu

# the icon by the clock: click shows / hides the bar, right-click has the menu (with Close)
$Tray = $null
try {
    $Tray = New-Object System.Windows.Forms.NotifyIcon
    $ico = Join-Path $MediaDir 'tek.ico'
    $Tray.Icon = $(if (Test-Path -LiteralPath $ico) { New-Object System.Drawing.Icon $ico } else { [System.Drawing.SystemIcons]::Application })
    $Tray.Text = 'NerdyTeK Music'
    $tm = New-Object System.Windows.Forms.ContextMenuStrip
    $null = $tm.Items.Add('Show / hide the bar', $null, { Toggle-Bar })
    $null = $tm.Items.Add('Full screen with visuals  (Ctrl+Alt+F)', $null, { Toggle-Stage })
    $null = $tm.Items.Add('Settings...', $null, { Show-Settings })
    $null = $tm.Items.Add('Put the bar at the top middle', $null, { $Cfg.hidden = $false; Save-Cfg; Sync-Visible $script:Playing; Place-At 't' })
    $null = $tm.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $null = $tm.Items.Add('Close NerdyTeK Music', $null, { Quit-App })
    $Tray.ContextMenuStrip = $tm
    $Tray.Add_MouseClick({ param($sender, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Toggle-Bar } })
    $Tray.Visible = $true
} catch { Log "tray icon: $_" }

# --- its own button on the taskbar, with the TeK icon (instead of a PowerShell window) -----------------------
# A tiny window kept minimized and out of sight. Clicking its taskbar button opens or closes the full screen;
# right-click > Close window closes NerdyTeK Music. Made once the bar has loaded.
$script:TaskWin = $null
function Make-TaskButton {
    if ($script:TaskWin) { return }
    try {
        $tw = New-Object System.Windows.Window
        $tw.Title = 'NerdyTeK Music'
        $tw.WindowStyle = 'None'; $tw.AllowsTransparency = $true
        $tw.Background = [System.Windows.Media.Brushes]::Transparent
        $tw.Width = 1; $tw.Height = 1; $tw.Left = -32000; $tw.Top = -32000
        $tw.ShowInTaskbar = $true; $tw.ShowActivated = $false; $tw.ResizeMode = 'CanMinimize'
        $icoPath = Join-Path $MediaDir 'tek.ico'
        if (Test-Path -LiteralPath $icoPath) { $tw.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $icoPath)) }
        $tw.Add_StateChanged({
            if ($script:TaskWin -and $script:TaskWin.WindowState -ne 'Minimized') {
                $script:TaskWin.Dispatcher.BeginInvoke([Action] { $script:TaskWin.WindowState = 'Minimized' }) | Out-Null
                Toggle-Stage
            }
        })
        $tw.Add_Closing({ if (-not $script:Quitting) { Quit-App } })
        $tw.WindowState = 'Minimized'
        $tw.Show()
        $script:TaskWin = $tw
    } catch { Log "taskbar button: $_" }
}
$Win.Add_Loaded({ Make-TaskButton })

# --- show / hide: by you (Ctrl+Alt+M), when nothing plays, and a short pop-up when the song changes -----------
$script:PopUntil = 0
function Want-Visible([bool]$playing) {
    if ($script:StageWin) { return $false }
    if ($Shared.clock.ElapsedMilliseconds -lt $script:PopUntil) { return $true }
    if ($Cfg.hidden) { return $false }
    if ($Cfg.hideWhenIdle -and -not $playing) { return $false }
    return $true
}
function Sync-Visible([bool]$playing) {
    $want = Want-Visible $playing
    if ($want -and $Win.Visibility -ne 'Visible') { $Win.Show() }
    elseif (-not $want -and $Win.Visibility -eq 'Visible') { $Win.Hide() }
}

# --- what is playing ------------------------------------------------------------------------------------
$script:LastArtKey = ''
$script:LastSong = $null
$script:Playing = $false
$script:Known = $true           # false when the player does not say whether it is paused (plain VLC)
$script:HoldUntil = 0
$script:LastState = $null

function Show-ArtBytes($art) {
    $el.Cover.ToolTip = $(if ($art -and $art.online) { 'Cover found online (Apple Music sent none)' } else { $null })
    $el.Art.Source = $null
    $el.Logo.Visibility = 'Visible'
    $el.NoArt.Visibility = $(if ($script:LogoImg) { 'Collapsed' } else { 'Visible' })
    if (-not $art -or -not $art.bytes) { return }
    try {
        $mem = New-Object System.IO.MemoryStream (, [byte[]]$art.bytes)
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.StreamSource = $mem; $bmp.DecodePixelWidth = 104; $bmp.EndInit(); $bmp.Freeze()
        $el.Art.Source = $bmp
        $el.NoArt.Visibility = 'Collapsed'
        $el.Logo.Visibility = 'Collapsed'
    } catch { Log "cover: $_" }
}

function Set-Toggles($shuffle, [string]$repeat) {
    $dimmed = 0.45
    $el.Shuffle.Opacity = $(if ($shuffle) { 1.0 } else { $dimmed })
    $el.Repeat.Content = [string][char]$(if ($repeat -eq 'Track') { 0xE8ED } else { 0xE8EE })
    $el.Repeat.Opacity = $(if ($repeat -eq 'List' -or $repeat -eq 'Track') { 1.0 } else { $dimmed })
}

function Song-Changed([string]$song) {
    if ($script:LastSong -ne $null -and $song -ne $script:LastSong) {
        if ($Cfg.popOnChange) { $script:PopUntil = $Shared.clock.ElapsedMilliseconds + 5000 }
        Animate-NewSong
    }
    $script:LastSong = $song
}

# --- how far into the song: the bar keeps its own clock --------------------------------------------------
# Some players (Apple Music's Windows app is one) only say where they are now and then, sometimes leave out
# how long the song is, and sometimes answer with nonsense for a moment. 1.3 believed every answer, so the
# line jumped about and kept vanishing. Now the bar counts the seconds itself while the music plays, holds
# still while it is paused, and only listens to the player when it gives a NEW, believable position (a
# seek, a new song). The length is the player's, else the one found online, else the last one it knew.
$script:Clock = @{ key = ''; base = 0.0; at = 0; playing = $false; len = 0.0; stamp = '' }
function Clock-Pos {
    $c = $script:Clock
    $p = $c.base
    if ($c.playing) { $p += ($Shared.clock.ElapsedMilliseconds - $c.at) / 1000.0 }
    if ($c.len -gt 0) { $p = [Math]::Min($p, $c.len) }
    [Math]::Max(0.0, $p)
}
function Believable($pos, $len) { ($pos -ge 0) -and ($pos -lt 36000) -and ($len -le 0 -or $pos -le $len + 3) }
function Update-Clock($st) {
    $c = $script:Clock
    $now = $Shared.clock.ElapsedMilliseconds
    $len = 0.0
    if ($st.len -gt 0 -and $st.len -lt 36000) { $len = [double]$st.len }
    elseif ($Shared.extra -and $Shared.extra.key -eq $st.key -and $Shared.extra.len -gt 0) { $len = [double]$Shared.extra.len }
    if ($st.key -ne $c.key) {
        $c.key = $st.key; $c.len = $len; $c.stamp = [string]$st.tlStamp; $c.at = $now; $c.playing = $script:Playing
        $c.base = $(if ((Believable $st.pos $len) -and $st.pos -lt 15) { [double]$st.pos } elseif (Believable $st.pos $len) { [double]$st.pos } else { 0.0 })
        return
    }
    if ($len -gt 0) { $c.len = $len }
    $cur = Clock-Pos
    if ([string]$st.tlStamp -ne $c.stamp) {
        $c.stamp = [string]$st.tlStamp
        if (Believable $st.pos $c.len) { $c.base = [double]$st.pos; $c.at = $now; $c.playing = $script:Playing; return }
    }
    if ($script:Playing -ne $c.playing) { $c.base = $cur; $c.at = $now; $c.playing = $script:Playing }
}

# the helper's latest answer -> the bar. Never waits for anything.
function Apply-State {
    $st = $Shared.state
    # (the key alone was not enough: a cover found online arrives later for the SAME song, and 1.6 ignored it,
    # so the bar kept showing the TeK logo while the full screen had the cover)
    if ($Shared.art) {
        $ak = [string]$Shared.art.key + '|' + [string]$Shared.art.sig + '|' + $(if ($Shared.art.bytes) { $Shared.art.bytes.Length } else { 0 })
        if ($ak -ne $script:LastArtKey) { $script:LastArtKey = $ak; Show-ArtBytes $Shared.art }
    }
    if ($null -eq $st -or [object]::ReferenceEquals($st, $script:LastState)) { return }
    $script:LastState = $st
    $label = $Names[[string]$Cfg.source]
    if ($st.kind -ne $script:Kind) { $script:Kind = $st.kind; if ([string]$Cfg.theme -eq 'player') { Apply-Theme; Paint-Settings } }
    if ($st.kind -eq 'none') {
        $el.Source.Text = "NerdyTeK Music  -  $label"
        $el.Title.Text = 'Nothing playing'
        Update-Marquee
        $el.Artist.Text = $(if ($Cfg.source -eq 'auto') { 'Start Spotify, Apple Music or VLC' } else { "$label is not open (click here to switch)" })
        $script:Known = $true; $script:Playing = $false; $script:Clock.key = ''; Sync-Glow
        $el.Play.Content = [string][char]0xE768
        Show-ArtBytes $null
        Sync-Visible $false; Sync-Dance
        return
    }
    $el.Source.Text = "$($Names[$st.kind])  -  $label"
    $el.Title.Text = $(if ($st.title) { $st.title } else { 'Unknown' })
    Update-Marquee
    $el.Artist.Text = $(if ($Shared.clock.ElapsedMilliseconds -lt $script:VolMsgUntil) { $script:VolMsg } elseif ($st.note) { $st.note } else { $st.artist })
    $script:Known = ($null -ne $st.playing)
    # right after you press play / pause, the player can take a moment to report it: keep what you pressed
    if ($Shared.clock.ElapsedMilliseconds -ge $script:HoldUntil) {
        $script:Playing = $(if ($script:Known) { [bool]$st.playing } else { $true })
    }
    if ($script:Known) {
        $el.Play.Content = [string][char]$(if ($script:Playing) { 0xE769 } else { 0xE768 })
        $el.Play.ToolTip = 'Play / pause  (Ctrl+Alt+Space or Ctrl+Alt+P)'
    } else {
        $el.Play.Content = [string][char]0xE768
        $el.Play.ToolTip = 'Play / pause. VLC does not say whether it is paused: gear > Set up VLC for me fixes that.'
    }
    Set-Toggles $st.shuffle $st.repeat
    $el.Shuffle.IsEnabled = [bool]$st.canShuffle
    $el.Repeat.IsEnabled = [bool]$st.canRepeat
    $wasPlaying = $script:GlowWas
    Update-Clock $st
    Song-Changed $st.key
    Sync-Visible $script:Playing
    Sync-Dance
    if ($wasPlaying -ne $script:Playing) { $script:GlowWas = $script:Playing; Sync-Glow }
}
$script:GlowWas = $null

function Draw-Progress {
    $c = $script:Clock
    $full = $el.ProgressRow.ActualWidth
    if (-not $c.key -or $full -le 0) { $el.Progress.Width = 0; $el.Head.Visibility = 'Collapsed'; $el.ProgressRow.ToolTip = $null; return }
    $pos = Clock-Pos
    $el.Head.Visibility = $(if ($Cfg.animations) { 'Visible' } else { 'Collapsed' })
    if ($c.len -gt 0) {
        # (1.9.9) 0.0 and 1.0, not 0 and 1: with whole numbers PowerShell rounds the answer, and the line never moved
        $f = [Math]::Max(0.0, [Math]::Min(1.0, $pos / $c.len))
        $w = $full * $f
        $el.Progress.Opacity = 1
        $el.ProgressRow.ToolTip = ('{0:m\:ss} / {1:m\:ss}' -f [TimeSpan]::FromSeconds([int]$pos), [TimeSpan]::FromSeconds([int]$c.len))
    } else {
        # the player never said how long the song is: a soft full line, and the time so far
        $w = $full
        $el.Progress.Opacity = 0.35
        $el.Head.Visibility = 'Collapsed'
        $el.ProgressRow.ToolTip = ('{0:m\:ss} so far (this player does not say how long the song is)' -f [TimeSpan]::FromSeconds([int]$pos))
    }
    $el.Progress.Width = [Math]::Max(0, $w)
    $el.Head.Margin = New-Object System.Windows.Thickness ([Math]::Max(0, [Math]::Min($full - 7, $w - 3.5))), 0, 0, 0
}

# --- help, reports and linking (1.9) -------------------------------------------------------------------------
function Shared-Look {
    $t = $Themes[[string]$Cfg.theme]; if (-not $t -or -not $t.bg) { $t = $Themes.horde }
    return @{ bg = $t.bg; card = $t.card; text = $t.text; dim = $t.dim; accent = (Accent-Of $t) }
}
function Open-Report {
    if (-not $script:SharedOk) { $el.Artist.Text = 'NerdyTeK.Shared.ps1 is missing from the folder'; return }
    try {
        $extra = @("Player: $([string]$script:Kind)", "Sound reader: $([NtStage.Audio]::Mode)")
        $null = Show-NerdyReport -App 'NerdyTeK Music' -Version $Version -LogPath $LogFile -CfgPath $CfgFile -Extra $extra -Where $ReportWhere -Url $ReportUrl -Look (Shared-Look)
    } catch { Log "report window: $_" }
}
$HelpItems = @(
    @{ head = 'The bar' },
    @{ name = 'Cover and song'; text = 'What is playing. Drag anywhere on the bar to move it. Double-click the cover for full screen. Right-click the bar for a menu.' },
    @{ icon = 0xE767; name = 'Volume'; text = 'Click to mute or unmute the player. The little line next to it is the player''s own volume: drag, click or scroll on it. Only the player changes, nothing else on your PC.' },
    @{ icon = 0xE892; name = 'Back'; text = 'The song before.' },
    @{ icon = 0xE768; name = 'Play or pause'; text = 'Same as the play key on your keyboard.' },
    @{ icon = 0xE893; name = 'Next'; text = 'The next song.' },
    @{ icon = 0xE740; name = 'Full screen'; text = 'The cover, big, with visuals that move with the music. Esc or a double-click leaves it.' },
    @{ icon = 0xE713; name = 'Settings'; text = 'Looks, colors, size, what shows on the bar, full screen visuals, where the bar sits.' },
    @{ icon = 0xE711; name = 'Close'; text = 'Closes NerdyTeK Music. Your music keeps playing.' },
    @{ head = 'Full screen' },
    @{ name = 'Visuals'; text = 'Bars, mirrored bars, a wave, a ring or calm. They follow the real sound coming out of your PC. Change the look in Settings, Full screen.' },
    @{ name = 'Song name'; text = 'Fades away after a few seconds so only the visuals are left. Move the mouse to bring it back.' },
    @{ name = 'Up and Down keys'; text = 'The player''s volume.' },
    @{ head = 'Good to know' },
    @{ name = 'Which players'; text = 'Anything that shows in Windows'' own media controls: Apple Music, Spotify, a browser, and VLC once its remote is set up in Settings.' },
    @{ name = 'Games'; text = 'It sits on top of games that run in Borderless or Windowed Fullscreen. True exclusive full screen hides every overlay.' },
    @{ name = 'Something wrong?'; text = 'Settings, Report a problem builds a report you can copy. Nothing is sent by itself.' }
)
function Open-Help {
    if (-not $script:SharedOk) { $el.Artist.Text = 'NerdyTeK.Shared.ps1 is missing from the folder'; return }
    try { $null = Show-NerdyHelp -App 'NerdyTeK Music' -Items $HelpItems -Intro 'Hover any button for a line about what it does. This is the whole map.' -Look (Shared-Look) } catch { Log "help window: $_" }
}
# so NerdyTeK GoXLR can sit right under the bar when both are running: where the bar is, in a tiny file.
# Written only when it changes. Nothing else reads or needs it.
$BarFile = Join-Path $Dir 'music.bar.json'
$script:BarSig = ''
function Publish-Bar([bool]$closing = $false) {
    try {
        $vis = (-not $closing) -and $Win.IsVisible -and (-not $script:StageWin)
        $sig = '{0}|{1}|{2}|{3}|{4}' -f [int]$Win.Left, [int]$Win.Top, [int]$Win.ActualWidth, [int]$Win.ActualHeight, $vis
        if ($sig -eq $script:BarSig) { return }
        $json = '{"x":' + [int]$Win.Left + ',"y":' + [int]$Win.Top + ',"w":' + [int]$Win.ActualWidth + ',"h":' + [int]$Win.ActualHeight + ',"visible":' + $(if ($vis) { 'true' } else { 'false' }) + '}'
        [IO.File]::WriteAllText($BarFile, $json)
        $script:BarSig = $sig          # (1.9.2) only once it is really written: a write that lost a race is tried again
    } catch { }
}

# (1.9.2) the moment the bar moves, say where it is: bars linked under it then move with it instead of trailing
$Win.Add_LocationChanged({ Publish-Bar })
# (perf) the app needs about 70-100 MB to run, but .NET keeps every bit of memory it has ever touched until it is
# asked to tidy up, so it used to sit at 280-400 MB. 20 s after it starts, and then every 2 minutes when it has
# grown past 150 MB again: tidy up and hand back what is not in use. Never while a mouse button is down.
$script:MemAt = (Get-Date).AddSeconds(20); $script:MemFirst = $true
function Free-Memory {
    if ((Get-Date) -lt $script:MemAt) { return }
    $script:MemAt = (Get-Date).AddMinutes(2)
    if ([Windows.Input.Mouse]::LeftButton -eq 'Pressed') { $script:MemAt = (Get-Date).AddSeconds(10); return }
    # (1.9.6) full screen too, between two frames. The gentle kind there: .NET tidies up on the side while the visuals go on.
    if ($script:StageWin) { try { [GC]::Collect(2, [GCCollectionMode]::Forced, $false) } catch { }; return }
    try {
        if (-not $script:MemFirst -and [Diagnostics.Process]::GetCurrentProcess().WorkingSet64 -lt 150MB) { return }
        $script:MemFirst = $false
        [Runtime.GCSettings]::LargeObjectHeapCompactionMode = 'CompactOnce'
        [GC]::Collect()
        [NtWin]::Trim()
    } catch { }
}
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(100)
$timer.Add_Tick({
    try { Draw-Progress } catch { }
    Publish-Bar
    Free-Memory
    # the volume button's picture and the little slider follow the real level: after a change, and every 2 s
    # (someone may turn the player up in the player itself)
    $script:VolTick = ($script:VolTick + 1) % 20
    if ($script:VolOk -and $Cfg.showVolume -and ($script:VolDirty -or $script:VolTick -eq 0)) {
        if (-not ($script:BarVol -and $script:BarVol.IsMouseCaptured)) { $script:VolDirty = $false; try { $null = Show-Vol } catch { } }
    }
    if ($script:VolPop -and $script:VolPop.IsOpen) {
        if ($script:VolPopCard.IsMouseOver -or $el.Vol.IsMouseOver -or $script:VolPopSlider.IsMouseCaptured) { $script:VolAway = $Shared.clock.ElapsedMilliseconds }
        elseif (($Shared.clock.ElapsedMilliseconds - $script:VolAway) -gt 1200) { $script:VolPop.IsOpen = $false }
    }
    if ($Shared.clock.ElapsedMilliseconds -lt $script:PopUntil -or $script:PopUntil -eq 0) { } else { $script:PopUntil = 0; Sync-Visible $script:Playing }
    try { Apply-State } catch { Log "showing the player: $_" }
    if ($script:StageWin) { try { Sync-Stage } catch { if (-not $script:StageWarned) { $script:StageWarned = $true; Log "full screen: $_" } } }
})

# --- full screen: the cover, big, with visuals that move with the music ------------------------------------
# Ctrl+Alt+F, a double-click on the cover, the right-click menu or the tray icon. Esc, a double-click or
# Ctrl+Alt+F again leaves it. The bar steps aside while it is up. The bars, the ring and the glow are drawn
# by Stage.cs (the NtStage types); this side only fills in the song, the cover and the time.
[xml]$stageXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="NerdyTeK Music" WindowStyle="None" ResizeMode="NoResize" Background="Black" Topmost="True" ShowInTaskbar="False">
  <Window.Resources>
    <Style x:Key="Big" TargetType="Button">
      <Setter Property="Width" Value="58"/>
      <Setter Property="Height" Value="58"/>
      <Setter Property="Margin" Value="10,0,10,0"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="20"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#26FFFFFF" CornerRadius="99" BorderBrush="#33FFFFFF" BorderThickness="1">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#4DFFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="Root" ClipToBounds="True" Background="Black">
    <Grid x:Name="BgHost" Opacity="0.55" RenderTransformOrigin="0.5,0.5" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="HighQuality">
      <!-- (1.9.6) it is a blurred picture: a quarter-size copy, kept, looks the same while it drifts -->
      <Grid.CacheMode><BitmapCache RenderAtScale="0.25"/></Grid.CacheMode>
      <Grid.RenderTransform>
        <TransformGroup>
          <ScaleTransform x:Name="BgZoom" ScaleX="1.25" ScaleY="1.25"/>
          <TranslateTransform x:Name="BgShift"/>
        </TransformGroup>
      </Grid.RenderTransform>
      <Image x:Name="BgArtA" Stretch="UniformToFill"/>
      <Image x:Name="BgArtB" Stretch="UniformToFill" Opacity="0"/>
    </Grid>
    <Image x:Name="BgGif" Stretch="UniformToFill" Visibility="Collapsed" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="HighQuality"/>
    <Rectangle IsHitTestVisible="False">
      <Rectangle.Fill>
        <RadialGradientBrush RadiusX="0.8" RadiusY="0.8">
          <GradientStop Color="#40000000" Offset="0"/>
          <GradientStop Color="#D9000000" Offset="1"/>
        </RadialGradientBrush>
      </Rectangle.Fill>
    </Rectangle>
    <Canvas x:Name="DustCanvas" IsHitTestVisible="False"/>
    <Canvas x:Name="BarsCanvas" VerticalAlignment="Bottom" Height="240" Margin="70,0,70,40" IsHitTestVisible="False" Opacity="0.92" ClipToBounds="True"/>
    <Canvas x:Name="WaveCanvas" VerticalAlignment="Bottom" Height="240" Margin="0,0,0,0" IsHitTestVisible="False" Opacity="0.9" ClipToBounds="True"/>
    <Rectangle VerticalAlignment="Bottom" Height="60" IsHitTestVisible="False">
      <Rectangle.Fill>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
          <GradientStop Color="#00000000" Offset="0"/>
          <GradientStop Color="#B3000000" Offset="1"/>
        </LinearGradientBrush>
      </Rectangle.Fill>
    </Rectangle>
    <Canvas x:Name="RingCanvas" IsHitTestVisible="False"/>
    <Grid x:Name="SpkL" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="60,0,0,60" Width="190" Height="290" Visibility="Collapsed" IsHitTestVisible="False" RenderTransformOrigin="0.5,0.5">
      <Grid.RenderTransform><ScaleTransform x:Name="SpkLZoom" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
      <Border CornerRadius="22" Background="#E612121A" BorderBrush="#33FFFFFF" BorderThickness="2"/>
      <Ellipse Width="52" Height="52" VerticalAlignment="Top" Margin="0,24,0,0" Fill="#FF1E1E26" Stroke="#44FFFFFF" StrokeThickness="2"/>
      <Grid Width="146" Height="146" VerticalAlignment="Bottom" Margin="0,0,0,24" RenderTransformOrigin="0.5,0.5">
        <Grid.RenderTransform><ScaleTransform x:Name="ConeLZoom" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
        <Ellipse x:Name="ConeLRim" Fill="#FF1E1E26" Stroke="#FF4D4D" StrokeThickness="5"/>
        <Ellipse Width="96" Height="96" Fill="#FF2C2C36"/>
        <Ellipse x:Name="ConeLCap" Width="38" Height="38" Fill="#FF4D4D" Opacity="0.85"/>
      </Grid>
    </Grid>
    <Grid x:Name="SpkR" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,60,60" Width="190" Height="290" Visibility="Collapsed" IsHitTestVisible="False" RenderTransformOrigin="0.5,0.5">
      <Grid.RenderTransform><ScaleTransform x:Name="SpkRZoom" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
      <Border CornerRadius="22" Background="#E612121A" BorderBrush="#33FFFFFF" BorderThickness="2"/>
      <Ellipse Width="52" Height="52" VerticalAlignment="Top" Margin="0,24,0,0" Fill="#FF1E1E26" Stroke="#44FFFFFF" StrokeThickness="2"/>
      <Grid Width="146" Height="146" VerticalAlignment="Bottom" Margin="0,0,0,24" RenderTransformOrigin="0.5,0.5">
        <Grid.RenderTransform><ScaleTransform x:Name="ConeRZoom" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
        <Ellipse x:Name="ConeRRim" Fill="#FF1E1E26" Stroke="#FF4D4D" StrokeThickness="5"/>
        <Ellipse Width="96" Height="96" Fill="#FF2C2C36"/>
        <Ellipse x:Name="ConeRCap" Width="38" Height="38" Fill="#FF4D4D" Opacity="0.85"/>
      </Grid>
    </Grid>
    <Canvas x:Name="NoteCanvas" IsHitTestVisible="False"/>
    <StackPanel x:Name="Center" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="0,0,0,70">
      <Grid x:Name="CoverWrap" HorizontalAlignment="Center" RenderTransformOrigin="0.5,0.5">
        <Grid.RenderTransform><ScaleTransform x:Name="CoverIn" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
        <!-- (1.9.6) the glow is blurred once and that picture is kept. With the blur on the same element that pulses, it was
             blurred again in every frame. -->
        <Grid x:Name="GlowBox" Width="420" Height="420" Opacity="0.4" RenderTransformOrigin="0.5,0.5" HorizontalAlignment="Center" IsHitTestVisible="False">
          <Grid.CacheMode><BitmapCache RenderAtScale="0.5"/></Grid.CacheMode>
          <Grid.RenderTransform><ScaleTransform x:Name="GlowZoom" ScaleX="1.05" ScaleY="1.05"/></Grid.RenderTransform>
          <Border x:Name="GlowFill" CornerRadius="40" Background="#FF4D4D">
            <Border.Effect><BlurEffect Radius="90" RenderingBias="Performance"/></Border.Effect>
          </Border>
        </Grid>
        <Border x:Name="CoverBox" Width="420" Height="420" CornerRadius="22" Background="#22FFFFFF" RenderTransformOrigin="0.5,0.5" HorizontalAlignment="Center">
          <Border.RenderTransform><ScaleTransform x:Name="CoverPulse" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
          <Image x:Name="NoArtLogo" Width="160" Height="160" Opacity="0.85"/>
        </Border>
        <!-- (1.9.7) the record player. The turning part is kept as a finished picture, so turning it costs next to nothing. -->
        <Viewbox x:Name="Vinyl" Width="420" Height="420" HorizontalAlignment="Center" RenderTransformOrigin="0.5,0.5" Visibility="Collapsed" IsHitTestVisible="False">
          <Grid Width="420" Height="420">
            <Border CornerRadius="22" BorderBrush="#40FFFFFF" BorderThickness="2">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                  <GradientStop Color="#FF2E2C36" Offset="0"/><GradientStop Color="#FF17161C" Offset="1"/>
                </LinearGradientBrush>
              </Border.Background>
            </Border>
            <Ellipse Width="362" Height="362" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="9,29,0,0" Fill="#FF0C0C10" Stroke="#FF55535F" StrokeThickness="3"/>
            <Grid Width="348" Height="348" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="16,36,0,0" RenderTransformOrigin="0.5,0.5">
              <Grid.CacheMode><BitmapCache RenderAtScale="1.5"/></Grid.CacheMode>
              <Grid.RenderTransform><RotateTransform x:Name="VinylTurn" Angle="0"/></Grid.RenderTransform>
              <Ellipse Fill="#FF08080A"/>
              <Ellipse Margin="8" Stroke="#1EFFFFFF" StrokeThickness="1"/>
              <Ellipse Margin="15" Stroke="#12FFFFFF" StrokeThickness="2"/>
              <Ellipse Margin="23" Stroke="#1CFFFFFF" StrokeThickness="1"/>
              <Ellipse Margin="31" Stroke="#12FFFFFF" StrokeThickness="2"/>
              <Ellipse Margin="39" Stroke="#1CFFFFFF" StrokeThickness="1"/>
              <Ellipse Margin="47" Stroke="#12FFFFFF" StrokeThickness="2"/>
              <Ellipse Margin="55" Stroke="#24FFFFFF" StrokeThickness="1"/>
              <Ellipse Margin="63" Stroke="#12FFFFFF" StrokeThickness="2"/>
              <Ellipse Margin="71" Stroke="#1CFFFFFF" StrokeThickness="1"/>
              <Ellipse Margin="79" Stroke="#12FFFFFF" StrokeThickness="2"/>
              <Ellipse x:Name="VinylLabel" Width="156" Height="156" Fill="#FF2C2C36" Stroke="#66000000" StrokeThickness="3"/>
            </Grid>
            <!-- the light on the record stays still while it turns -->
            <Ellipse Width="348" Height="348" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="16,36,0,0">
              <Ellipse.Fill>
                <LinearGradientBrush StartPoint="0,0.15" EndPoint="1,0.85">
                  <GradientStop Color="#00FFFFFF" Offset="0.30"/><GradientStop Color="#24FFFFFF" Offset="0.47"/>
                  <GradientStop Color="#24FFFFFF" Offset="0.53"/><GradientStop Color="#00FFFFFF" Offset="0.70"/>
                </LinearGradientBrush>
              </Ellipse.Fill>
            </Ellipse>
            <Ellipse Width="12" Height="12" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="184,204,0,0" Fill="#FFD8D8DE" Stroke="#FF000000" StrokeThickness="1"/>
            <Ellipse Width="50" Height="50" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="347,55,0,0" Fill="#FF26252D" Stroke="#FF55535F" StrokeThickness="2"/>
            <Canvas HorizontalAlignment="Left" VerticalAlignment="Top" Width="0" Height="0" Margin="372,80,0,0">
              <Canvas.RenderTransform><RotateTransform x:Name="VinylArm" Angle="-4"/></Canvas.RenderTransform>
              <Rectangle Canvas.Left="-9" Canvas.Top="-38" Width="18" Height="24" RadiusX="4" RadiusY="4" Fill="#FF8C8A96"/>
              <Rectangle Canvas.Left="-3" Canvas.Top="-18" Width="6" Height="200" RadiusX="3" RadiusY="3" Fill="#FFC9C8D0"/>
              <Rectangle x:Name="VinylHead" Canvas.Left="-8" Canvas.Top="176" Width="16" Height="32" RadiusX="4" RadiusY="4" Fill="#FF4D4D"/>
              <Ellipse Canvas.Left="-10" Canvas.Top="-10" Width="20" Height="20" Fill="#FFE4E3EA" Stroke="#FF55535F" StrokeThickness="2"/>
            </Canvas>
          </Grid>
        </Viewbox>
      </Grid>
      <StackPanel x:Name="SongText">
      <StackPanel.RenderTransform><TranslateTransform x:Name="SongShift"/></StackPanel.RenderTransform>
      <TextBlock x:Name="STitle" Margin="0,34,0,0" FontFamily="Segoe UI Semibold" FontSize="40" Foreground="White"
                 HorizontalAlignment="Center" TextAlignment="Center" TextTrimming="CharacterEllipsis" MaxWidth="1100"/>
      <TextBlock x:Name="SArtist" Margin="0,6,0,0" FontFamily="Segoe UI" FontSize="22" Foreground="#CCFFFFFF"
                 HorizontalAlignment="Center" TextAlignment="Center" TextTrimming="CharacterEllipsis" MaxWidth="1100"/>
      </StackPanel>
      <Grid x:Name="SProgRow" Width="560" Margin="0,26,0,0" HorizontalAlignment="Center">
        <Grid.RowDefinitions><RowDefinition Height="6"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <Border Background="#33FFFFFF" CornerRadius="3"/>
        <Border x:Name="SProg" Background="#FF4D4D" CornerRadius="3" HorizontalAlignment="Left" Width="0"/>
        <TextBlock x:Name="SPos" Grid.Row="1" Margin="0,8,0,0" FontFamily="Segoe UI" FontSize="14" Foreground="#AAFFFFFF" HorizontalAlignment="Left"/>
        <TextBlock x:Name="SLen" Grid.Row="1" Margin="0,8,0,0" FontFamily="Segoe UI" FontSize="14" Foreground="#AAFFFFFF" HorizontalAlignment="Right"/>
      </Grid>
      <StackPanel x:Name="SControls" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,18,0,0">
        <Button x:Name="SPrev" Style="{StaticResource Big}" Content="&#xE892;" ToolTip="Previous (Left arrow)"/>
        <Button x:Name="SPlay" Style="{StaticResource Big}" Content="&#xE768;" Width="74" Height="74" FontSize="28" ToolTip="Play / pause (Space)" RenderTransformOrigin="0.5,0.5">
          <Button.RenderTransform><ScaleTransform x:Name="SPlayZoom" ScaleX="1" ScaleY="1"/></Button.RenderTransform>
        </Button>
        <Button x:Name="SNext" Style="{StaticResource Big}" Content="&#xE893;" ToolTip="Next (Right arrow)"/>
        <Slider x:Name="SVol" Width="150" Minimum="0" Maximum="1" VerticalAlignment="Center" Margin="16,0,0,0" Focusable="False" Visibility="Collapsed"
                ToolTip="The player's own volume (Up / Down arrows too). Only the player changes."/>
      </StackPanel>
    </StackPanel>
    <StackPanel x:Name="SHeader" Orientation="Horizontal" VerticalAlignment="Top" HorizontalAlignment="Left" Margin="40,32,0,0">
      <Image x:Name="SLogo" Width="34" Height="34" Margin="0,0,12,0"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock Text="NerdyTeK Music" FontFamily="Segoe UI Semibold" FontSize="18" Foreground="White"/>
        <TextBlock x:Name="SSource" FontFamily="Segoe UI" FontSize="13" Foreground="#AAFFFFFF"/>
      </StackPanel>
    </StackPanel>
    <StackPanel x:Name="STopRight" Orientation="Horizontal" VerticalAlignment="Top" HorizontalAlignment="Right" Margin="0,28,32,0">
      <TextBlock x:Name="SClock" FontFamily="Segoe UI Light" FontSize="34" Foreground="White" VerticalAlignment="Center" Margin="0,0,18,0"/>
      <Button x:Name="SGear" Style="{StaticResource Big}" Content="&#xE713;" Width="46" Height="46" FontSize="16" ToolTip="Full screen looks: style, colors, how lively, how smooth..."/>
      <Button x:Name="SClose" Style="{StaticResource Big}" Content="&#xE73F;" Width="46" Height="46" FontSize="16" ToolTip="Leave full screen (Esc)"/>
    </StackPanel>
    <Image x:Name="SDancer" Width="150" Height="150" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,40,80" Visibility="Collapsed" IsHitTestVisible="False" RenderTransformOrigin="0.5,1">
      <Image.RenderTransform><ScaleTransform x:Name="SDancerZoom" ScaleX="1" ScaleY="1"/></Image.RenderTransform>
    </Image>
    <Rectangle x:Name="BeatFlash" Fill="White" Opacity="0" IsHitTestVisible="False"/>
    <TextBlock x:Name="SHint" VerticalAlignment="Bottom" HorizontalAlignment="Center" Margin="0,0,0,18" FontFamily="Segoe UI" FontSize="13" Foreground="#99FFFFFF"
               Text="Esc, double-click or Ctrl+Alt+F to leave     Space: play / pause     Left / Right: previous / next"/>
  </Grid>
</Window>
'@

$script:StageWin = $null
$script:St = @{}
$script:Viz = $null
$script:StageArtKey = $null
$script:StageMoved = 0
$script:StageOpened = 0
$script:StageWarned = $false
$script:StageLogged = $false
$script:StageSong = $null
$script:StageIdle = $false
$script:StageBg = 'A'
$script:StageFade = $null
$script:StageTextHidden = $false; $script:StageSongAt = 0
$script:VolSyncAt = -2000

function Stage-Mode { switch ([string]$Cfg.fsViz) { 'mirror' { 1 } 'wave' { 2 } 'ring' { 3 } 'calm' { 4 } default { 0 } } }
function Stage-ColorMode { switch ([string]$Cfg.fsColor) { 'cover' { 1 } 'rainbow' { 2 } 'white' { 3 } default { 0 } } }
$script:CoverColor = $null

# every full screen setting, straight into the drawing (called when it opens and whenever a setting changes)
function Apply-StageLook {
    if (-not $script:StageWin) { return }
    $v = $script:Viz
    if ($v) {
        $v.Style = [int](Stage-Mode)
        $v.ColorMode = [int](Stage-ColorMode)
        $v.BarCount = [int]$Cfg.fsCount
        $v.Lively = [double]$Cfg.fsLively
        $v.Smooth = [double]$Cfg.fsSmooth
        $v.GlowAmount = [double]$Cfg.fsGlow
        $v.Brightness = [double]$Cfg.fsBright
        $v.Caps = [bool]$Cfg.fsCaps; $v.Dust = [bool]$Cfg.fsDust; $v.Beat = [bool]$Cfg.fsBeat; $v.Spin = [bool]$Cfg.fsSpin
        $v.Refresh()
    } else { $script:St.BgHost.Opacity = [double]$Cfg.fsBright }
    $script:St.SClock.Visibility = $(if ($Cfg.fsClock) { 'Visible' } else { 'Collapsed' })
    $St = $script:St
    # (Hidden, not Collapsed: the ring and the text keep their places around where the cover would be)
    $St.CoverWrap.Visibility = $(if ($Cfg.fsShowCover) { 'Visible' } else { 'Hidden' })
    $sp = $(if ($Cfg.fsSpeakers -and $v) { 'Visible' } else { 'Collapsed' })
    $St.SpkL.Visibility = $sp; $St.SpkR.Visibility = $sp
    # (1.9.7) the record player stands in for the cover (which keeps its place, so the ring stays round it)
    $vinyl = ([string]$Cfg.fsCoverAs -eq 'vinyl')
    $St.Vinyl.Visibility = $(if ($vinyl) { 'Visible' } else { 'Collapsed' })
    $St.CoverBox.Visibility = $(if ($vinyl) { 'Hidden' } else { 'Visible' })
    if ($v) { $v.Vinyl = [bool]($vinyl -and $Cfg.fsShowCover); $v.Notes = [bool]$Cfg.fsNotes }
    if ($v) { $v.Speakers = [bool]$Cfg.fsSpeakers; $v.FlashOn = [bool]$Cfg.fsFlash }
    Stage-Media
    Paint-Stage
    Start-Drift
}

function Paint-Stage {
    if (-not $script:StageWin) { return }
    $t = $Themes[[string]$Cfg.theme]; if (-not $t -or -not $t.bg) { $t = $Themes.horde }
    $hex = Accent-Of $t
    $c = [System.Windows.Media.ColorConverter]::ConvertFromString($hex)
    $cc = $(if ($script:CoverColor) { $script:CoverColor } else { $c })
    $lead = $(if ([string]$Cfg.fsColor -eq 'cover') { $cc } else { $c })
    $script:St.SProg.Background = New-Object System.Windows.Media.SolidColorBrush $lead
    if ($script:St.ConeLRim) {
        $lb = New-Object System.Windows.Media.SolidColorBrush $lead
        $script:St.ConeLRim.Stroke = $lb; $script:St.ConeRRim.Stroke = $lb; $script:St.ConeLCap.Fill = $lb; $script:St.ConeRCap.Fill = $lb
        $script:St.VinylHead.Fill = $lb
    }
    if ($script:Viz) { $script:Viz.SetColors($c, $cc) }
    else { $script:St.GlowFill.Background = New-Object System.Windows.Media.SolidColorBrush $lead }
}

# the blurred cover behind everything drifts and breathes, very slowly
function Start-Drift {
    $St = $script:St
    if (-not $St.BgZoom) { return }
    $moves = @(
        @($St.BgZoom, [System.Windows.Media.ScaleTransform]::ScaleXProperty, 1.2, 1.38, 26000),
        @($St.BgZoom, [System.Windows.Media.ScaleTransform]::ScaleYProperty, 1.2, 1.38, 26000),
        @($St.BgShift, [System.Windows.Media.TranslateTransform]::XProperty, -40, 40, 33000),
        @($St.BgShift, [System.Windows.Media.TranslateTransform]::YProperty, -20, 20, 29000)
    )
    foreach ($m in $moves) {
        if ($Cfg.fsDrift) {
            $a = Tween $m[2] $m[3] $m[4] $null
            $a.AutoReverse = $true
            $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
            $m[0].BeginAnimation($m[1], $a)
        } else { $m[0].BeginAnimation($m[1], $null) }
    }
}

# the cover at full size: the bar keeps a small copy, this one is decoded at its real size
function Stage-Art($art) {
    $St = $script:St
    $img = $null
    if ($art -and $art.bytes) {
        try {
            $mem = New-Object System.IO.MemoryStream (, [byte[]]$art.bytes)
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.StreamSource = $mem; $bmp.EndInit(); $bmp.Freeze()
            $img = $bmp
        } catch { Log "full screen cover: $_" }
    }
    if ($img) {
        $br = New-Object System.Windows.Media.ImageBrush $img
        $br.Stretch = 'UniformToFill'
        $br.Freeze()
        $St.CoverBox.Background = $br
        $St.VinylLabel.Fill = $br
        $St.NoArtLogo.Visibility = 'Collapsed'
    } else {
        $St.CoverBox.Background = Brush '#22FFFFFF'
        $St.VinylLabel.Fill = $(if ($script:LogoImg) { New-Object System.Windows.Media.ImageBrush $script:LogoImg } else { Brush '#FF2C2C36' })
        $St.NoArtLogo.Visibility = 'Visible'
    }
    # the cover's own color (for "the color of the cover"), and a soft blurred copy for the background, made
    # once here so nothing has to blur every frame
    $soft = $null
    $script:CoverColor = $null
    $pic = $(if ($img) { $img } else { $script:LogoImg })
    if ($script:StageOk -and $pic) {
        try { $soft = [NtStage.Viz]::Soften($pic) } catch { Log "full screen background: $_" }
        try { if ($img) { $script:CoverColor = [NtStage.Viz]::Dominant($img) } } catch { }
    }
    Paint-Stage
    # the blurred background: the new picture fades in over the old one
    $op = [System.Windows.UIElement]::OpacityProperty
    $in = $(if ($script:StageBg -eq 'A') { $St.BgArtB } else { $St.BgArtA })
    $out = $(if ($script:StageBg -eq 'A') { $St.BgArtA } else { $St.BgArtB })
    $script:StageBg = $(if ($script:StageBg -eq 'A') { 'B' } else { 'A' })
    $in.Source = $(if ($soft) { $soft } else { $pic })
    if ($Cfg.animations) {
        $in.BeginAnimation($op, (Tween $in.Opacity 1 1400 (Ease-Out)))
        $out.BeginAnimation($op, (Tween $out.Opacity 0 1400 (Ease-Out)))
        $St.CoverBox.BeginAnimation($op, (Tween 0.2 1 700 (Ease-Out)))
        $z = Tween 0.92 1 900 (New-Object System.Windows.Media.Animation.BackEase -Property @{ EasingMode = 'EaseOut'; Amplitude = 0.3 })
        $St.CoverIn.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $z)
        $St.CoverIn.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $z)
    } else { $in.BeginAnimation($op, $null); $out.BeginAnimation($op, $null); $in.Opacity = 1; $out.Opacity = 0 }
}

# your dancer file (Dancer: My own file) as the background and/or in the corner. A GIF keeps moving.
function Set-StageImage($img, [bool]$on) {
    $src = [System.Windows.Controls.Image]::SourceProperty
    try { $img.BeginAnimation($src, $null) } catch { }
    $img.Source = $null
    $img.Visibility = 'Collapsed'
    if (-not $on) { return $false }
    if ($script:GifAnim) { try { $img.BeginAnimation($src, $script:GifAnim) } catch { Log "full screen GIF: $_"; return $false } }
    elseif ($el.Pic.Source) { $img.Source = $el.Pic.Source }
    else { return $false }
    $img.Visibility = 'Visible'
    return $true
}
function Stage-Media {
    $St = $script:St
    if (-not $St.BgGif) { return }
    $bg = Set-StageImage $St.BgGif ([bool]$Cfg.fsGifBg)
    $St.BgGif.Opacity = [Math]::Min(1.0, [double]$Cfg.fsBright + 0.3)
    $St.BgHost.Visibility = $(if ($bg) { 'Collapsed' } else { 'Visible' })
    $null = Set-StageImage $St.SDancer ([bool]$Cfg.fsDancer)
}
$script:VolBusy = $false
function Stage-VolSync {
    $St = $script:St
    if (-not $St.SVol) { return }
    $v = Vol-Get
    $St.SVol.Visibility = 'Collapsed'
    if (-not $St.VolSlider) { return }
    $St.VolSlider.Visibility = $(if ($v -ge 0 -and $Cfg.showVolume) { 'Visible' } else { 'Collapsed' })
    if ($v -ge 0 -and -not $St.VolSlider.IsMouseCaptured) { VolSlider-Show $St.VolSlider $v }
}
function Stage-VolStep([double]$d) {
    $v = Vol-Get
    if ($v -lt 0) { return }
    $null = Vol-Set ([Math]::Round([Math]::Max(0.0, [Math]::Min(1.0, $v + $d)), 2))
    Stage-VolSync
}

function Open-Stage {
    if ($script:StageWin) { try { $script:StageWin.Activate() } catch { }; return }
    try {
        $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $stageXaml))
        $script:St = @{}
        Finish-StageFade
        foreach ($n in 'Root', 'BgHost', 'BgArtA', 'BgArtB', 'BgZoom', 'BgShift', 'DustCanvas', 'BarsCanvas', 'WaveCanvas', 'RingCanvas', 'CoverWrap', 'CoverIn',
                       'CoverBox', 'GlowBox', 'GlowFill', 'GlowZoom', 'CoverPulse', 'SGear', 'NoArtLogo', 'SongText', 'SongShift', 'SPlayZoom',
                       'STitle', 'SArtist', 'SProgRow', 'SProg', 'SPos', 'SLen', 'SControls', 'SPrev', 'SPlay', 'SNext', 'SHeader',
                       'SLogo', 'SSource', 'STopRight', 'SClock', 'SClose', 'SHint',
                       'BgGif', 'SpkL', 'SpkR', 'SpkLZoom', 'SpkRZoom', 'ConeLZoom', 'ConeRZoom', 'ConeLRim', 'ConeRRim', 'ConeLCap', 'ConeRCap',
                       'SDancer', 'SDancerZoom', 'BeatFlash', 'SVol', 'NoteCanvas', 'Vinyl', 'VinylTurn', 'VinylArm', 'VinylLabel', 'VinylHead') {
            $script:St[$n] = $sw.FindName($n)
        }
        $St = $script:St
        # cover the whole screen the bar is on (taskbar included)
        $scale = 1.0
        try { $src = [System.Windows.PresentationSource]::FromVisual($Win); if ($src) { $scale = $src.CompositionTarget.TransformToDevice.M11 } } catch { }
        $scr = [System.Windows.Forms.Screen]::PrimaryScreen
        try {
            $pt = New-Object System.Drawing.Point ([int](($Win.Left + 20) * $scale)), ([int](($Win.Top + 20) * $scale))
            $scr = [System.Windows.Forms.Screen]::FromPoint($pt)
        } catch { }
        $b = $scr.Bounds
        $sw.Left = $b.Left / $scale; $sw.Top = $b.Top / $scale
        $sw.Width = $b.Width / $scale; $sw.Height = $b.Height / $scale
        $side = [Math]::Max(220, [Math]::Min(560, [Math]::Min($sw.Height * 0.42, $sw.Width * 0.32)))
        $St.CoverBox.Width = $side; $St.CoverBox.Height = $side
        $St.GlowBox.Width = $side; $St.GlowBox.Height = $side
        $St.Vinyl.Width = $side; $St.Vinyl.Height = $side; $St.Vinyl.RenderTransform = $St.CoverPulse
        $St.WaveCanvas.Height = [Math]::Max(120, $sw.Height * 0.26)
        $St.STitle.FontSize = [Math]::Max(24, $side / 10.5)
        $St.SArtist.FontSize = [Math]::Max(15, $side / 19)
        $St.BarsCanvas.Height = [Math]::Max(120, $sw.Height * 0.24)
        if ($script:LogoImg) { $St.SLogo.Source = $script:LogoImg; $St.NoArtLogo.Source = $script:LogoImg; $sw.Icon = $script:LogoImg }

        $St.SPrev.Add_Click({ Do-Action 'prev' })
        $St.SPlay.Add_Click({ Do-Action 'toggle'; Animate-Press $script:St.SPlayZoom })
        $St.SNext.Add_Click({ Do-Action 'next' })
        $St.VolSlider = New-VolSlider 180 ([System.Windows.Media.Brushes]::White)
        $St.VolSlider.Margin = New-Object System.Windows.Thickness 22, 0, 0, 0; $St.VolSlider.Visibility = 'Collapsed'
        $St.VolSlider.ToolTip = "The player's own volume (Up / Down arrows too). Only the player changes."
        $null = $St.SControls.Children.Add($St.VolSlider)
        $St.SClose.Add_Click({ Close-Stage })
        $St.SGear.Add_Click({ Show-Settings 'H8' })
        $sw.Add_KeyDown({
            param($sender, $e)
            switch ([string]$e.Key) {
                'Escape' { Close-Stage }
                'Space' { Do-Action 'toggle'; Animate-Press $script:St.SPlayZoom }
                'Right' { Do-Action 'next' }
                'Left' { Do-Action 'prev' }
                'Up' { Stage-VolStep 0.05 }
                'Down' { Stage-VolStep -0.05 }
            }
        })
        # (the buttons keep their own clicks, so a double-click on one of them does not close it)
        $St.Root.Add_MouseLeftButtonDown({ param($sender, $e) if ($e.ClickCount -ge 2) { Close-Stage } })
        $sw.Add_MouseMove({ $script:StageMoved = $Shared.clock.ElapsedMilliseconds })
        # closed some other way (Alt+F4): tidy up straight away
        $sw.Add_Closed({ if ($script:StageWin) { $script:StageWin = $null; Stage-Cleanup; $script:St = @{}; Sync-Visible $script:Playing } })

        $script:StageWin = $sw
        $script:StageArtKey = '-'
        $script:StageOpened = $Shared.clock.ElapsedMilliseconds
        $script:StageMoved = $Shared.clock.ElapsedMilliseconds
        $script:StageLogged = $false
        if ($script:StageOk) {
            try {
                [NtStage.Audio]::Start()
                $script:Viz = New-Object NtStage.Viz $St.BarsCanvas, $St.RingCanvas, $St.DustCanvas, $St.WaveCanvas, $St.CoverBox, $St.BgHost, $St.GlowBox, $St.GlowZoom, $St.CoverPulse
                $script:Viz.AttachProgress($St.SProg, [double]$St.SProgRow.Width)
                $script:Viz.SpeakerL = $St.SpkLZoom; $script:Viz.SpeakerR = $St.SpkRZoom
                $script:Viz.ConeL = $St.ConeLZoom; $script:Viz.ConeR = $St.ConeRZoom
                $script:Viz.AttachNotes($St.NoteCanvas, $St.SpkL, $St.SpkR)
                $script:Viz.Record = $St.VinylTurn; $script:Viz.Arm = $St.VinylArm
                $script:Viz.Flash = $St.BeatFlash; $script:Viz.DancerPulse = $St.SDancerZoom
                $script:Viz.Start()
            } catch { Log "full screen visuals: $_"; $script:Viz = $null }
        }
        if (-not $script:Viz) {
            # no visuals: still the big cover, with a real blur on the background instead of the pre-made one
            $St.BarsCanvas.Visibility = 'Collapsed'; $St.RingCanvas.Visibility = 'Collapsed'; $St.DustCanvas.Visibility = 'Collapsed'; $St.WaveCanvas.Visibility = 'Collapsed'
            $b2 = New-Object System.Windows.Media.Effects.BlurEffect; $b2.Radius = 80; $St.BgHost.Effect = $b2
        }
        $script:StageSong = $null
        $script:StageIdle = $false
        $script:StageTextHidden = $false
        $script:StageSongAt = $Shared.clock.ElapsedMilliseconds
        $script:StageWin = $sw
        Apply-StageLook
        Sync-Visible $script:Playing
        # it fades in, and the cover grows into place
        if ($Cfg.animations) {
            $St.Root.Opacity = 0
            $St.Root.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween 0 1 450 (Ease-Out)))
            $g = Tween 0.8 1 900 (New-Object System.Windows.Media.Animation.BackEase -Property @{ EasingMode = 'EaseOut'; Amplitude = 0.35 })
            $St.CoverIn.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $g)
            $St.CoverIn.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $g)
        }
        $sw.Show()
        $sw.Activate()
        Sync-Stage
    } catch {
        Log "full screen: $_"
        $script:StageWin = $null
        if ($script:Viz) { try { $script:Viz.Stop() } catch { } }
        $script:Viz = $null
        if ($script:StageOk) { try { [NtStage.Audio]::Stop() } catch { } }
    }
}

function Stage-Cleanup {
    try { if ($script:Viz) { $script:Viz.Stop() } } catch { }
    $script:Viz = $null
    if ($script:StageOk) { try { [NtStage.Audio]::Stop() } catch { } }
}
# a fade that is still running when the full screen is opened again finishes at once
function Finish-StageFade {
    $f = $script:StageFade
    if (-not $f) { return }
    $script:StageFade = $null
    try { $f.timer.Stop() } catch { }
    Stage-Cleanup
    try { $f.win.Close() } catch { }
}
function Close-Stage {
    $sw = $script:StageWin
    if (-not $sw) { return }
    $script:StageWin = $null
    $root = $script:St.Root
    $script:St = @{}
    Sync-Visible $script:Playing
    if (-not $Cfg.animations -or -not $root) { Stage-Cleanup; try { $sw.Close() } catch { }; return }
    # fade out, then close (a timer, so it always finishes even if the animation is cut short)
    try { $root.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween $root.Opacity 0 280 $null)) } catch { }
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:StageFade = @{ win = $sw; timer = $t }
    $t.Add_Tick({ Finish-StageFade })
    $t.Start()
}
function Toggle-Stage { if ($script:StageWin) { Close-Stage } else { Open-Stage } }

function Fmt-Time($sec) {
    $duration = [TimeSpan]::FromSeconds([Math]::Floor([Math]::Max(0.0, [double]$sec)))
    if ($duration.TotalHours -ge 1) { return ('{0}:{1:mm\:ss}' -f [Math]::Floor($duration.TotalHours), $duration) }
    return ('{0:m\:ss}' -f $duration)
}

# every tenth of a second while it is up: the song, the cover, the time; the controls and the pointer step
# aside when the mouse has not moved for three seconds
function Sync-Stage {
    $St = $script:St
    if (-not $script:StageWin -or -not $St.STitle) { return }
    $song = [string]$el.Title.Text + '|' + [string]$el.Artist.Text
    if ($song -ne $script:StageSong) {
        $first = ($null -eq $script:StageSong)
        $script:StageSong = $song
        $script:StageSongAt = $Shared.clock.ElapsedMilliseconds
        if ($Cfg.animations -and -not $first) {
            # the new song's name slides up into place
            $St.SongText.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween 0 1 650 (Ease-Out)))
            $St.SongShift.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, (Tween 26 0 650 (Ease-Out)))
        }
    }
    $St.STitle.Text = $el.Title.Text
    $St.SArtist.Text = $(if ($Cfg.showArtist) { $el.Artist.Text } else { '' })
    $St.SSource.Text = $el.Source.Text
    $St.SPlay.Content = $el.Play.Content
    if ($Cfg.fsClock) { $St.SClock.Text = [DateTime]::Now.ToString('h:mm') }
    if (($Shared.clock.ElapsedMilliseconds - $script:VolSyncAt) -gt 1500) { $script:VolSyncAt = $Shared.clock.ElapsedMilliseconds; Stage-VolSync }
    $art = $Shared.art
    $key = $(if ($art -and $art.bytes) { [string]$art.key + '|' + [string]$art.sig + '|' + $art.bytes.Length } else { '' })
    if ($key -ne $script:StageArtKey) { $script:StageArtKey = $key; Stage-Art $art }
    $c = $script:Clock
    if ($c.key) {
        $pos = Clock-Pos
        $St.SPos.Text = Fmt-Time $pos
        $St.SLen.Text = $(if ($c.len -gt 0) { Fmt-Time $c.len } else { '' })
        # the line itself is drawn every frame by the visuals, so it glides instead of stepping
        if ($script:Viz) { $script:Viz.SetProgress([double]$pos, [double]$c.len, [bool]($script:Playing -and $c.playing)) }
        elseif ($c.len -gt 0) { $St.SProg.Width = $St.SProgRow.Width * [Math]::Max(0.0, [Math]::Min(1.0, $pos / $c.len)) }
        else { $St.SProg.Width = 0 }
    } else {
        $St.SPos.Text = ''; $St.SLen.Text = ''
        if ($script:Viz) { $script:Viz.SetProgress(0.0, 0.0, $false) } else { $St.SProg.Width = 0 }
    }
    $idle = ($Shared.clock.ElapsedMilliseconds - $script:StageMoved) -gt 3000
    if ($idle -ne $script:StageIdle) {
        $script:StageIdle = $idle
        $want = $(if ($idle) { 0.0 } else { 1.0 })
        $ms = $(if ($idle) { 900 } else { 250 })
        foreach ($n in 'SControls', 'SHeader', 'STopRight', 'SHint') {
            $St[$n].BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween $St[$n].Opacity $want $ms (Ease-Out)))
        }
        # (not while the settings are open over it: the pointer is needed there)
        $script:StageWin.Cursor = $(if ($idle -and -not $script:SetWin) { [System.Windows.Input.Cursors]::None } else { $null })
    }
    # (1.8.4) the song's name and the time line fade away too, leaving only the effects. They come back when the
    # mouse moves, and for six seconds whenever a new song starts.
    $hideText = [bool]($Cfg.fsFadeText -and $idle -and ($Shared.clock.ElapsedMilliseconds - $script:StageSongAt) -gt 6000)
    if ($hideText -ne $script:StageTextHidden) {
        $script:StageTextHidden = $hideText
        $want = $(if ($hideText) { 0.0 } else { 1.0 })
        foreach ($n in 'SongText', 'SProgRow') {
            $St[$n].BeginAnimation([System.Windows.UIElement]::OpacityProperty, (Tween $St[$n].Opacity $want $(if ($hideText) { 1400 } else { 300 }) (Ease-Out)))
        }
    }
    if ($script:Viz) { $script:Viz.Playing = [bool]$script:Playing }
    # (1.9.5) every 30 s in full screen: how smooth the visuals were, and how many big memory clean-ups .NET did
    if ([string]$script:StageLogged -eq 'twice' -and $script:Viz -and ($Shared.clock.ElapsedMilliseconds - $script:StagePerfAt) -gt 30000) {
        $v = $script:Viz; $g2 = [GC]::CollectionCount(2)
        Log ("full screen, last 30 s: {0} frames, {1} more than 50 ms late (worst {2} ms), {3} big memory clean-ups" -f $v.Frames, $v.Slow, [int]($v.Worst * 1000), ($g2 - $script:StageG2))
        $script:StagePerfAt = $Shared.clock.ElapsedMilliseconds; $script:StageG2 = $g2; $v.Frames = 0; $v.Slow = 0; $v.Worst = 0
    }
    if ($script:StageLogged -eq $true -and $script:StageOk -and ($Shared.clock.ElapsedMilliseconds - $script:StageOpened) -gt 12000) {
        $script:StageLogged = 'twice'
        Log ("full screen, 12 s in: sound reader = " + [NtStage.Audio]::Mode + '; ' + [NtStage.Audio]::Info)
        $script:StagePerfAt = $Shared.clock.ElapsedMilliseconds; $script:StageG2 = [GC]::CollectionCount(2)
        if ($script:Viz) { $script:Viz.Frames = 0; $script:Viz.Slow = 0; $script:Viz.Worst = 0 }
    }
    if (-not $script:StageLogged -and ($Shared.clock.ElapsedMilliseconds - $script:StageOpened) -gt 2500) {
        $script:StageLogged = $true
        if ($script:StageOk) {
            $why = [NtStage.Audio]::Error
            Log ("full screen: sound reader = " + [NtStage.Audio]::Mode + $(if ($why) { " ($why)" } else { '' }) + '; ' + [NtStage.Audio]::Info)
        } else { Log 'full screen: no visuals (Stage.cs did not compile, see above)' }
    }
}

# --- hotkeys --------------------------------------------------------------------------------------------
$script:HotTaken = @()
# move the bar from the keyboard, without touching the mouse (handy in the game)
function Nudge([int]$dx, [int]$dy) {
    # (1.9.4) stays on the screen the bar is on now (it used to pull a bar on another screen onto the main one)
    $a = Find-WorkArea $Win.Left $Win.Top ([Math]::Max(200, $Win.ActualWidth)); if (-not $a) { $a = $wa }
    $Win.Left = [Math]::Max($a.Left, [Math]::Min($a.Right - 60, $Win.Left + $dx))
    $Win.Top = [Math]::Max($a.Top, [Math]::Min($a.Bottom - 40, $Win.Top + $dy))
    $Cfg.x = [int]$Win.Left; $Cfg.y = [int]$Win.Top; Save-Cfg
}
$Hot = $null
function Apply-Hotkeys {
    if (-not $Hot) { return }
    $Hot.Clear()
    if (-not $Cfg.hotkeys) { return }
    $MOD = 0x0001 -bor 0x0002          # Alt + Ctrl
    $SH = $MOD -bor 0x0004             # + Shift
    $keys = [ordered]@{
        'Ctrl+Alt+Space play/pause' = @(1, $MOD, 0x20); 'Ctrl+Alt+P play/pause' = @(7, $MOD, 0x50)
        'Ctrl+Alt+Right next' = @(2, $MOD, 0x27); 'Ctrl+Alt+Left previous' = @(3, $MOD, 0x25)
        'Ctrl+Alt+Up volume' = @(4, $MOD, 0x26); 'Ctrl+Alt+Down volume' = @(5, $MOD, 0x28)
        'Ctrl+Alt+M show/hide' = @(6, $MOD, 0x4D); 'Ctrl+Alt+F full screen' = @(12, $MOD, 0x46)
        'Ctrl+Alt+Shift+arrows move the bar' = @(8, $SH, 0x25)
    }
    $taken = @()
    foreach ($name in $keys.Keys) {
        $k = $keys[$name]
        if (-not $Hot.Add($k[0], $k[1], $k[2])) { $taken += $name }
    }
    $null = $Hot.Add(9, $SH, 0x27); $null = $Hot.Add(10, $SH, 0x26); $null = $Hot.Add(11, $SH, 0x28)
    $script:HotTaken = $taken
    if ($taken.Count -gt 0) { Log "hotkeys another program already uses: $($taken -join ', ')" }
}
try {
    $Hot = New-Object NtHotkeys
    $Hot.OnPress = [Action[int]] {
        param($id)
        switch ($id) {
            1 { Do-Action 'toggle' }
            7 { Do-Action 'toggle' }
            8 { Nudge -30 0 }
            9 { Nudge 30 0 }
            10 { Nudge 0 -30 }
            11 { Nudge 0 30 }
            2 { Do-Action 'next' }
            3 { Do-Action 'prev' }
            4 { [NtWin]::Key([byte]0xAF) }
            5 { [NtWin]::Key([byte]0xAE) }
            6 { Toggle-Bar }
            12 { Toggle-Stage }
        }
    }
    Apply-Hotkeys
} catch { Log "hotkeys: $_" }

# --- start with Windows: a shortcut in your Startup folder ---------------------------------------------
$StartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'NerdyTeK Music.lnk'
function Set-Autostart([bool]$on) {
    try {
        if ($on) {
            $sh = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($StartupLink)
            $lnk.TargetPath = Join-Path $PSScriptRoot 'Start NerdyTeK Music.cmd'
            $lnk.WorkingDirectory = $PSScriptRoot
            $lnk.WindowStyle = 7
            $lnk.Description = 'NerdyTeK Music bar'
            $lnk.Save()
        } elseif (Test-Path $StartupLink) { Remove-Item $StartupLink }
    } catch { Log "start with Windows: $_" }
}

# --- the settings window --------------------------------------------------------------------------------
[xml]$setXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="NerdyTeK Music - Settings" Width="460" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ResizeMode="NoResize" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#F5F0E6"/><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="13"/></Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#F5F0E6"/><Setter Property="FontFamily" Value="Segoe UI"/><Setter Property="FontSize" Value="13"/><Setter Property="Margin" Value="0,4,0,4"/></Style>
    <Style TargetType="ComboBox"><Setter Property="FontSize" Value="13"/><Setter Property="Margin" Value="0,2,0,6"/></Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#F5F0E6"/><Setter Property="FontFamily" Value="Segoe UI Semibold"/><Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,6,6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#2A2526" CornerRadius="13" Padding="12,5,12,5">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#4A3A3B"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border x:Name="Frame" CornerRadius="18" Background="#F7141214" BorderBrush="#FF4D4D" BorderThickness="1" Padding="20,16,20,14">
    <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto">
    <StackPanel Margin="0,0,6,0">
      <Grid x:Name="Head" Background="Transparent">
        <StackPanel Orientation="Horizontal">
          <Image x:Name="Badge" Width="30" Height="30" Margin="0,0,10,0"/>
          <TextBlock Text="NerdyTeK Music" FontFamily="Segoe UI Semibold" FontSize="18" VerticalAlignment="Center"/>
        </StackPanel>
        <TextBlock x:Name="Ver" Text="" Foreground="#B8ADA3" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,36,0"/>
        <Button x:Name="X" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="10" HorizontalAlignment="Right" Margin="0" ToolTip="Close settings. They are saved as you change them."/>
      </Grid>

      <TextBlock x:Name="H1" Text="LOOK" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,14,0,4"/>
      <TextBlock Text="Theme" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="Theme"/>
      <TextBlock Text="Size" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="Size"/>
      <TextBlock Text="Who dances on the bar while music plays" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="Dancer"/>
      <Grid Margin="0,0,0,6">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Button x:Name="PickFile" Content="Choose my own..." ToolTip="A picture, an animated GIF or a short video from your PC. It moves while your music plays."/>
        <TextBlock x:Name="FileName" Grid.Column="1" Foreground="#B8ADA3" FontSize="11" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="4,0,0,6"/>
      </Grid>
      <TextBlock x:Name="OpacityLabel" Text="See-through when the mouse is not on it" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="Opacity" Minimum="0.2" Maximum="1" TickFrequency="0.05" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <CheckBox x:Name="ShowCover" Content="Show the cover"/>
      <CheckBox x:Name="ShowProgress" Content="Show how far into the song (hover it for the time)"/>
      <CheckBox x:Name="ShowShuffle" Content="Show the shuffle and repeat buttons"/>
      <CheckBox x:Name="ShowVolume" Content="Show the volume button and its little slider (the player's own volume only)"/>

      <TextBlock x:Name="H6" Text="CUSTOMIZE" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,4"/>
      <TextBlock Text="My color (border, dude, bars, progress line)" Foreground="#B8ADA3" FontSize="12"/>
      <WrapPanel x:Name="Swatches" Margin="0,4,0,2"/>
      <Grid Margin="0,0,0,6">
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="110"/></Grid.ColumnDefinitions>
        <TextBlock Text="or my own (like #FF8800):  " Foreground="#B8ADA3" FontSize="12" VerticalAlignment="Center"/>
        <TextBox x:Name="Hex" Grid.Column="1" Padding="4" MaxLength="7"/>
      </Grid>
      <TextBlock x:Name="BgLabel" Text="How solid the background is" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="BgAlpha" Minimum="0.3" Maximum="1" TickFrequency="0.05" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <TextBlock Text="Corners" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="CornerBox"/>
      <CheckBox x:Name="Border" Content="Show the colored border"/>
      <CheckBox x:Name="ShowArtist" Content="Show the artist line"/>

      <TextBlock x:Name="H7" Text="MOTION" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,4"/>
      <TextBlock Text="Animated border" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="BorderFx" ToolTip="Glow breathes while music plays. Spinning color and Rainbow run round the edge. Uses a little more of your PC than Off."/>
      <CheckBox x:Name="ScrollTitle" Content="Scroll song names that are too long to fit"/>
      <CheckBox x:Name="Animations" Content="Animate new songs, button presses and the progress dot"/>
      <CheckBox x:Name="LookupCovers" Content="Find missing covers and song lengths online"
                ToolTip="When the player sends no cover or no song length (Apple Music often does not), the bar asks Apple's free iTunes search for the song's name and artist. Nothing else is sent."/>

      <TextBlock x:Name="H8" Text="FULL SCREEN" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,4"/>
      <TextBlock TextWrapping="Wrap" Foreground="#B8ADA3" FontSize="12"
                 Text="The cover, big, with visuals that move with your music. Open it with the full screen button on the bar, Ctrl+Alt+F, a double-click on the cover, or the TeK button on the taskbar. Esc, a double-click or Ctrl+Alt+F leaves it. Changes here show straight away."/>
      <Button x:Name="StageGo" Content="Go full screen now" HorizontalAlignment="Left" Margin="0,6,0,6"/>
      <TextBlock Text="Look" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="StageViz"/>
      <TextBlock Text="Colors" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="StageColor"/>
      <TextBlock x:Name="LivelyLabel" Text="How lively" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="StageLively" Minimum="0.4" Maximum="2" TickFrequency="0.1" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <TextBlock x:Name="SmoothLabel" Text="Snappy or silky" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="StageSmooth" Minimum="0" Maximum="1" TickFrequency="0.05" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <TextBlock x:Name="CountLabel" Text="How many bars" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="StageCount" Minimum="24" Maximum="128" TickFrequency="8" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <TextBlock x:Name="GlowLabel" Text="Glow round the cover" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="StageGlow" Minimum="0" Maximum="1.5" TickFrequency="0.1" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <TextBlock x:Name="BrightLabel" Text="Background brightness" Foreground="#B8ADA3" FontSize="12"/>
      <Slider x:Name="StageBright" Minimum="0.15" Maximum="0.9" TickFrequency="0.05" IsSnapToTickEnabled="True" Margin="0,4,0,6"/>
      <CheckBox x:Name="StageCaps" Content="Little caps that float on top of the bars"/>
      <CheckBox x:Name="StageDust" Content="Soft specks of light floating up"/>
      <CheckBox x:Name="StageBeat" Content="The cover beats with the bass"/>
      <CheckBox x:Name="StageSpin" Content="Turn the ring slowly"/>
      <CheckBox x:Name="StageDrift" Content="Let the blurred cover behind it drift slowly"/>
      <CheckBox x:Name="StageClock" Content="Show the clock"/>
      <CheckBox x:Name="StageShowCover" Content="Show the cover (off: just the song, its name and the visuals)"/>
      <TextBlock Text="Show the cover as" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="StageCoverAs"/>
      <CheckBox x:Name="StageFadeText" Content="Fade the song name and time away when the mouse is still (back on a new song)"/>
      <CheckBox x:Name="StageGifBg" Content="Use my dancer GIF or picture as the background (Dancer: My own file)"/>
      <CheckBox x:Name="StageSpeakers" Content="Two speakers that bump with the bass"/>
      <CheckBox x:Name="StageNotes" Content="Musical notes float out of the speakers"/>
      <CheckBox x:Name="StageFlash" Content="A soft flash on the big beats"/>
      <CheckBox x:Name="StageDancer" Content="My dancer GIF or picture in the corner, bouncing to the beat"/>
      <Button x:Name="StageReset" Content="Full screen looks back to default" HorizontalAlignment="Left" Margin="0,4,0,0"/>

      <TextBlock x:Name="H2" Text="WHEN IT SHOWS" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,4"/>
      <CheckBox x:Name="PopOnChange" Content="Pop up for 5 seconds when the song changes (even when hidden)"/>
      <CheckBox x:Name="HideWhenIdle" Content="Hide when nothing is playing"/>
      <CheckBox x:Name="Locked" Content="Lock it in place (no dragging)"/>

      <TextBlock x:Name="H3" Text="WHERE" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,6"/>
      <WrapPanel>
        <Button x:Name="PosTL" Content="Top left"/><Button x:Name="PosT" Content="Top middle"/><Button x:Name="PosTR" Content="Top right"/>
        <Button x:Name="PosBL" Content="Bottom left"/><Button x:Name="PosB" Content="Bottom middle"/><Button x:Name="PosBR" Content="Bottom right"/>
      </WrapPanel>

      <TextBlock x:Name="H4" Text="PLAYER AND KEYS" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,8,0,4"/>
      <TextBlock Text="Which player it controls" Foreground="#B8ADA3" FontSize="12"/>
      <ComboBox x:Name="Source"/>
      <CheckBox x:Name="Hotkeys" Content="Hotkeys (off unless you want them): Ctrl+Alt + Space or P, Left, Right, Up, Down, M, F"/>
      <TextBlock x:Name="HotInfo" Foreground="#B8ADA3" FontSize="11" TextWrapping="Wrap" Margin="22,0,0,4"/>
      <CheckBox x:Name="Autostart" Content="Start with Windows"/>

      <TextBlock x:Name="H5" Text="VLC (OPTIONAL)" Foreground="#FFD12E" FontFamily="Segoe UI Semibold" FontSize="11" Margin="0,12,0,4"/>
      <TextBlock TextWrapping="Wrap" Foreground="#B8ADA3" FontSize="12"
                 Text="Plain VLC does not say whether it is paused. Press Set up VLC for me once (then close and reopen VLC) and play / pause, shuffle, repeat and the progress line follow VLC exactly."/>
      <Button x:Name="VlcSetup" Content="Set up VLC for me" HorizontalAlignment="Left" Margin="0,6,0,0"/>
      <Grid Margin="0,6,0,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="90"/></Grid.ColumnDefinitions>
        <PasswordBox x:Name="VlcPass" Grid.Column="0" Margin="0,0,8,0" Padding="4" ToolTip="VLC web remote password"/>
        <TextBox x:Name="VlcPort" Grid.Column="1" Padding="4" ToolTip="VLC web remote port (8080 unless you changed it)"/>
      </Grid>

      <WrapPanel Margin="0,14,0,0">
        <Button x:Name="HowTo" Content="How to use" ToolTip="What every button and icon does."/>
        <Button x:Name="Report" Content="Report a problem" ToolTip="Builds one block of text with everything needed to fix a problem, for you to copy. Nothing is sent by itself."/>
        <Button x:Name="OpenLog" Content="Open the log"/>
        <Button x:Name="OpenFolder" Content="Open settings folder"/>
        <Button x:Name="Reset" Content="Back to default"/>
        <Button x:Name="Quit" Content="Close NerdyTeK Music"/>
      </WrapPanel>
    </StackPanel>
    </ScrollViewer>
  </Border>
</Window>
'@

$script:SetWin = $null
$script:S = @{}
$script:SrcKeys = @('auto', 'spotify', 'apple', 'vlc')
$script:Bind = @{ ShowCover = 'showCover'; ShowProgress = 'showProgress'; ShowShuffle = 'showShuffle'; ShowVolume = 'showVolume'; PopOnChange = 'popOnChange'
                  HideWhenIdle = 'hideWhenIdle'; Locked = 'locked'; Border = 'border'; ShowArtist = 'showArtist'
                  ScrollTitle = 'scrollTitle'; Animations = 'animations'; LookupCovers = 'lookupCovers'; StageDrift = 'fsDrift'
                  StageCaps = 'fsCaps'; StageDust = 'fsDust'; StageBeat = 'fsBeat'; StageSpin = 'fsSpin'; StageClock = 'fsClock'
                  StageShowCover = 'fsShowCover'; StageFadeText = 'fsFadeText'; StageGifBg = 'fsGifBg'; StageSpeakers = 'fsSpeakers'; StageNotes = 'fsNotes'; StageFlash = 'fsFlash'; StageDancer = 'fsDancer' }
function Bg-Text { 'How solid the background is: {0:P0}' -f [double]$Cfg.bgAlpha }
function File-Text { if ($Cfg.dancerFile) { [IO.Path]::GetFileName([string]$Cfg.dancerFile) } else { 'nothing chosen yet' } }

# the settings window wears the theme too
function Paint-Settings {
    $S = $script:S
    if (-not $S.Frame) { return }
    $t = $Themes[[string]$Cfg.theme]; if (-not $t -or -not $t.bg) { $t = $Themes.horde }
    $acc = $t.accent; if ([string]$Cfg.theme -eq 'player') { $acc = $PlayerAccent[$script:Kind]; if (-not $acc) { $acc = $PlayerAccent.other } }
    $S.Frame.BorderBrush = Brush $acc
    $S.Frame.Background = Brush ('#F7' + $t.bg.Substring(1))
    $acc = Accent-Of $t
    $S.Frame.BorderBrush = Brush $acc
    foreach ($h in 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'H7', 'H8') { $S[$h].Foreground = Brush $(if ([string]$Cfg.theme -eq 'player' -or [string]$Cfg.accent) { $acc } else { $t.gold }) }
}

function Opacity-Text { 'See-through when the mouse is not on it: {0:P0} visible' -f [double]$Cfg.idleOpacity }

# switch on VLC's web remote in VLC's own settings file, with a password only this PC knows. A copy of the
# file is kept next to it (vlcrc.nerdytek-backup). VLC reads it when it starts, so it must be restarted.
function Setup-Vlc {
    $rc = Join-Path $env:APPDATA 'vlc\vlcrc'
    if (-not (Test-Path -LiteralPath $rc)) {
        [System.Windows.MessageBox]::Show("I could not find VLC's settings file. Open VLC once, close it, and press this again.", 'NerdyTeK Music') | Out-Null
        return
    }
    try {
        $pw = [string]$Cfg.vlcPassword
        if (-not $pw) { $pw = -join ((48..57) + (97..122) | Get-Random -Count 12 | ForEach-Object { [char]$_ }) }
        Copy-Item -LiteralPath $rc -Destination "$rc.nerdytek-backup" -Force
        $lines = [System.Collections.Generic.List[string]]([IO.File]::ReadAllLines($rc))
        $doneIntf = $false; $donePass = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $l = $lines[$i]
            if (-not $doneIntf -and $l -match '^#?extraintf=(.*)$') {
                $cur = $(if ($l.StartsWith('#')) { '' } else { $Matches[1] })
                $parts = @($cur -split ':' | Where-Object { $_ })
                if ($parts -notcontains 'http') { $parts += 'http' }
                $lines[$i] = 'extraintf=' + ($parts -join ':'); $doneIntf = $true
            } elseif (-not $donePass -and $l -match '^#?http-password=') {
                $lines[$i] = 'http-password=' + $pw; $donePass = $true
            }
        }
        if (-not $doneIntf) { $lines.Add('[core]'); $lines.Add('extraintf=http') }
        if (-not $donePass) { $lines.Add('[lua]'); $lines.Add('http-password=' + $pw) }
        [IO.File]::WriteAllLines($rc, $lines, (New-Object System.Text.UTF8Encoding $false))
        $Cfg.vlcPassword = $pw; $Cfg.vlcPort = 8080; Save-Cfg
        $Shared.vlcPassword = $pw; $Shared.vlcPort = 8080
        if ($script:S.VlcPass) { $script:S.VlcPass.Password = $pw; $script:S.VlcPort.Text = '8080' }
        Log 'VLC web remote switched on'
        [System.Windows.MessageBox]::Show("Done. Now close VLC completely and open it again.`n`n(If Windows asks whether VLC may use the network, either answer is fine: the bar only talks to VLC on this PC.)", 'NerdyTeK Music') | Out-Null
    } catch {
        Log "VLC setup: $_"
        [System.Windows.MessageBox]::Show("That did not work: $_`nVLC's own file was not changed.", 'NerdyTeK Music') | Out-Null
    }
}

# your own picture, GIF or video for the dancer spot
function Pick-DancerFile {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Pick a picture, GIF or video for the dancer spot'
    $dlg.Filter = 'Pictures, GIFs and videos|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.mp4;*.m4v;*.wmv;*.mov;*.avi|All files|*.*'
    if ($Cfg.dancerFile) { try { $dlg.InitialDirectory = [IO.Path]::GetDirectoryName([string]$Cfg.dancerFile) } catch { } }
    if ($dlg.ShowDialog()) {
        $Cfg.dancerFile = $dlg.FileName
        $Cfg.dancer = 'mine'
        Save-Cfg
        $script:LoadedMedia = $null
        if ($script:S.FileName) { $script:S.FileName.Text = File-Text }
        if ($script:S.Dancer) { $script:S.Dancer.SelectedIndex = [array]::IndexOf(@($Dancers.Keys), 'mine') }
    }
}

# Every handler below reads the window's parts from $script:S. (A handler runs long after this function has
# returned, so it can never rely on this function's own variables.)
function Stage-Labels {
    $S = $script:S
    if (-not $S.LivelyLabel) { return }
    $S.LivelyLabel.Text = 'How lively: {0:0.0}x' -f [double]$Cfg.fsLively
    $S.SmoothLabel.Text = 'Snappy or silky: ' + $(if ([double]$Cfg.fsSmooth -lt 0.3) { 'snappy' } elseif ([double]$Cfg.fsSmooth -lt 0.7) { 'in between' } else { 'silky' })
    $S.CountLabel.Text = 'How many bars: {0}' -f [int]$Cfg.fsCount
    $S.GlowLabel.Text = 'Glow round the cover: ' + $(if ([double]$Cfg.fsGlow -le 0) { 'off' } else { '{0:P0}' -f ([double]$Cfg.fsGlow / 1.0) })
    $S.BrightLabel.Text = 'Background brightness: {0:P0}' -f [double]$Cfg.fsBright
}

function Show-Settings([string]$section = '') {
    if ($script:SetWin) { $script:SetWin.Activate(); return }
    try {
        $sw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $setXaml))
        $script:S = @{}
        foreach ($n in 'Badge', 'PickFile', 'FileName', 'H6', 'Swatches', 'Hex', 'BgLabel', 'BgAlpha', 'CornerBox', 'Border', 'ShowArtist',
                       'Frame', 'Head', 'Ver', 'X', 'Theme', 'Size', 'Dancer', 'Opacity', 'OpacityLabel', 'ShowCover', 'ShowProgress', 'ShowShuffle', 'ShowVolume',
                       'PopOnChange', 'HideWhenIdle', 'Locked', 'PosTL', 'PosT', 'PosTR', 'PosBL', 'PosB', 'PosBR', 'Source', 'Hotkeys',
                       'Autostart', 'VlcPass', 'VlcPort', 'VlcSetup', 'HotInfo', 'HowTo', 'Report', 'OpenLog', 'OpenFolder', 'Reset', 'Quit', 'H1', 'H2', 'H3', 'H4', 'H5',
                       'H7', 'BorderFx', 'ScrollTitle', 'Animations', 'LookupCovers', 'Scroll', 'H8', 'StageGo', 'StageViz', 'StageDrift',
                       'StageColor', 'StageLively', 'StageSmooth', 'StageCount', 'StageGlow', 'StageBright', 'LivelyLabel', 'SmoothLabel',
                       'CountLabel', 'GlowLabel', 'BrightLabel', 'StageCaps', 'StageDust', 'StageBeat', 'StageSpin', 'StageClock', 'StageReset',
                       'StageShowCover', 'StageFadeText', 'StageGifBg', 'StageSpeakers', 'StageFlash', 'StageDancer', 'StageNotes', 'StageCoverAs') {
            $script:S[$n] = $sw.FindName($n)
        }
        $S = $script:S
        $script:SetWin = $sw
        $S.Ver.Text = "v$Version"
        $S.Scroll.MaxHeight = [Math]::Max(300, $wa.Height - 90)
        foreach ($k in $BorderFxs.Keys) { $null = $S.BorderFx.Items.Add($BorderFxs[$k]) }
        $S.BorderFx.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($BorderFxs.Keys), [string]$Cfg.borderFx))
        foreach ($k in $StageVizes.Keys) { $null = $S.StageViz.Items.Add($StageVizes[$k]) }
        $S.StageViz.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($StageVizes.Keys), [string]$Cfg.fsViz))
        foreach ($k in $StageColors.Keys) { $null = $S.StageColor.Items.Add($StageColors[$k]) }
        $S.StageColor.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($StageColors.Keys), [string]$Cfg.fsColor))
        foreach ($k in $StageCovers.Keys) { $null = $S.StageCoverAs.Items.Add($StageCovers[$k]) }
        $S.StageCoverAs.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($StageCovers.Keys), [string]$Cfg.fsCoverAs))
        $S.StageLively.Value = [double]$Cfg.fsLively; $S.StageSmooth.Value = [double]$Cfg.fsSmooth; $S.StageCount.Value = [double]$Cfg.fsCount
        $S.StageGlow.Value = [double]$Cfg.fsGlow; $S.StageBright.Value = [double]$Cfg.fsBright
        Stage-Labels
        if ($script:LogoImg) { $S.Badge.Source = $script:LogoImg; $sw.Icon = $script:LogoImg }
        $S.FileName.Text = File-Text
        $S.Hex.Text = [string]$Cfg.accent
        $S.BgAlpha.Value = [double]$Cfg.bgAlpha
        $S.BgLabel.Text = Bg-Text
        foreach ($k in @('Round', 'Soft', 'Square')) { $null = $S.CornerBox.Items.Add($k) }
        $S.CornerBox.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($Corners.Keys), [string]$Cfg.corners))
        # the color swatches: one round button each
        foreach ($hex in $Swatches.Keys) {
            $b = New-Object System.Windows.Controls.Button
            $b.Content = $Swatches[$hex]
            $b.Tag = $hex
            $b.ToolTip = $(if ($hex) { "Use $($Swatches[$hex]) ($hex)" } else { 'Use the theme color' })
            if ($hex) { $b.Foreground = Brush $hex }
            $b.Add_Click({
                param($sender, $e)
                $Cfg.accent = [string]$sender.Tag; Save-Cfg
                $script:S.Hex.Text = [string]$Cfg.accent
                Apply-Theme; Paint-Settings
            })
            $null = $S.Swatches.Children.Add($b)
        }

        # fill in what is set now (before the handlers are attached, so filling in changes nothing)
        foreach ($k in $Themes.Keys) { $null = $S.Theme.Items.Add($Themes[$k].name) }
        $S.Theme.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($Themes.Keys), [string]$Cfg.theme))
        foreach ($k in @('Small', 'Normal', 'Large')) { $null = $S.Size.Items.Add($k) }
        $S.Size.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($Sizes.Keys), [string]$Cfg.size))
        foreach ($k in $Dancers.Keys) { $null = $S.Dancer.Items.Add($Dancers[$k]) }
        $S.Dancer.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($Dancers.Keys), [string]$Cfg.dancer))
        $S.Opacity.Value = [double]$Cfg.idleOpacity
        $S.OpacityLabel.Text = Opacity-Text
        foreach ($name in $script:Bind.Keys) { $S[$name].IsChecked = [bool]$Cfg.($script:Bind[$name]); $S[$name].Tag = $script:Bind[$name] }
        foreach ($k in @('Auto (whatever is playing)', 'Spotify', 'Apple Music', 'VLC')) { $null = $S.Source.Items.Add($k) }
        $S.Source.SelectedIndex = [Math]::Max(0, [array]::IndexOf($script:SrcKeys, [string]$Cfg.source))
        $S.Hotkeys.IsChecked = [bool]$Cfg.hotkeys
        $S.Autostart.IsChecked = (Test-Path $StartupLink)
        $S.VlcPass.Password = [string]$Cfg.vlcPassword
        $S.VlcPort.Text = [string]$Cfg.vlcPort
        Paint-Settings

        $S.Theme.Add_SelectionChanged({ $Cfg.theme = @($Themes.Keys)[$script:S.Theme.SelectedIndex]; Save-Cfg; Apply-Theme; Paint-Settings })
        $S.Size.Add_SelectionChanged({ $Cfg.size = @($Sizes.Keys)[$script:S.Size.SelectedIndex]; Save-Cfg; Apply-Layout })
        $S.Dancer.Add_SelectionChanged({
            $Cfg.dancer = @($Dancers.Keys)[$script:S.Dancer.SelectedIndex]; Save-Cfg
            if ($Cfg.dancer -eq 'mine' -and -not $Cfg.dancerFile) { Pick-DancerFile }
            Apply-Layout
        })
        $S.PickFile.Add_Click({ Pick-DancerFile; Apply-Layout })
        $S.Hex.Add_TextChanged({
            $v = $script:S.Hex.Text.Trim()
            if ($v -eq '' -or $v -match '^#[0-9A-Fa-f]{6}$') { $Cfg.accent = $v; Save-Cfg; Apply-Theme; Paint-Settings }
        })
        $S.BgAlpha.Add_ValueChanged({ $Cfg.bgAlpha = [Math]::Round($script:S.BgAlpha.Value, 2); Save-CfgSoon; $script:S.BgLabel.Text = Bg-Text; Apply-Theme })
        $S.BorderFx.Add_SelectionChanged({ $Cfg.borderFx = @($BorderFxs.Keys)[$script:S.BorderFx.SelectedIndex]; Save-Cfg; Apply-Layout })
        $S.CornerBox.Add_SelectionChanged({ $Cfg.corners = @($Corners.Keys)[$script:S.CornerBox.SelectedIndex]; Save-Cfg; Apply-Layout })
        $S.Opacity.Add_ValueChanged({
            $Cfg.idleOpacity = [Math]::Round($script:S.Opacity.Value, 2); Save-CfgSoon
            $script:S.OpacityLabel.Text = Opacity-Text
            $Win.Opacity = [double]$Cfg.idleOpacity
        })
        foreach ($name in $script:Bind.Keys) {
            $S[$name].Add_Click({
                param($sender, $e)
                $Cfg.($sender.Tag) = [bool]$sender.IsChecked
                Save-Cfg; Apply-Layout; Sync-Visible $script:Playing
                if ($script:StageWin) { Apply-StageLook }
            })
        }
        $S.Source.Add_SelectionChanged({ $Cfg.source = $script:SrcKeys[$script:S.Source.SelectedIndex]; Save-Cfg; $Shared.source = [string]$Cfg.source })
        $S.Hotkeys.Add_Click({ $Cfg.hotkeys = [bool]$script:S.Hotkeys.IsChecked; Save-Cfg; Apply-Hotkeys })
        $S.Autostart.Add_Click({ Set-Autostart ([bool]$script:S.Autostart.IsChecked); $script:S.Autostart.IsChecked = (Test-Path $StartupLink) })
        $S.VlcPass.Add_PasswordChanged({ $Cfg.vlcPassword = $script:S.VlcPass.Password; Save-Cfg; $Shared.vlcPassword = [string]$Cfg.vlcPassword })
        $S.VlcPort.Add_TextChanged({ $p = 0; if ([int]::TryParse($script:S.VlcPort.Text, [ref]$p) -and $p -gt 0) { $Cfg.vlcPort = $p; Save-Cfg; $Shared.vlcPort = $p } })
        $S.VlcSetup.Add_Click({ Setup-Vlc })
        $S.StageViz.Add_SelectionChanged({ $Cfg.fsViz = @($StageVizes.Keys)[$script:S.StageViz.SelectedIndex]; Save-Cfg; Apply-StageLook })
        $S.StageColor.Add_SelectionChanged({ $Cfg.fsColor = @($StageColors.Keys)[$script:S.StageColor.SelectedIndex]; Save-Cfg; Apply-StageLook })
        # picking one also shows it, if the cover was off
        $S.StageCoverAs.Add_SelectionChanged({
            $Cfg.fsCoverAs = @($StageCovers.Keys)[$script:S.StageCoverAs.SelectedIndex]
            $Cfg.fsShowCover = $true; $script:S.StageShowCover.IsChecked = $true
            Save-Cfg; Apply-StageLook
        })
        $S.StageLively.Add_ValueChanged({ $Cfg.fsLively = [Math]::Round($script:S.StageLively.Value, 2); Save-CfgSoon; Stage-Labels; Apply-StageLook })
        $S.StageSmooth.Add_ValueChanged({ $Cfg.fsSmooth = [Math]::Round($script:S.StageSmooth.Value, 2); Save-CfgSoon; Stage-Labels; Apply-StageLook })
        $S.StageCount.Add_ValueChanged({ $Cfg.fsCount = [int]$script:S.StageCount.Value; Save-CfgSoon; Stage-Labels; Apply-StageLook })
        $S.StageGlow.Add_ValueChanged({ $Cfg.fsGlow = [Math]::Round($script:S.StageGlow.Value, 2); Save-CfgSoon; Stage-Labels; Apply-StageLook })
        $S.StageBright.Add_ValueChanged({ $Cfg.fsBright = [Math]::Round($script:S.StageBright.Value, 2); Save-CfgSoon; Stage-Labels; Apply-StageLook })
        $S.StageReset.Add_Click({
            foreach ($k in @($Defaults.Keys | Where-Object { $_ -like 'fs*' })) { $Cfg.$k = $Defaults[$k] }
            Save-Cfg; Apply-StageLook
            $script:SetWin.Close(); Show-Settings 'H8'
        })
        $S.StageGo.Add_Click({ if ($script:StageWin) { $script:StageWin.Activate() } else { $script:SetWin.Close(); Open-Stage } })
        $S.HotInfo.Text = $(if (-not $Cfg.hotkeys) { 'Off. The buttons on the bar and your keyboard''s media keys work without them.' } elseif ($script:HotTaken.Count -gt 0) { 'Another program already uses: ' + ($script:HotTaken -join ', ') + '. The others work.' } else { 'All hotkeys work.' })
        $S.PosTL.Add_Click({ Place-At 'tl' }); $S.PosT.Add_Click({ Place-At 't' }); $S.PosTR.Add_Click({ Place-At 'tr' })
        $S.PosBL.Add_Click({ Place-At 'bl' }); $S.PosB.Add_Click({ Place-At 'b' }); $S.PosBR.Add_Click({ Place-At 'br' })
        $S.HowTo.Add_Click({ Open-Help })
        $S.Report.Add_Click({ Open-Report })
        $S.OpenLog.Add_Click({ if (Test-Path $LogFile) { Start-Process notepad.exe $LogFile } })
        $S.OpenFolder.Add_Click({ Start-Process explorer.exe $Dir })
        $S.Reset.Add_Click({
            foreach ($k in $Defaults.Keys) { if ($k -ne 'x' -and $k -ne 'y' -and $k -ne 'vlcPassword' -and $k -ne 'dancerFile') { $Cfg.$k = $Defaults[$k] } }
            Save-Cfg; Apply-Theme; Apply-Layout; Apply-Hotkeys; Sync-Visible $script:Playing
            $script:SetWin.Close()
            Show-Settings
        })
        $S.Quit.Add_Click({ $script:SetWin.Close(); $Win.Close() })
        $S.X.Add_Click({ $script:SetWin.Close() })
        $S.Head.Add_MouseLeftButtonDown({ try { $script:SetWin.DragMove() } catch { } })
        $sw.Add_MouseLeftButtonDown({ param($sender, $e)
            $o = $e.OriginalSource
            if ($o -is [System.Windows.Controls.TextBlock] -or $o -is [System.Windows.Controls.Border] -or $o -is [System.Windows.Controls.Panel] -or $o -is [System.Windows.Controls.ScrollViewer]) {
                try { $script:SetWin.DragMove() } catch { }
            }
        })
        $sw.Add_Closed({ $script:SetWin = $null; $script:S = @{} })
        $sw.Show()
        $sw.Activate()
        if ($section -and $S[$section]) {
            $target = $S[$section]
            $go = { try { $target.BringIntoView() } catch { } }.GetNewClosure()
            $sw.Dispatcher.BeginInvoke([Action]$go, [System.Windows.Threading.DispatcherPriority]::Loaded) | Out-Null
        }
    } catch { Log "settings window: $_"; $script:SetWin = $null }
}

$Win.Add_Closed({
    $timer.Stop()
    Publish-Bar $true
    $Shared.stop = $true
    Set-CoverLookup $false
    if ($Tray) { try { $Tray.Visible = $false; $Tray.Dispose() } catch { } }
    if ($Hot) { $Hot.Dispose() }
    if ($script:SetWin) { $script:SetWin.Close() }
    if ($script:StageWin) { $w2 = $script:StageWin; $script:StageWin = $null; Stage-Cleanup; try { $w2.Close() } catch { } }
    Finish-StageFade
    if ($script:TaskWin) { try { $script:TaskWin.Close() } catch { } }
    $Cfg.x = [int]$Win.Left; $Cfg.y = [int]$Win.Top; Save-Cfg
    Log 'closed'
})

Start-Worker
$timer.Start()
try {
    $app = New-Object System.Windows.Application
    $app.ShutdownMode = 'OnMainWindowClose'
    [void]$app.Run($Win)
} catch {
    Log "the bar stopped: $_"
    [System.Windows.Forms.MessageBox]::Show("NerdyTeK Music stopped: $_`n`nThe details are in $LogFile", 'NerdyTeK Music') | Out-Null
}
$mutex.ReleaseMutex()
# the helper thread must not keep the program alive after the bar is closed
[Environment]::Exit(0)
