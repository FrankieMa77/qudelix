# Qudelix for macOS and Linux

A native macOS menu bar app for configuring the **Qudelix 5K** DAC/amp, over USB
or Bluetooth.

On Linux there is a desktop app, `qudelix-app`, and a command-line version,
`qudelix`, for Ubuntu, Debian and other distributions — see [Linux](#linux).

[![Download macOS](https://img.shields.io/github/v/release/FrankieMa77/qudelix?filter=!linux-*&label=Download%20macOS&logo=apple&color=blue&style=flat-square)](https://github.com/FrankieMa77/qudelix/releases/latest)
[![Download Linux](https://img.shields.io/badge/dynamic/yaml?url=https%3A%2F%2Fraw.githubusercontent.com%2FFrankieMa77%2Fqudelix%2Fmain%2Flinux%2FVERSION&query=%24&prefix=v&label=Download%20Linux&logo=linux&logoColor=white&color=blue&style=flat-square)](https://github.com/FrankieMa77/qudelix/releases/tag/linux-v0.8.0)
[![Downloads](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2FFrankieMa77%2Fqudelix%2Fbadges%2Fdownloads.json&style=flat-square&cacheSeconds=3600)](https://github.com/FrankieMa77/qudelix/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple)](https://github.com/FrankieMa77/qudelix/releases/latest)
[![Universal](https://img.shields.io/badge/binary-Apple%20Silicon%20%2B%20Intel-blue?style=flat-square)](https://github.com/FrankieMa77/qudelix/releases/latest)
[![Ubuntu 22.04+](https://img.shields.io/badge/Ubuntu-22.04%2B-E95420?style=flat-square&logo=ubuntu&logoColor=white)](#linux)
[![Debian 12+](https://img.shields.io/badge/Debian-12%2B-A81D33?style=flat-square&logo=debian&logoColor=white)](#linux)
[![MIT](https://img.shields.io/badge/licence-MIT-green?style=flat-square)](LICENSE)
[![Buy me a coffee](https://img.shields.io/badge/buy%20me%20a%20coffee-support-FFDD00?style=flat-square&logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/alsbegmx)

Unofficial, and not affiliated with or endorsed by Qudelix, Inc.

Qudelix ship a browser-based configuration app. On macOS it is unreliable —
Chrome's WebHID goes through the same system call that, if a report is framed
even one byte wrong, makes the 5K stop responding and drop off the USB bus. This
app talks to the device directly through IOKit instead, and gets the framing
right.

---

## Screenshots

| Equalizer | Presets | Find |
|---|---|---|
| ![Equalizer](docs/screenshots/equalizer.png) | ![Presets](docs/screenshots/presets.png) | ![Find](docs/screenshots/find.png) |

| Tune | Stage | Level |
|---|---|---|
| ![Tune](docs/screenshots/tune.png) | ![Stage](docs/screenshots/stage.png) | ![Level](docs/screenshots/level.png) |

| Device |
|---|
| ![Device](docs/screenshots/device.png) |

## Features

- **Live device status** — battery, charging, firmware, sample rate, input source
- **Battery in the menu bar** — a bolt while charging, the level once it runs
  low, and notifications at 20% and 10% (see below)
- **Volume** control with mute
- **Sample rate** — set the rate macOS runs the 5K at, change which rates the
  device offers, or let the app match the rate to what you're playing (see below)
- **10-band parametric EQ** editor: a fader for every band under the response
  graph, with the chosen band's filter type, frequency, gain and Q always shown
  above the faders, plus pre-gain; a table of all bands is one click away
- **20-band mode** — switch between 10 and 20 bands in the EQ tab; the app
  also follows a switch made anywhere else
- **Live response curve** showing the combined filter shape, and — after an
  import the device could not take exactly — the requested shape behind it, so
  you can see where the two part company
- **Auto-fit and Auto-trim** — a dashed reference line behind your bands (the
  last AutoEq fit, or your own EQ plus Auto-trim), the 5K's gains following it
  on their own, and a trim that learns your usual tonal balance and nudges each
  track toward it — your saved presets untouched until you press Keep (see below)
- **Curve editing** — drag a band's dot to shape it, click one to choose it,
  double-click to clear it; undo and redo throughout
- **Auto pre-gain** — works out how much the boosted bands need pulling back
  and offers the number, rather than moving it for you
- **Per-band mute** for an instant A/B of one band; the gain is kept, and a
  mute is never saved to the 5K
- **20 preset slots**, which you can name from the app — the name is stored on
  the 5K, so other software sees it too
- **Preset library** on the Mac, beside the twenty slots on the device — as
  many curves as you like, global or bound to one output, applied through the
  same gated path as an import
- **Headphones field** — name the pair on the end of the 5K, and when the
  AutoEq project has measured that model a fitted correction is offered once
- **Per-app EQ** — give a single app a curve of its own from the library,
  applied on the Mac before the audio reaches the 5K, so a podcast player can
  run a speech-shaped preset while music keeps the device's curve (see below)
- **Profiles** — pair an output device with a preset and be offered the switch
  when that output becomes active
- **Preset import** from a file, from the clipboard — paste the filter list
  as published sites print it — from a file dropped onto the menu bar icon,
  or from the
  [AutoEq](https://github.com/jaakkopasanen/AutoEq) database (6,000+ headphones),
  fitted live to a target curve of your choosing with bass and tilt adjustment
- **AI preset studio** — design a preset for the headphones you named, with an
  AI provider of your choosing on your own API key. It researches the model
  once and caches what it learned, then designs one of fifteen kinds of preset
  and shows it as a draft you can audition on the 5K, keep in the library, or
  write into a device slot. It is in Presets, silent until you press
  **Generate**; the key lives in the Keychain and nowhere else. **Correction**
  needs no provider at all when the AutoEq project has measured your model.
  See [Privacy](#privacy) for exactly what is contacted and what is sent
- **Device settings** — channel trim, volume limit and the DAC reconstruction
  filter, all stored on the 5K itself
- **Export** your EQ in the standard parametric format
- **Update check** in the Device tab — on request only, never in the background
- **Tune** — find the EQ you actually prefer, by ear (see below)
- **Stage** — a soundstage for headphones: width, crossfeed by band, balance,
  dialogue lift and room, with a true-peak limiter, loudness compensation,
  dynamic bass and convolution with an impulse response of your own, all
  applied on the Mac (see below)
- **Level** — live output level, an estimate of the level at the ear, a 14-day
  listening history, and a signal path inspector showing what is altering the
  audio and what is passing it through
- **Call and microphone awareness** — the Mac-side engine steps aside while
  the headset is on a call, and a guard tells you when an app grabs the
  headset's microphone and drops the Bluetooth link to the voice codec, or
  puts the default input back for you
- **Stream quality detection** — measures whether what's playing looks lossy
  or lossless (any player: it doesn't ask apps, it analyzes the audio), and
  can auto-match the USB rate: lossless → 44.1 kHz bit-perfect, lossy → your
  chosen rate. It is on by default, and listening is how it works: see
  [The audio tap](#the-audio-tap). Both parts can be switched off. When it has
  measured a cutoff,
  an import can also be told to stop correcting there, rather than spending
  filters and headroom on frequencies the source has already discarded
- **Diagnostics** in the Device tab, logging every packet exchanged with the
  device

Works over **USB or Bluetooth**. USB is used whenever the 5K is plugged in;
otherwise the app controls the device over Bluetooth LE. Either way it only
speaks to the 5K's control interface, so playback is unaffected. Two features
do alter the audio, and only while you switch them on: with the **Stage**
running, or an app assigned under **Per-app EQ**, the Mac's audio is processed
on its way to the output device (the 5K's own EQ still runs on the device,
untouched). Two others listen to the audio without altering it, and one of
those is on by default — all four are described under
[The audio tap](#the-audio-tap).

## The window

The menu bar icon opens one window of a fixed size with six tabs. The volume,
the active preset and the messages stay visible on every tab.

- **EQ** — the response graph, the bands, pre-gain, Auto-fit and Auto-trim.
- **Presets** — the 20 device slots, the library, Find, the AI studio and
  per-app EQ.
- **Tune** — five ways to find the EQ you prefer by ear.
- **Stage** — the soundstage applied on the Mac.
- **Level** — the output level, the signal path, quality detection and the
  listening history.
- **Device** — the 5K's own settings, the battery graph, the update check and
  diagnostics.

Color means frequency: orange is sub bass (below 60 Hz), yellow bass (60 to
200 Hz), green low mids (200 to 500 Hz), mint mids (500 Hz to 1.2 kHz), blue
high mids (1.2 to 2.5 kHz), violet presence (2.5 to 6 kHz) and pink air (6 kHz
and up).

Keys: **⌘1** to **⌘6** choose a tab, **⌘Z** and **⇧⌘Z** undo and redo, the
arrow keys move a selected band on the graph, and **Escape** cancels a typed
value or stops a running test.

## Install

Download the `.dmg` from [Releases](../../releases/latest), drag the app to
Applications, and launch it.

macOS will refuse to open it the first time — the app is signed only ad-hoc, not
with a paid Apple Developer ID. To allow it, open **System Settings → Privacy &
Security**, scroll to Security, and click **Open Anyway**. (The old
right-click → Open trick no longer works on current macOS.)

If you would rather not trust a binary, build it yourself — see below.

Requires macOS 14 or later. Universal binary, Apple Silicon and Intel.

### Verify your download

Because the app is signed ad-hoc, macOS cannot tell you who built it, and the
"Open Anyway" click above is pure trust. The checksum published with every
release is what narrows that gap. Before opening the DMG:

```
shasum -a 256 ~/Downloads/Qudelix-1.7.9.dmg
```

Compare the result against the SHA-256 in the [latest release
notes](../../releases/latest). Or, if you also downloaded the `.dmg.sha256`
file, let `shasum` do the comparison:

```
cd ~/Downloads && shasum -a 256 -c Qudelix-1.7.9.dmg.sha256
```

That should print `OK`. If the hashes differ, or the check fails, do not open
the file.

Be clear about what this does and does not buy you: it catches a corrupted
download or an asset replaced after publication, and it lets you confirm two
people downloaded the same bytes. It is not a substitute for notarization, and
it assumes the release page you read the hash from is itself genuine. Building
from source sidesteps all of it.

## Linux

Linux has its own releases and its own version line, starting at 0.7.0: tags
`linux-v<version>`, titled "Qudelix for Linux". They are listed under
[Linux releases](../../releases?q=linux-v), and what changed is in
[linux/CHANGELOG.md](linux/CHANGELOG.md). The Mac app downloads stay at
[Releases](../../releases/latest).

`qudelix` is a command-line version of the app for Linux: status, volume, DAC
filter, the parametric EQ, the 5K's 20 preset slots, a local preset library,
AutoEq search and import, AI presets and an EQ history. `qudelix-app` is a
desktop app (GTK 4 and libadwaita) with a window and a top-bar tray menu. It has
Device, EQ, Presets, Library, Tune, Stage and Level pages, Auto-fit and
Auto-trim, and a battery graph; it leaves out a few command-line features,
listed in [linux/README.md](linux/README.md). Stage, Level and the Tune tones
need PipeWire.

- **Ubuntu 22.04 or later, Debian 12 or later (x86_64):** download
  `qudelix_0.8.0_amd64.deb` from the [Linux 0.8.0 release](../../releases/tag/linux-v0.8.0)
  and run `sudo apt install ./qudelix_0.8.0_amd64.deb`.
- **Desktop app, Ubuntu 24.04 or later or any distribution with GTK 4.14 and
  libadwaita 1.5:** also download `qudelix-app_0.8.0_amd64.deb` and install
  both with `sudo apt install ./qudelix_0.8.0_amd64.deb ./qudelix-app_0.8.0_amd64.deb`.
- **Other distributions:** download `qudelix-0.8.0-linux-x86_64.tar.gz`
  (and `qudelix-app-0.8.0-linux-x86_64.tar.gz` for the app), unpack it and
  run `sudo ./install.sh`.
- **Arch Linux:** community packages on the AUR,
  [qudelix-cli-bin](https://aur.archlinux.org/packages/qudelix-cli-bin) and
  [qudelix-app-bin](https://aur.archlinux.org/packages/qudelix-app-bin).

Then unplug and replug the 5K so the included udev rule lets your user reach it
without `sudo`. USB is the recommended link; Bluetooth control works too, but needs the
5K's short connection window.
Commands, permissions, file locations and uninstalling are in
[linux/README.md](linux/README.md).

## Supported devices

The original **Qudelix 5K** on firmware 3.x, in either 10-band or 20-band EQ
mode.

The app identifies the device during its connection handshake, and if it finds
something it does not implement it says so and writes nothing, rather than
silently doing the wrong thing:

| Case | Why |
|---|---|
| 5K Plus, T71, Aura Vita | different EQ command set |
| Firmware 2.x | Qudelix changed the command format in firmware 3 |
| Firmware 1.x | too old; the official app refuses these too |

## Tune

EQ is personal, and reading a frequency-response graph tells you very little about
what you will enjoy. The **Tune** tab offers five ways to settle it by ear. Every
pair you hear is matched for loudness on its magnitude response across the
range where music lives, so the louder option never wins by being louder.

![Tune](docs/screenshots/tune.png)

### Compare

Blind A/B. Play music you know well, and the app presents two EQ settings; you
pick whichever sounds better. It narrows down from there, over roughly twenty
comparisons, and ends with a curve you can keep or save to a preset.

1. Start playing music at a comfortable volume, and leave the volume alone.
2. Open **Tune → Compare → Start**.
3. Use **Switch** to flip between A and B as often as you like, then **Prefer A**
   or **Prefer B**. If they genuinely sound the same, say so — that answer is
   used, not discarded.
4. At the end, **Keep** the result or **Save to slot…**. **Discard**
   restores exactly what you had.

Both options are always matched for loudness and never labelled, so you cannot
simply prefer the louder one — which is what happens in most casual A/B tests.
Some pairs are deliberately identical, as a check on how reliable the session was.
If you named a winner on most of those, the session says so and refuses to
write a result.

### Shape

A shorter route to a curve: bass, then presence, then overall tilt, one axis at
a time, three rounds each, halving the step. Three controls settle in twelve
comparisons where the full Compare takes about twenty, and you are never asked
about tilt while the bass is still moving underneath it.

Each axis is fitted to your live band centres, so what you hear during the
session is exactly the curve **Keep** will write — not an approximation of it.
When the pre-gain headroom cannot carry the full ranges with matched levels,
the ranges shrink until it can, and the intro says what fraction is being
explored. Three axes landing within what anyone can reliably hear is reported
as a real answer: leave it alone.

### Blind

Does the EQ you already have survive not knowing which side is which? Five
trials, sides randomised, your curve against a flat one — a flat *curve*,
never the enable switch, because switching the EQ off takes the pre-gain with
it and turns the whole thing into a test of which side is louder. Four of five
is the line for saying which way you leant; anything less is reported as the
difference not surviving blinding, with all three counts shown. It writes
nothing whatever the answer.

### Trim

The same five blind trials, asked of [Auto-trim](#auto-trim) instead of your
EQ: your curve with the trim it is applying right now against your curve
without it, loudness-matched. The trim is frozen for the session and Auto-trim
waits, and your bands and pre-gain come back exactly as they were. Available
while Auto-trim is on and has something to say.

### Tones

Plays faint tones at ten frequencies and finds the quietest level you can hear at
each, then compares that with typical hearing.

1. Set a comfortable volume, and sit somewhere quiet.
2. Open **Tune → Tones → Start**.
3. Press **I hear it** (or the space bar) the moment you hear anything, however
   faint. Roughly one presentation in five is silent on purpose.
4. If the result shows a real difference across the range, **Apply** writes a
   correction. If it does not, the app says so and leaves your EQ alone.

Tones stay quiet throughout, and the EQ is switched off while measuring so the
measurement is of you and your headphones rather than of your EQ settings.

Two honest caveats. Without laboratory calibration this measures your ears and
your headphones together, so it is specific to that pairing and is **not** a
hearing test in any medical sense — if you are worried about your hearing, see an
audiologist. And for most people with ordinary hearing the answer is "nothing to
correct", which the app will tell you plainly rather than inventing a curve.

## Sample rate

macOS runs a USB DAC at **one fixed rate** and resamples everything else to it.
Unlike iOS it never switches that rate to match what you're playing, so a 5K
parked at 96 kHz plays every 44.1 kHz album through a resampler. The rate in the
header is a menu that fixes that without a trip to Audio MIDI Setup.

![The rate menu is in the header](docs/screenshots/equalizer.png)

**Pick a rate.** 44.1 / 48 / 88.2 / 96 kHz, applied instantly. Match it to what
you listen to — most music is 44.1 kHz, most video 48 kHz — and the system stops
resampling.

**Change what the 5K offers.** The device decides which rates it advertises to
the Mac, and it can be pinned to a single one; if yours is, macOS has nothing
else to offer and the menu will show only that rate. Which rates the device
offers is chosen in the **Device** tab. The 5K restarts its USB connection to
re-enumerate, so audio drops for a second or two and the app reconnects on its
own.

**Or let it follow the music.** With **Auto rate** switched on in that menu
(the same switch as **Match rate** in the Level tab), the app measures
what's playing and matches the rate to it: lossless → 44.1 kHz, lossy → the rate
you last chose yourself, content that genuinely extends beyond the 44.1 family →
96 kHz. It only acts on a verdict that has held for ten seconds, leaves at least
45 seconds between changes, and never switches while the Soundstage is on
(that path resamples anyway). The app narrates every state in plain words —
"listening to what's playing…", "lossless — set 44.1 kHz automatically",
"lossy — keeping your rate" — so nothing happens silently. Switch it off and the
rate stays exactly where you put it.

How the detection decides is described under [Level](#level); the short version
is that it measures the audio rather than asking the player, so it works with
Spotify, Apple Music, a local file or a browser tab alike.

## Battery

The 5K reports its charge over both USB and Bluetooth, and the app surfaces it
in three places so you don't have to open anything to know.

**In the menu bar.** A bolt appears next to the icon while charging. Once the
charge drops to 20% the icon is joined by the level itself, so a glance at the
corner of the screen is enough. Hovering shows charge, the active preset and
which link is carrying the connection.

**In the window.** The battery in the header shows the percentage, and is
marked when it runs low. Click it for the discharge graph in **Device →
Battery**: the level over the last 6 hours, 24 hours or 7 days,
charging stretches shaded, breaks where the 5K was away, and above it how long
it has been on battery, the drain in percent per hour and roughly how long is
left. The app takes the readings itself from the device's reports while it is
running — whenever the level changes and at least every ten minutes — and keeps
seven days of them in its own folder under Application Support.

**As notifications.** Standard macOS notifications at 20% and 10%, and one when
charging starts. Each fires once per episode — they won't nag if the reading
hovers around a threshold, and they survive a brief Bluetooth dropout without
re-announcing the same low battery. macOS asks for notification permission the
first time one actually fires, not at launch.

## Stage

Headphones put the band inside your head. The **Stage** tab spreads it back
out: mid/side width with a brilliance shelf on the sides, an interaural
crossfeed (each ear hears a delayed, darkened copy of the other channel — the
cue that moves sound out of the skull), a mid-only dialogue lift, and sparse
early reflections with a short diffuse tail. Presets for **Music**, **Movie**
and **Theater**, plus geometry controls — Distance, Span, Centre, Size — and a
**Night** mode that evens out movie dynamics without touching dialogue.

![Stage](docs/screenshots/stage.png)

Crossfeed can be trimmed by band — below 800 Hz, where it anchors the image;
between 800 Hz and 4 kHz; and above 4 kHz, where it mostly dulls the treble —
and a **Balance** pair corrects a headphone whose two sides have drifted, in
level and in time. Four further stages are each off by default, each with its
explanation in a tooltip:

- **Loudness** — an equal-loudness contour, sized from how far the estimated
  level at the ear sits below a reference, so quiet listening keeps its bass.
  It follows a thirty-second average of the listening level rather than this
  second's chorus.
- **Dynamic bass** — the 5K applies its curve after the Mac, so a bass boost
  is a promise the driver has to keep. This stage measures what the device's
  own curve will do to the low band and eases the loudest passages before
  they reach it; quiet passages keep the whole boost.
- **Impulse response** — run a WAV, AIFF or CAF impulse response of your own
  over the output, with a Mix slider: a headphone correction, a measured room,
  a reverb. Up to two seconds long, with no added latency at any length; a
  response the output's buffer size cannot afford is refused with the two
  ways out named.
- **True-peak limiter** — the stage ends by holding the output under
  −1 dBTP, estimating the peaks between samples that a DAC or a lossy encoder
  redraws. The soft clipper shapes; the limiter guarantees.

The order is fixed: room, crossfeed and balance; convolution; loudness
shelves; dynamic bass; soft clipper; true-peak limiter. The Level pane shows
what the last three are doing each second.

Unlike everything else in this app, the Stage runs on the Mac, not on the 5K:
it processes what the Mac plays on its way to the output device, using a
system audio tap (macOS 14.2 or later, and the System Audio Recording
permission). The 5K keeps doing its own EQ on-device, so nothing is applied
twice. Settings are kept per output device.

When the 5K is on a call over Bluetooth, or a call app is holding the headset
microphone, the engine steps out of the audio path and comes back when the
call ends, rather than fighting the link while it renegotiates. Separately, a
**microphone guard** watches for anything making the headset's microphone the
Mac's default input — which is what drops the link to the 16 kHz voice codec
and makes everything sound thin. It can stay off, ask with a message at the
bottom of the window, or put
the default input back on the built-in microphone for you; two reverts of the
same device in two minutes and it stops fighting you.

Switching the Stage off takes the processing back out of the audio path
immediately. It does not necessarily close the tap, because two other features
share it — see [The audio tap](#the-audio-tap).

Honesty notes, because this feature category is full of overpromising: it
works on the stereo mix — it widens and rooms what is already there. Surround
content stays downmixed, nothing tracks your head, and mono content (most
YouTube speech) gives Width and Crossfeed nothing to work with — the pane
tells you when that is what's playing rather than letting you hunt for a
difference that cannot exist.

## Level

Live output level, time listened, and how much of it was loud — today and for
the previous week, kept 14 days. Useful for the "why are my ears tired"
conversation with yourself. Metering rides the Stage engine when it runs, or a
listen-only tap (nothing inserted into the audio path) when you switch **Track
listening levels** on by itself.

The meter itself is digital signal level (dBFS). Beside it sits one number
about the world rather than the signal: an **estimate of the level at the
ear**, built from a K-weighted measurement of what is playing, the
attenuation the 5K itself reports (or the output device's volume when the 5K
is not the anchor), and a population figure for the headphone that a
per-output calibration slider lets you shift. Two of the three are measured
and the third is an assumption, which is why the pane never prints the number
without the word "estimate", never prints a decimal, and says what it rests
on. Nothing is recorded and nothing leaves the Mac.

### Is this actually lossless?

The same pane can tell you whether what's playing came from a lossy or a
lossless source. It doesn't ask the player — no music app exposes that to other
apps — it measures the audio, which is why it works the same for Spotify, Apple
Music, a local file or a browser tab.

Lossy encoders discard the top of the spectrum, and where they stop is
characteristic: around 16 kHz at low bitrates, around 20 kHz at 320 kbps, while
lossless material carries energy to the edge of its sample rate. The verdict
appears in plain words with the frequency it measured, and it feeds the
automatic rate matching described under [Sample rate](#sample-rate).

It is evidence, not proof, and the wording says which:

- A lossless file made **from** a lossy source keeps the original's cutoff and
  is reported as lossy. That is the correct answer about the audio, even though
  the file is technically lossless.
- Warm or old masters roll off on their own before any codec would cut them.
  The app reports "rolls off naturally — can't judge" rather than accusing them,
  and casts no vote on the rate.
- Quiet or dark passages carry no treble to judge at all, and say so.

**Detect stream quality** is on by default, and it is one of the three
switches that keep a system audio tap open. Switch it off and the detector stops;
what that leaves running is set out below.

## Auto-fit and Auto-trim

Two ways to let the EQ move on its own, both off until you switch them on.
They are two blocks under the graph in the EQ tab.
Both work by changing the 5K's band gains a little at a time — the Mac only
listens, nothing is inserted into the audio path — and neither touches what
the 5K has saved: your slots and the EQ it boots with stay exactly as you left
them until you press **Keep**.

### The reference line

A dashed line behind your bands shows what the EQ is being held to:

- **AutoEq** — the last AutoEq correction you applied for this EQ layout (from
  Find in the Presets tab, the headphone suggestion, or the **Fit** button,
  which fits the pair named in the Headphones field in one click and opens Find
  in the Presets tab when the name is ambiguous or not measured).
- **Listening** — your own EQ plus whatever Auto-trim is doing.
- **Auto** — AutoEq when there is one, otherwise Listening.

### Auto-fit

Switch **Auto-fit** on and the 5K's bands follow the line. Your preset keeps its
filters, frequencies and Qs; only gains move, so a 10-band preset can follow a
20-band fit and vice versa, as closely as its layout allows (the line under
the graph says how far off it is). If a layout cannot follow — gains running
away instead of settling — Auto-fit pauses itself, puts your own EQ back, and
says so; **Resume** tries again. While it follows, the band editor is
read-only: **Keep** makes the followed gains your own EQ, or switch Auto-fit off
to go back to yours.

### Auto-trim

Auto-trim listens to what is playing (the same listen-only tap as the stream
quality detector) and measures its balance against pink noise: bass, tilt and
presence. Over hours it learns your usual balance — the Level pane shows the
live reading and how far the learning has got — and then nudges each track
halfway back toward it, within ±3 dB of bass and presence, ±1 dB/octave of
tilt and up to +2 dB of air on lossless material, never faster than 0.1 dB a
second and level-matched so it doesn't just sound louder. The mode sets which
axes it may touch: Clarity, Resolution, Presentation, or Audiophile, which
measures and says what it would do but moves nothing.

It holds still during calls, while the output is muted and while any Tune
session runs, and eases back to nothing when the Mac plays to something other
than the 5K or stream quality detection is switched off.

**Hear auto-trim** (Tune › Trim) is a blind check: five rounds of your EQ with
the current trim versus without it, loudness-matched, sides hidden. If you
can't tell them apart, the trim isn't earning its keep.

### What leaves the Mac and what stays

Nothing new leaves the Mac. Settings and the learned balance live in
`~/Library/Application Support/QudelixBar/autofit.json`. Quitting while a line
is being followed puts your own EQ back on the 5K first, so another app (the
official Chrome app, a phone) sees your curve, not the followed one.

## Per-app EQ

The 5K applies one curve to everything it is sent. Under **Presets → Apps**
you can give a single app a second curve of its own, applied on the Mac
before the audio ever reaches the device — so a podcast player can run a
speech-shaped preset while music keeps the curve on the 5K, with no switching
by hand.

The section lists whatever is playing right now, plus anything you have already
assigned. Pick a preset from your library for a row, or leave it on **No curve**,
which means no Mac-side curve at all. Up to eight apps can be assigned at once.
Any library preset can be used here, whichever of the device's two EQ banks it
was saved for: this chain runs on the Mac and has its own band count, so it is
never stretched to fit.

Two things follow from where it runs. It stacks: an app's curve is applied
first, and the 5K's own EQ still runs afterwards on the result. And it has to
be heard to work, so switching it on with an app assigned inserts the engine
into the audio path (the same path the Stage uses) even with the Stage itself
off. Switch it off, or leave nothing assigned, and the engine goes back to
whatever the other switches asked for.

## The audio tap

Four things in this app work on the Mac's own audio rather than on the 5K:
the Stage, per-app EQ, the listening-level meter, and stream-quality detection.
All of them are fed by one mechanism — a macOS process tap, created **global**,
which captures the output of every process on the machine except this app
(excluded so it cannot hear itself). It needs macOS 14.2 or later, and macOS
asks once for the System Audio Recording permission.

With apps assigned there is one further tap per assigned app, covering just
that app's processes, and the global one then excludes them so nothing is heard
twice. A per-app tap that cannot be created is skipped rather than fatal: its
app simply keeps playing through the global tap with no curve of its own.

**Stream-quality detection is on by default, so the tap is created at launch**
unless you turn it off. That is also when the permission is asked for — at
first launch, rather than the first time you open the Stage. The audio is
analysed a block at a time in memory and written nowhere; what survives a
block is a verdict and a cutoff frequency.

Four switches decide whether a tap exists at all:

| Switch | Where | Default | Effect |
|---|---|---|---|
| **Stage** | Stage tab | off | processes the audio on its way out |
| **Per-app EQ** | Presets tab | **on**, idle until an app is assigned | processes the audio on its way out |
| **Track listening levels** | Level tab | off | listens only |
| **Detect stream quality** | Level tab | **on** | listens only |

With all four off, the whole engine is torn down, taps included, and the app
goes back to being a pure remote control for the 5K.

## Build from source

```sh
git clone https://github.com/FrankieMa77/qudelix.git
cd qudelix/QudelixBar
./build-app.sh              # current architecture, fast
./build-app.sh --universal  # arm64 + x86_64
./make-dmg.sh               # universal build, packaged as a DMG
```

Swift 5.9+ and the Xcode command line tools are all that is required; there are
no third-party dependencies.

Both scripts refuse to package a binary that is older than the sources, is
missing a slice, or was not linked against the current SDK, and neither touches
an existing `Qudelix.app` until the new bundle has passed those checks. Set
`QUDELIX_APP_OUT` to build the bundle somewhere other than next to the package,
and `QUDELIX_DMG_DIR` to write the disk image and its checksum somewhere other
than there.

## Privacy

- Three hosts are contacted, each only when you ask. `raw.githubusercontent.com`
  and `autoeq.app` are reached when you open Find in the Presets tab or type
  your headphone name into the Presets library, to fetch the headphone list and
  the correction you pick. `api.github.com` is reached only when you press
  **Check** in the Device tab, to read the latest release number. Nothing is
  contacted at launch, and there is no background or scheduled check — the
  update check runs once, when you press it, and downloads nothing.
- **The AI preset studio adds a fourth destination, and only if you use it.**
  Its provider request goes to exactly one host, the provider you picked in its
  own menu: one of `api.mistral.ai`, `api.openai.com`, `api.anthropic.com` or
  `openrouter.ai`, and never any of the others. It is reached only while you
  are pressing **Generate** — choosing a provider, typing a model name, saving
  a key, picking a preset kind or writing a note sends nothing anywhere.
  Requests go over HTTPS to that one pinned host, refuse every redirect, and
  run one at a time with no retry.
- Before that provider request, **Generate** also reads the public AutoEq
  headphone list and, when your headphone is in it, that one measurement file,
  both from `raw.githubusercontent.com`. Those two reads need no provider or
  key — the **Correction** kind stops there — and they carry no identifier, but
  GitHub does see which AutoEq entry was fetched.
- What leaves the machine for the provider on a Generate is: the headphone name
  you typed in the Library field, the preset kind you chose, the note you typed
  (capped at 200 characters), and — when the AutoEq project has measured that
  headphone — the stored correction as a list of filter lines this app formats
  itself from the numbers it parsed. Nothing else. Not your EQ curve, not your presets, not
  your device, not your output names, and no identifier of any kind. It is your
  own account at that provider, on your own key, and their privacy policy is
  the one that then applies to the request.
- The API key lives only in the macOS Keychain, one item per provider under the
  service name `com.qudelixbar.app.ai`. It is never written to a state file, a
  log, an error message, or back into the pane — the studio asks the Keychain
  whether a key *exists* to enable its button, and only the request builder ever
  asks for the bytes, which go into one HTTP header and nowhere else. **Forget
  key** removes the item.
- No telemetry, analytics, or crash reporting, and nothing is ever uploaded.
- The Stage and Level features process audio in memory and write none of it
  anywhere, ever. What they open, when, and how to close it is set out under
  [The audio tap](#the-audio-tap).
- The microphone guard reads which device macOS has as its default input, and
  in **Fix automatically** mode sets that default to the built-in microphone —
  it never opens a microphone, records nothing, and does nothing else.
- Everything the app keeps is a local file, readable only by your user
  account, and never transmitted. They live in
  `~/Library/Application Support/QudelixBar/`:

  | File | What is in it |
  |---|---|
  | `stage.json` | Soundstage settings per output device, the 14-day listening totals, and the Level, quality and per-app EQ toggles |
  | `profiles.json` | Your output-device-to-preset pairings |
  | `battery-history.json` | The 5K's battery level against the time it was read, kept for up to seven days: a record of when your 5K was on battery, charging, or away |
  | `last-eq.json` | The last EQ curve seen on the device, one per EQ group, what produced it, and which device it came from |
  | `presets.json` | The preset library kept on this Mac, the headphone name you typed, and which app is assigned which curve |
  | `ai-research.json` | What the AI preset studio has researched, keyed by headphone name — the description it got back, and the measurement it was anchored to. Up to 64 headphones, no key material, nothing about you |
  | `diag.txt` | The last 200 lines of an engine heartbeat, for bug reports. It records which phase the studio is in — `ai=idle`, `ai=researching`, `ai=designing` — and never what was asked or answered |
  | `instance.lock` | Held while the app runs so a second copy cannot rewrite these files underneath the first; its only content is the running copy's process ID |
  | `impulses/` | The app's own copies of the impulse responses you picked for the Soundstage, named by a scrubbed base name and eight hex digits of the content hash. Copies no output's settings still reference are swept whenever a response is installed or removed |

  If one of the six JSON files ever fails to load, it is not overwritten:
  the app copies it aside as `<name>.recovered`, carries on with defaults, and
  leaves the copy for you.
- Outside that folder, `~/Library/Logs/QudelixBar.log` holds device packet
  traces, and rolls over to `QudelixBar.log.1` at 2 MB — so there are normally
  two of it. Since it records raw packet hex it includes the 5K's own Bluetooth
  address and any preset names stored on it. Separately, macOS keeps the app's
  preferences in `~/Library/Preferences/com.qudelixbar.app.plist`. The app puts
  these there: which Bluetooth peripheral it has adopted
  (`BLEPinnedPeripheral`), as the per-Mac identifier CoreBluetooth issues
  rather than the device's address; the AI provider and model name chosen in
  the studio (`aiProvider`, `aiModel.<provider>`); and the interface
  state it restores: the battery graph's time range (`batteryHistoryWindow`)
  and which Presets sections you left open
  (`presets.section.library.open`, `presets.section.slots.open`). macOS itself
  adds the open-file panel's own memory of the last folder you used
  (`NSOSPLastRootDirectory`, `NSNavPanelExpandedSizeForOpenMode`). Never a
  key.
- Several of those identify hardware, and are worth a glance before you attach
  one to a bug report. The packet log and `diag.txt` carry the names of your
  audio output devices. `stage.json` and `profiles.json` go further: they are
  keyed by CoreAudio device UIDs, and a UID is generally built from a Bluetooth
  device's MAC address or a USB DAC's serial number.
- Bluetooth scanning never records the names of nearby devices, only a count of
  how many were ignored. USB enumeration is narrower but not silent: the 5K's
  Bluetooth chip vendor is a common one, so the app can meet another device
  that shares the vendor ID and exposes a vendor-defined HID interface, and the
  log names that device in the line where it declines to talk to it.
- Only EQ, volume, and preset settings are written to the device — the same
  things the official app writes. Firmware is never touched.

## Known limitations

- Only the user (headphone) EQ group is exposed, not the speaker group.
- Preset slots show generic names until you name them. Names are limited by
  bytes rather than characters, so a name in Japanese or emoji runs out of
  room sooner than its length suggests.
- Crossfeed is shown but cannot be changed here — it lives inside the preset
  the device stores, and writing it means rewriting that preset.
- A mute is never saved to the 5K: its automatic save waits until no band is
  muted, and saving into a slot or quitting stores the band's real shape. If
  the app restarts while the 5K stays on, the band comes back muted when the
  app can tell it was muted from your last session; otherwise it reads "Off"
  as a bypassed band and the unmute button is what's missing. After the 5K
  itself restarts, the band simply plays with its real gain.
- Profiles match the *output device*, not your headphones. Two pairs sharing
  one adapter look like the same output — and some cheap adapters report an
  identical identity to every other unit of their model.
- Only firmware 3.x is supported; see the table above for what happens on
  anything else.
- Auto-fit and Auto-trim follow the 10- and 20-band EQ, not the speaker EQ. A
  switch between them made on the 5K itself, while a line is being followed,
  leaves the followed gains in the other layout until the 5K restarts; the
  saved presets are not affected.
- No auto-update mechanism. The Device tab will tell you when a newer release
  exists, but downloading and installing it is manual.

## Changelog

### 1.7.9 — 2026-12-26

- Bluetooth: macOS listens closely for only six seconds after a connection
  request, and 1.7.7 and 1.7.8 kept one request open, so they mostly missed the
  5K when it was switched on. The app now renews the request while the 5K can
  come back: after a start, after a lost link and while the 5K is off. It holds
  back while something else plays over Bluetooth for longer than ten minutes.

### 1.7.8 — 2026-12-26

- Changing between the USB cable and Bluetooth keeps your curve. The app used to
  treat the same 5K as two devices and did not put your curve back.
- The advice for a 5K that is connected for sound only now says to leave it off
  for about a minute. Ten seconds is too short.
- Searching over Bluetooth no longer fills the log.

### 1.7.7 — 2026-12-26

- Bluetooth: the app now keeps one connection request open for your 5K until it
  answers, instead of cancelling and repeating it. The 5K offers its control
  link only for a moment after it is switched on.
- While the 5K is a sound output of this Mac, and for two minutes after, the app
  also searches without pauses and accepts the 5K if its Bluetooth ID changed.
- If the 5K is connected for sound but its control link does not answer, the app
  says so and tells you what to do.

### 1.7.6 — 2026-12-26

- Changing slots on the 5K itself, or from another app, while Auto-trim or
  Auto-fit was writing could leave a mix of two slots playing, and the app kept
  the mix as your curve. The writes still waiting for the old slot are now
  dropped, and the new slot is loaded once more so it plays as it was saved.

### 1.7.5 — 2026-12-26

- Loading a slot no longer rewrites a second pre-gain value that the 5K does
  not use with 10 or 20 bands. The write made the 5K report the slot you had
  just loaded as edited.
- Loading a named slot whose curve is flat says so, and how to repair it.
  Versions before 1.7.3 could store the name without the curve.

### 1.7.4 — 2026-12-26

- Switching between 10 and 20 bands leaves the 5K alone until it has finished
  changing over. The app used to ask it for data in the middle of the switch,
  after which a 5K could stop answering: its EQ no longer changed and the app
  stayed in one mode until the device was unplugged.
- If the 5K stops answering, the app says so and stops writing, instead of
  showing changes that never reach the device.
- Presets explains that 10-band and 20-band mode keep separate slots when the
  current mode has no named preset.

### 1.7.3 — 2026-12-26

- Loading and saving a slot use the right slot on the 5K. The app used to ask
  for a factory preset instead of your own slot, so loading slot 3 played Bass
  Booster, other slots did not load, and saving did not reach the slot.
- A factory preset that is active on the 5K is no longer shown as one of your
  slots.
- 10 and 20 bands can be switched while Auto-fit or Auto-trim is on.

### 1.7.2 — 2026-12-26

- The band table shows its tenth row whole in 20-band mode, and it scrolls while
  Auto-fit or Auto-trim is on, while the EQ is off and during a listening test.
- Every list that holds more than it shows has a visible scroll bar, which can
  also be pulled.

### 1.7.1 — 2026-12-26

Presets, slots, Auto-fit and Auto-trim, checked against the log of a real 5K.

- A slot, preset or import you pick stays. Auto-fit with a headphone curve used
  to replace it within a second; now it turns itself off and says so. A result
  you keep in Tune stays too.
- Auto-trim trims the curve you picked, and never trims it twice.
- The app reads the active slot correctly. It used to believe slot 1 was active,
  so Update could write to the wrong slot. Update now writes to the slot the
  curve came from.
- A slot the 5K does not load is no longer shown as loaded.
- Saving over any slot asks first, also when the slot has no name.
- Saving and switching the EQ no longer swap the curve a few seconds later.
- Applying, undoing and resetting lower the level before they raise any band.
- Undo and Redo work while Auto-fit or Auto-trim is on, and one drag is one step.
- Fit works by itself only when the headphone name matches exactly. Otherwise it
  lists the closest models.
- A second value typed right after the first is no longer dropped.
- A file with separate left and right sections is no longer added together.
- An automatic profile no longer replaces a slot you just picked, and the slot
  it loads on connect stays.
- Time on battery no longer includes time on the charger.
- Tones lowers the pre-gain when its result needs it, and says that it replaces
  your band gains.
- Music, Movie and Theater change only the room and keep your other sound
  settings.
- A listening test stops when the 5K changes its slot, and leaves the new curve
  alone.

### 1.7.0 — 2026-12-25

- **A new window.** Six tabs in one fixed size: EQ, Presets, Tune, Stage, Level
  and Device. The volume, the active preset and the messages are visible on
  every tab, and nothing pushes the controls around any more.
- **Color means frequency.** Seven colors stand for seven ranges, from sub bass
  to air, on the graph, the faders and in Tune.
- **Faders for every band**, 10 or 20, under a much larger graph, with the
  values of the chosen band above them. The table is still there.
- **Auto-fit and Auto-trim are on the first page**, with what they are doing in
  one line each.
- **Finding a correction is part of Presets.** Choosing a result shows what it is;
  nothing is written to the 5K until you press Apply.
- **The 5K's own settings, the battery graph and diagnostics have a tab**, and the
  battery graph opens with a click on the battery.
- Undo and redo with ⌘Z and ⇧⌘Z on every tab.
- New app and menu bar icons.

### 1.6.3 — 2026-11-10

- **Linux: Bluetooth connects on BlueZ older than 5.88.** Those versions list the
  5K's control link but keep the call that opens it behind an experimental
  switch, so 1.6.2 retried it until it gave up. Qudelix now opens the link with
  a plain connect instead; the audio connection is still never touched.
- Linux: `qudelix --verbose` also prints the Bluetooth steps while it waits.
- Linux: `qudelix probe` says whether BlueZ is running, installed but not
  running, or not installed; it no longer reports an idle BlueZ as "on the
  system bus".

### 1.6.2 — 2026-11-10

- **Linux: Bluetooth finds a 5K that is connected as headphones.** `qudelix`
  and the app now recognize the 5K by name, like the Mac app, and open only the
  low-energy link its controls use. The audio connection is never opened or
  closed by Qudelix. Connect the 5K in your Bluetooth settings first.
- **`qudelix probe` shows what BlueZ knows about the 5K:** the adapter, pairing
  and connection state, the profiles it offers and whether its control link is
  reachable, with the address masked.
- Linux: a Bluetooth connection gets up to 40 seconds to come up, and when it
  fails `qudelix` says why instead of "timed out".
- Linux: the app stays quiet while a paired 5K is switched off, instead of
  scanning for it.
- Linux: the tray icon follows the panel color on KDE Plasma; it stayed black on
  dark panels.

### 1.6.1 — 2026-11-09

- **`sudo qudelix` can no longer run alongside the app.** The 5K is now held
  across users, root included, so a second program that opens it is told it is
  busy instead of talking to the device at the same time.
- **The busy message says what holds the 5K** (the Qudelix app, with its pid,
  or another `qudelix` command), how to free it, and that `qudelix` does not
  need `sudo`.
- `qudelix status` shows the EQ as "20-band" or "10-band".
- Arch Linux: the AUR packages are listed under [Linux](#linux).

### 1.6.0 — 2026-11-09

- **Qudelix on Linux.** A command-line version, `qudelix`, for Ubuntu 22.04+,
  Debian 12+ and other distributions on x86_64: status, volume, DAC filter, the
  parametric EQ, the 20 preset slots, a local library, AutoEq search and import,
  AI presets and an EQ history, over USB. Packaged as a `.deb` and as a tarball
  with an installer; a udev rule gives your user access without `sudo`. Tested on
  a real 5K on Ubuntu 26.04. A desktop app, `qudelix-app` (GTK 4 and libadwaita,
  Ubuntu 24.04+), adds a window with Device, EQ, Presets and Library pages, a
  battery discharge graph, a top-bar menu with volume, mute, EQ and preset
  shortcuts, and Start at Login, packaged the same two ways. The top-bar menu
  needs a StatusNotifier host; without one, closing the window quits the app.
  See [Linux](#linux).
- **Undo and redo now save to the 5K** after five seconds, like any other
  edit, instead of leaving the undone curve unsaved.
- **A mute is never saved to the 5K.** While a band is muted the automatic save
  waits, and it goes out five seconds after the last mute is cleared. Saving
  into a slot, or quitting, writes the muted band's real shape for the save and
  then mutes it again.
- **Quitting right after an edit no longer loses it.** A save still waiting
  when you quit is now sent before the app closes.
- Parts of the macOS app's code moved into separate files so the two versions
  share them.

### 1.5.1 — 2026-10-27

A full review of 1.5.0, and the fixes it turned up.

- **Tune sessions can no longer leave their test curve behind.** If the 5K
  dropped, the app quit or the EQ layout changed in the middle of Compare,
  Shape, Blind, Trim or Tones, the temporary curve (or the switched-off EQ)
  could be saved as "your last EQ" and put back on the next connect, and an
  edit made just before a session could be saved to the 5K mid-session. The
  session's starting point is what gets remembered now, a pending save waits
  for the session to end, and **Keep** always saves.
- **While a Tune session runs, the rest of the app leaves the EQ alone** —
  loading a slot, importing, applying a library or AI preset, a dropped file
  and the EQ controls wait until it ends, instead of being silently undone.
- **Compare and Shape refuse to start with the EQ switched off**, where every
  trial would have sounded the same.
- **Upgrading quits the app properly.** The installer used to kill it, which
  skipped putting your own EQ back after Auto-fit and saving pending changes.
- **Per-app EQ:** an app whose audio could not be tapped no longer makes the
  engine restart every minute (with a dropout each time); per-app curves now
  sound exactly like the curve drawn; very long audio buffers keep their tail.
- **Bluetooth writes keep their order**, so a lowered pre-gain lands before
  the bands that needed it.
- **Settings files that can't be read are set aside, not overwritten**, and
  leftovers from an interrupted save are cleaned up.
- **Drops on the menu-bar icon** read the same file encodings and sizes as the
  Import pane.
- **The reference source "Fit" is now called "AutoEq"**, so it no longer
  shares a name with the Fit button beside it.
- Accessibility: every slider reads its value in dB or percent, and the EQ
  graph describes itself to VoiceOver. Status and hint text is more legible;
  "−0.0" no longer appears; the 0 dB line is always drawn.
- Smaller things: drawers close when the 5K disconnects; deleting listening
  history asks first; a refused rename keeps what you typed; Tune remembers the
  method you last used; the Stage pane says a control turns Soundstage on.

### 1.5.0 — 2026-10-27

The EQ can now move on its own, and you can hear whether it should.

- **Reference line.** A green dashed line behind the bands shows what the EQ is
  held to: the last AutoEq correction you applied, or your own EQ plus
  Auto-trim. The **Fit** link on it fits the pair in the Headphones field in
  one click, or opens the Import pane when the name is ambiguous.
- **Auto-fit.** The 5K's band gains follow the line, only gains move, so any
  preset can follow any fit as closely as its layout allows. A layout that
  cannot follow pauses itself and puts your EQ back. **Keep** makes the result
  your own.
- **Auto-trim.** Measures the bass, tilt and presence of what is playing,
  learns your usual balance over the hours, and nudges each track halfway back
  toward it within a few dB, slowly and loudness-matched. Four modes, from
  Clarity to Audiophile (measures, moves nothing).
- **Balance readout** in the Level pane, with how far the learning has got.
- **Hear auto-trim.** A blind, loudness-matched check in Tune › Trim.
- Nothing the automation does is saved to the 5K: its preset slots and the EQ
  it starts with stay yours, and quitting puts your own EQ back first.
- The Tune pane's "Blind check" tab is now called "Blind", to make room for
  "Trim".

### 1.4.6 — 2026-10-02

A full review of the app on macOS 27, and the fixes it turned up.

- **Soundstage no longer dulls the treble.** Its soft clipper smoothed every
  pair of samples, even with every control at neutral: −2.4 dB at 10 kHz and
  −16.7 dB at 20 kHz at 44.1 kHz. It is now exactly transparent below the
  point where it starts to saturate, and its distortion at normal levels is
  gone.
- **The hearing test plays the frequencies it names.** On an output not
  running at 44.1 kHz every tone played low (a "1 kHz" tone was 918 Hz at
  48 kHz), so the correction landed on the wrong bands.
- **Opening the window no longer writes to the 5K.** The first band's
  frequency field took focus on open, which sent band 1 again, saved it to
  flash and offered an "Undo" for nothing. Setting a value to what it already
  is now sends nothing.
- **Reconnecting no longer overwrites an EQ changed elsewhere.** When the 5K
  comes back with a different slot loaded (say, from the official app), the
  app leaves it alone. When it does restore your last EQ, that is one undo
  step and is not written to flash. A read-back that could not be trusted can
  no longer be saved as your last EQ.
- **Typing Q and frequency works with either decimal mark.** "0.7" and "0,7"
  both mean 0.7; "1,000" and "1.000" Hz both mean 1000. Anything that cannot
  be read puts the old value back instead of sending something else.
- **Imports read what they say.** Comma-decimal pre-gain, "1,000 Hz",
  bandwidth in octaves and UTF-16 files are understood; a file with more
  bands than the bank keeps the most important ones, shelves included; a
  malformed file can no longer freeze the app.
- **AutoEq finds every headphone.** Titles with parentheses (a third of the
  catalogue) broke their links. Headphone suggestions and AI grounding now
  insist on the model you actually named.
- **Your files are safer.** A presets, profiles, battery or Soundstage file
  that cannot be read is set aside and never overwritten; a failed save says
  so; earlier recovered copies are never replaced.
- **The battery graph writes far less** — about 9 MB a day instead of
  135 MB on a real day's history — and its 7-day view fills. Short Bluetooth
  blips no longer reset the drain estimate.
- **Soundstage never opens a headset's microphone.** Outputs with more than
  two channels no longer get the right channel copied onto every extra one,
  and per-app EQ can no longer send over-full-scale audio to the output.
- **Smaller things:** drawers stay on screen, the Import pane scrolls,
  overwriting a named slot or forgetting an AI key asks first, light-mode
  warning text is readable, VoiceOver names on the main controls, a second
  copy of the app quits quietly, the log carries dates and the Bluetooth
  retry no longer fills it, and the release build can no longer package a
  stale binary.

### 1.4.5 — 2026-10-02

- **The window fits again on macOS 27.** macOS 27 draws segmented controls
  wider, so the row of pane tabs (EQ, Presets, Import, Tune, Stage, Level)
  and Tune's method picker no longer fitted the 400 pt window. That pushed
  every pane past both edges, clipping the rows on each side. Both now step
  down to the compact control size when the regular one does not fit, the
  pane can never grow wider than the window, and the USB audio row stays
  aligned to the left. Earlier macOS versions keep the regular size.

### 1.4.4 — 2026-09-10

- **Click the battery to see how it has been draining.** The battery pill in
  the header now opens a graph of the level over the last 6 hours, 24 hours or
  7 days, with charging stretches shaded and breaks where the 5K was away. The
  line above it says how long the 5K has been on battery, the current drain in
  percent per hour and roughly how long is left, once half an hour of readings
  exists to judge from. Readings are taken from the device's own reports while
  the app is running, kept for seven days, and stored in the app's own folder
  under Application Support.

### 1.4.3 — 2026-09-08

- **The app no longer puts the 5K into call mode by itself.** Automatic rate
  switching could pick 16 kHz for a Bluetooth output, which is the hands-free
  (HFP) rate: the headset dropped to voice quality and the app then reported
  a call that nobody was on. The automation now leaves Bluetooth outputs
  alone entirely, the rates at or below 16 kHz are never offered or targeted,
  and a saved baseline at a call rate is discarded. The USB audio row is
  hidden while the 5K plays over Bluetooth, as its title always promised.

### 1.4.2 — 2026-09-08

- **Volume keys no longer stutter the music.** While quality detection or
  level tracking was on, the app's own audio device held the headset's output
  stream open as well, so two clocks drove the same Bluetooth link and a burst
  of volume changes made the sound choke. The listening-only device is now
  built from the system audio tap alone and never touches the output; the
  output stream is only ever opened when the Soundstage or per-app EQ actually
  processes audio. Should the tap-only device be refused, the app logs it and
  falls back to the old arrangement.

### 1.4.1 — 2026-09-08

Calls

- **End call mode by hand.** The orange phone badge in the header is now a
  button. If the call is over and the badge has not cleared, click it: the
  app moves the microphone to the Mac when an app still holds the headset's
  microphone, restores the playback rate when the headset was left at the
  call rate, and stops trusting the 5K's own "on a call" report until that
  report clears. A new call brings the badge back.
- While the badge is up the app re-checks every five seconds and asks the 5K
  for a fresh status report, instead of waiting a minute and trusting the
  last report indefinitely. The tooltip names what is holding the call.
- Every call-state change is logged with the signals that produced it.

Fixes

- The log file kept being written after another copy of the app had rotated
  it away, so nothing reached `~/Library/Logs/QudelixBar.log`. The writer now
  notices a moved or deleted file and reopens it.

### 1.4.0 — 2026-09-06

Equalizer

- **Band inspector.** Click a band's dot to select it; a panel under the graph
  carries its filter type, gain and a logarithmic Q slider. Double-click a
  band to clear it. A readout badge in the graph's corner follows the drag,
  then the pointer, then the selection.
- **Flatten and Reset are two buttons.** Flatten zeroes the gains and leaves
  every centre, filter type and Q alone; Reset restores the factory layout
  for the current mode. Each is one undo step.
- **Update** writes the curve back into the slot it was loaded from, without a
  trip through the Save menu.
- The curve and its markers dim when the equalizer is switched off, as the
  band table already did.
- The gain controls stay on an empty or muted band row.

Presets and corrections

- **A preset library on the Mac**, beside the twenty slots on the device,
  holding as many curves as you care to make. A preset is global or bound to
  one output device, records which EQ bank it was made for, and applies
  through the same gated, clamped, single-undo path as an import. It lives in
  `presets.json`, read and written with the same care as the other state
  files.
- **Headphones field.** Name the pair on the end of the 5K. When the AutoEq
  project has measured that model, a fitted correction is offered once, as a
  banner and as a line under the field, with the alternative measurements in
  a menu. A name is looked up once, and only when it changes.
- **AI preset studio.** Design a preset for the named headphones with an AI
  provider of your choosing, on your own key: fifteen kinds, from Correction
  and the published targets to Clarity, Warmth and a V-shape. The draft can
  be auditioned on the 5K, kept in the library or written into a slot. Silent
  until you press **Generate**; the key lives in the Keychain and nowhere
  else; Correction needs no provider at all when a measurement exists. The
  [Privacy](#privacy) section lists exactly what leaves the machine.
- **Per-app EQ.** Give a single app a second curve of its own from the
  library, applied on the Mac before the audio reaches the 5K: a podcast
  player on a speech-shaped preset while music keeps the curve on the device,
  with no switching by hand. Up to eight apps, each on any library preset or
  Default. The section lists what is playing right now, and it inserts the
  Mac-side engine only while something is assigned.
- **Drop a preset file onto the menu bar icon** to import it.
- The Presets pane is one scrolling page. Device slots and the library are
  disclosures that remember whether you left them open, the slot list names
  the active slot in its header, and the pane stays reachable with the 5K
  away so the library, assignments and profiles can be tidied offline.
  Deleting a library preset and overwriting a named slot both ask first.
  One vocabulary throughout: a **slot** lives on the device, the **library**
  lives on the Mac; **Load** and **Apply** bring a curve live, **Save to
  slot…** and **Save to library…** put it away.
- The parser now reads files the way they are actually published:
  tab-separated, lower case, pass filters without a gain, shelves without a
  Q, a preamble without its colon. When a file carries more filters than the
  device has bands, the ones doing the most work are kept rather than the
  first twenty, and everything a file asked for and did not get is now said
  rather than dropped in silence.
- Fits are cached on the values the sliders actually take, so re-fitting a
  shape tried a moment ago costs nothing, and the cache keeps the whole
  result — the clipping warning and the predicted rating included.

Stage

- **Crossfeed by band.** Three trims scale the crossfeed amount below 800 Hz,
  between 800 Hz and 4 kHz, and above 4 kHz. Trims at 100% are a genuine
  no-op, sample for sample.
- **Balance.** Level, ±3 dB split between the sides so the loudness holds, and
  time, up to 0.5 ms, to correct a pair whose two sides have drifted. Applied
  last, just before the clipper.
- **True-peak limiter.** The stage now ends in a limiter that holds the output
  under −1 dBTP by estimating the peaks between samples. Off by default. It
  runs after the soft clipper, so the last thing to touch the audio is the
  one stage that can state a ceiling and keep it.
- **Loudness compensation.** An equal-loudness contour sized from how far the
  estimated level at the ear sits below a reference, so quiet listening keeps
  its bass. It follows a thirty-second average of the listening level, and
  glides to each new setting rather than stepping. Off by default.
- **Dynamic bass.** The 5K applies its curve after the Mac, so a bass boost is
  a promise the driver has to keep. This stage measures what the device's own
  curve will do to the low band and eases the loudest passages before they
  get there; quiet passages keep the whole boost. Off by default.
- **Impulse response.** Run a WAV, AIFF or CAF impulse response of your own
  over the Mac's output, with a Mix slider, per output device. Up to two
  seconds, with no added latency at any length; a response the output's
  buffer size cannot afford is refused with the two ways out named.
- The chain order is fixed: room, crossfeed and balance; convolution; loudness
  shelves; dynamic bass; soft clipper; true-peak limiter.
- **Call awareness.** When the 5K is on a call over Bluetooth, or a call app
  is holding the headset microphone, the Mac-side engine steps out of the way
  and comes back when the call ends. The automatic rate switcher never
  renegotiates under a call, and the stream verdict measured before the call
  is dropped rather than left voting.
- **Microphone guard.** When an app makes the headset's microphone the Mac's
  default input and the Bluetooth link collapses to the voice codec, the app
  says so, or puts the default input back on the built-in microphone for you.
  Off, Ask or Fix. Two reverts of the same device in two minutes and it backs
  off; a Mac with no built-in microphone degrades to asking.

Level

- **Estimated level at the ear.** One number about the world rather than the
  signal, built from the K-weighted loudness of what is playing, the
  attenuation the 5K itself reports, and a population figure for the
  headphone that a per-output calibration slider lets you shift. Always
  marked as an estimate, never printed with a decimal, and the pane says what
  it rests on.
- The live row shows what the limiter, the loudness shelf and the bass guard
  are doing this second, and the signal path names each stage only while it
  is actually in the audio path.

Tune

- **Shape.** Bass, then presence, then tilt, one axis at a time, three rounds
  each: twelve comparisons instead of twenty. What you hear is exactly the
  curve **Keep** writes. When the pre-gain headroom cannot carry the full
  ranges with matched levels, the ranges shrink until it can, and the intro
  says by how much.
- **Blind check.** Five trials of your curve against a flat one, sides
  randomised and levels matched. It writes nothing whatever the answer.
- **Proper level matching.** Pairs are matched on the mean magnitude response
  from 100 Hz to 8 kHz rather than on the mean of the band gains, so a bass
  shelf no longer reads as a large change and a treble tilt as a small one.
  The louder side is trimmed down to the quieter, so matching never makes a
  session louder than the pre-gain already judged safe.
- A by-ear session earns a verdict before anything acts on it. Too many
  presses on the silent checks, readings too far apart, or too few of them
  refuse the result and show the counts the refusal turned on, on the Tones
  side and the Compare side alike.
- A Compare session survives closing the popover.

The app

- **A new shell.** The app owns its status item and popover, so clicking the
  icon no longer leaves a view graph behind each time, and the per-second
  meter values republish only while the popover is on screen.
- **A drawn menu bar icon**: headphones in a circle, with EQ bypass, the
  Soundstage, the stream verdict, battery and a call composed as marks on it.
- **Install with a double-click.** The disk image carries an installer that
  copies the app, clears the download flag and launches it, so Gatekeeper
  asks once, for the installer, and never again for the app.
- The footer shows the version and the source revision it was built from.
- The release build refuses to package a binary that is not universal.

Fixes

- Dynamic bass measured the low band after the loudness shelf had already
  raised it, so with both on it undid part of the shelf on loud passages. It
  now measures before the shelf.
- Night mode resumed from an envelope minutes old when switched back on, so
  it could open several decibels too quiet or too loud. It now starts fresh on
  every engage.
- The first block after a rate change or an engine start could overrun the
  realtime deadline at small buffers because eight delay rings were zeroed
  element by element, twice. They are cleared in one block store, once.
- A library preset with one unreadable band was dropped whole and erased on
  the next save. One bad band now costs one band. A presets file that exists
  but cannot be read is left alone instead of being replaced by an empty
  library, and the AI research cache survives one malformed entry.
- Ending a by-ear session after switching the device between its 10- and
  20-band banks wrote the old bank's curve into the new one. The restore is
  refused across a bank switch.
- Writing an AI draft to a slot could store the previous curve under the new
  name, because the slot save overtook the coalesced band writes. Pending
  writes are flushed first.
- Undo now restores the equalizer's on/off switch as well as the curve.
- Bluetooth discovery no longer runs while the 5K is connected over USB.
- The heartbeat file is appended a line at a time instead of being rewritten
  every fifteen seconds, and it no longer records the name of an impulse
  response file.
- Nothing is contacted at launch: a saved headphone name is looked up only
  after the popover has been opened once.
- Dragging a band, hovering the curve, or a device poll that changed nothing
  no longer redraws the whole popover; the response curve is computed several
  times faster and the correction search runs on a keystroke rather than on
  every redraw.
- The audio tap consumed the wrong input buffer when the output device had
  inputs of its own, so a headset or dock microphone was mixed into what the
  Soundstage wrote back out and metered as the listening level. The tap's
  buffer is now taken from the end of the list.
- A tone test could renegotiate the USB rate under itself. Detection sits the
  session out while the pipeline is muted, and a frozen window is never
  re-judged as new evidence.
- Hi-res content was downsampled to 44.1 kHz on outputs that stop at 48 kHz.
  Auto-rate now takes the highest rate at or above 88.2 kHz the output
  offers, and holds where there is none.
- Outputs that appear a few seconds after login are enumerated again three
  seconds in, so their saved Soundstage settings no longer look lost.
- Preset and device names are no longer parsed as Markdown in the profile
  prompt, the microphone banner, or the footer.
- A pane that outgrows its region is clipped at its edge instead of drawing
  over the footer.
- Imported files go through the hardened reader: no symlink is followed, no
  FIFO can wedge the load, and a short read is a failed read rather than a
  truncated document parked as recovered.
- Two bands sitting on the same frequency can no longer be dragged through
  each other.
- The microphone guard's alerts, the battery alerts and every other
  notification share one delivery path with fixed identifiers, so a battery dipping in and out of
  "low" replaces its warning instead of stacking a column of them.

### 1.3.0 — 2026-09-05

Equalizer

- **Drag the curve to shape it.** Move a band's dot vertically for gain and
  horizontally for frequency; hold Option for Q and Shift for fine steps.
  Hovering shows which band a drag would take. Everything goes through the
  same gated, clamped path as the sliders.
- **Undo and redo** for EQ edits, with Cmd-Z and Cmd-Shift-Z and buttons beside
  Flatten. A drag or an import is one step, not a hundred.
- **Auto pre-gain.** The editor works out how much attenuation the summed curve
  needs to avoid clipping in the 5K's own DSP and offers the number. It never
  moves a value you set yourself.
- **Per-band mute** for an instant A/B of one band. The gain is kept and
  restored exactly, and a mute is never committed to the device's flash.
- **The requested curve, shown.** When an import asks for more than the device
  can hold, the requested shape is drawn as a dashed ghost behind the live
  curve with the gap shaded and the worst point labelled.
- Pre-gain is now written to both stored channels. Previously only the first
  was written, which could leave a left/right level imbalance invisible from
  the app.

Presets and corrections

- **Name preset slots** from the app. The name is stored on the 5K, so other
  software sees it. Saving an imported correction into a slot names the slot
  after it, unless the curve has since been edited.
- **Fit to a target of your choice** when importing from AutoEq, with bass and
  tilt adjustment on the same fit. Targets are grouped by form factor. The fit
  is asked to stay within the device's limits, so nothing is clamped on
  arrival; the published preset is still offered as-is.
- **Predicted preference rating** for over-ear and on-ear corrections, from the
  published AES model, scored on the error that survives the bands this device
  can actually run. In-ear gets no score: those coefficients could not be
  verified from a primary source.
- **Import from the clipboard.** Paste a filter list as published sites print
  it.
- **Bandwidth-aware fitting.** When stream-quality detection has measured where
  the source stops, an import can be told to stop correcting there.
- **Profiles.** Pair an output device with a preset and be offered the switch
  when that output becomes active. It always asks the first time; mark an
  output automatic once you trust it.
- The EQ snapshot used to repair a device is now kept per EQ group, tagged with
  the device it came from, and never restored onto a different device. A
  damaged snapshot is parked rather than overwritten.

The device itself

- **Device settings** drawer: channel trim, a volume ceiling, the DAC
  reconstruction filter, power and battery-care state. Crossfeed is shown but
  not settable.
- The parser now reads the codec, output jack, gain, mute, charger and
  low-battery fields it used to skip. The low-battery alert takes the device's
  own flag as a trigger, and the header can say "plugged in, not charging"
  when battery care is on rather than implying a fault.

Everything else

- **Signal path inspector** in the Level pane: five rows from source to output
  saying what alters the audio and what passes it through.
- **About panel** with the version and the exact source revision, and an
  update check that runs only when you press it.
- Accessibility names for every icon-only control.
- Copy and Reveal buttons on the diagnostics log.
- The README and privacy section now list every file the app writes and state
  that a system-wide audio tap is created at launch by default, with the three
  switches that govern it.

Fixes

- Bluetooth stopped retrying a switched-off device every 18 seconds for the
  whole session. It backs off to once a minute and logs it once.
- The by-ear tuner read headroom off the largest single band rather than the
  summed response, so it under-read on exactly the curves with the least
  headroom. Tune results derived on top of an import are worth re-running.
- The by-ear macros and the tone-test correction were applied by band index,
  so in 20-band mode they landed on the wrong frequencies. Both now map by
  frequency.
- A/B trials were being written to flash and pushed into undo one band at a
  time. A trial now reaches neither.
- Quitting with the 5K unplugged could save a flat curve as the last EQ and
  write it over the real one on the next connect. Snapshots now require a
  device that has been read.
- Device reports stopped arriving during any slider drag and landed in a burst
  afterwards, defeating the echo windows. The HID source now runs in common
  run-loop modes.
- Recording of the listening history now follows its switch alone. It used to
  accumulate whenever the engine ran for stream detection.
- Auto-rate refuses to renegotiate the 5K from audio that was going to a
  different output device.
- A tone test that measured nothing at a frequency says so instead of reporting
  typical hearing and writing a "+0 dB" correction through the gap.
- The Compare session's reliability check no longer flags a listener who
  correctly answered "same" on identical pairs.
- The Stage soft clipper is anti-aliased.
- Hardened runtime on the bundle. The audio-recording permission is asked once
  more on first launch of this version because the grant is keyed to the
  signature.
- Two audit rounds of crash, resource and input-validation fixes: NaN and
  non-finite sample rates, unbounded loops on hostile buffer descriptions,
  throttled logs, bounded caches, state files that refuse anything but a
  regular file.

### 1.2.0 — 2026-08-06

- Stage: a soundstage for headphones, applied on the Mac.
- Level: live output level and a 14-day listening history.
- Stream quality detection, with optional automatic sample-rate matching.
- USB sample rate control, including the rates the device offers the host.
- Battery indication in the menu bar, with low and charging alerts.
- Switch between 10-band and 20-band EQ from the app.
- EQ settings persist across device restarts.

### 1.1.0 — 2026-08-03

- Control over Bluetooth LE as well as USB.
- Tune tab: blind A/B comparison and tone thresholds, by ear.
- Fixed the EQ mode being misread on connect.

### 1.0.1 — 2026-08-02

- Hardened device, log and network handling; release checksums published.

### 1.0.0 — 2026-08-02

- First release: USB control, live status, volume, 10-band parametric EQ,
  20 preset slots, AutoEq import, diagnostics.

## Feedback and contributions

Bug reports, ideas, and pull requests are all welcome — open an
[issue](../../issues) or a PR.

Especially useful right now:

- **Firmware other than 3.1.8**, or any 5K that behaves oddly — the diagnostics
  panel and `~/Library/Logs/QudelixBar.log` capture everything needed.
- **Intel Macs.** The binary is universal but has only been run on Apple Silicon.

## Licence

[MIT](LICENSE). Use it, build it, fork it; no warranty is given.

## Support

Qudelix for macOS is free and open source, built in spare evenings. If it has
made your 5K easier to live with, you can [buy me a coffee](https://buymeacoffee.com/alsbegmx).
Thank you.

## Credits

- [devicePEQ](https://github.com/jeromeof/devicePEQ) — prior open-source work on
  the Qudelix HID protocol
- [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen — the
  headphone correction database
- [oratory1990](https://buymeacoffee.com/oratory1990) — the headphone
  measurements and EQ presets behind most of the corrections the app offers,
  and years of patient, generous work for the whole headphone community. If
  those presets have made your headphones sound better, consider
  [buying them a coffee](https://buymeacoffee.com/oratory1990).
