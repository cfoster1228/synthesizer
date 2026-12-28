# Design notes and roadmap

## What this is for

Sprocket started from a simple brief: a pocket-studio instrument in the
spirit of the small all-in-one hardware boxes, built in Godot, that someone
with no musical background can learn to play, and that invites being
modified.

Four things were asked for and shaped everything else:

1. **Its own design.** It borrows ideas from several instruments rather than
   copying the look or layout of any one.
2. **A way to get music out**: a file you can keep and share.
3. **A tutorial that teaches the instrument and the theory together**, so
   playing it is more than pressing buttons at random.
4. **Moddability**, because a screen you can rewrite is half the appeal.

Version 0.2 added a fifth: bring in the instruments of
[David Amo](https://github.com/davidamomusic), and make all of it work well
on an Android phone.

## Where the ideas come from

| Idea | Seen in | How Sprocket uses it |
|---|---|---|
| A four-track tape as the way songs are built | Portable tape-style workstations | Four mono tracks; record what you hear, layer, undo. One lap of the loop per take keeps beginners out of trouble |
| A screen that draws what the sound is doing | The same family, and the custom-firmware scene around it | Every mode has a picture of its own knobs at work, and every screen is a replaceable script |
| Sixteen step buttons with accents | Classic drum machines and most modern grooveboxes | One bar of sixteen, shared by drums, notes and FAM |
| Scale mode and one-finger chords | Pad-based grooveboxes | LOCK and CHORD, plus a strip that names what you played so the help doubles as teaching |
| Sampling as just another sound source | Samplers and sampling workstations | The Sampler is one of five ways to make a sound |
| User-replaceable firmware | Open-source instrument firmware | A mods folder for screens, themes and lessons, with an editor on the device |

### What comes from David Amo

| | From | In Sprocket |
|---|---|---|
| The voice, its sixteen factory sounds, a drum, eight patch cables | [MY-FAM](https://github.com/davidamomusic/my-fam) | FAM mode, VOICE and the *FAM drum* kick |
| Dice that roll sounds and grooves | MY-FAM | The DICE page |
| Seven ways to make a kick, with eighteen factory kicks | [FM-KICK](https://github.com/davidamomusic/fm-kick) | FAM mode, KICK |
| Nine rhythm makers | FM-KICK | The MAKER page, for FAM and for every drum |
| Seventeen effects | FM-KICK | FX mode: twelve pads, five finishers |

His sound code is used exactly as he published it (`native/amo/`, from MY-FAM
commit `d953447` and FM-KICK commit `2da5383`). The factory sounds, dice and
makers are translations into GDScript (`core/amo/`). Both instruments are
free under the Mozilla Public License 2.0, and those files stay under it.

What Sprocket adds around them: one clock, one key and one tape for
everything; drawing notes that are always in the key; steps of any length
against each other; pads recorded onto the tape; matching loudness between
sounds; and lessons.

Two more of his projects were looked at and not used. *GFAM* is published
with all rights reserved, so nothing was taken from it. *okto* was empty at
the time.

## How it is built

```
keys, pads ──► synth ─► effect ──┐
               drums ────────────┤
               FAM ─► effect ────┼─► live sound ──► tape (when recording)
sequencer ───► the same again ───┘        │
                                          ▼
                  tape tracks ──► mix ──► Space ──► FX pads ──► finishers ──► limiter ──► out
                                                       ▲
                                    pads on the tape ──┘
```

- **Everything you see is GDScript**: controls, screens, lessons, songs.
- **Everything you hear is C** (`native/`), compiled into a small library that
  Godot loads. It talks to Godot directly, without any other add-on.
- **The sequencer lives inside the sound engine**, so every step lands on the
  exact sample, no matter what the screen is doing.
- **Exporting uses the same code** as live playback, run as fast as it will
  go, so a file is exactly what you heard.

### The two sound engines

Version 0.1 computed all its sound in GDScript. That is still in the project
(`core/audio/engine.gd` and its neighbors) because it is short and readable,
and because it runs anywhere. But a phone could not have kept up with it, and
David's code is C. So the engine was rewritten in C, sample for sample: played
side by side, the two differ by less than one part in 300,000.

Compiled versions are included for Android (64-bit), Windows and Linux (Intel;
Linux also ARM) and macOS (both). Where none fits, the original engine takes
over by itself, without FAM and the FX pads.

### Sound on a phone

Godot sends sound to Android through a path with long buffers, fine for games
and too slow for playing keys. Sprocket asks Android for its low-delay path
(AAudio) directly, in exclusive mode where the phone allows it, starting with
two of the phone's smallest buffers and adding one whenever it runs dry. When
headphones are plugged in or out it opens a new stream. The tape is told the
measured delay, so what you play by hand lands where you heard it.

The engine works at 44,100 samples a second and phones at 48,000; a converter
sits in between whose errors stay below -110 dB.

### One layout for every screen

`ui/main.gd` works out how big the screen is in real size, not in pixels, and
places everything from that. On a phone one unit is Android's *dp*, about a
sixth of a millimeter: ten white keys come out 11 mm wide. Controls stay clear
of the camera hole and the rounded corners. On a tablet or a computer the same
arrangement gets more room and fifteen keys.

### Other decisions worth knowing about

**Two "live" paths.** Notes you play by hand and notes the sequencer plays go
through separate copies of the voice and effects. On tape, the hand-played
path is written slightly earlier, by the measured delay; sequenced notes are
already on time and are not shifted.

**One lap per take.** With the loop on, recording stops by itself exactly one
lap after it started, wherever in the loop that was, and patterns that went
onto the tape are muted. Otherwise a pattern left running would be recorded on
top of itself each lap.

**The tape remembers FX pads as pads**, not as sound. They act on the whole
mix, so they are stored next to the four tracks (which pads were down, every
3 milliseconds) and can be cleared or redone without touching the music.

**Loudness is evened out.** FAM's factory sounds differ by more than thirty
decibels. Whenever one is chosen or rolled, the engine listens to half a
second of it and sets a level, so changing a sound never buries the other
part.

**Lessons use a project of their own.** Starting one saves what you were
working on first.

**A second course that is about listening.** "Talk about sound" teaches the
words for what music sounds like, so that somebody can say what to change. It
compares two versions with one difference between them, swaps them while the
music runs, and then asks which is which without the names. The clips are the
music test kit of a racing game and altered copies of it, all synthesized
(`tools/lesson_audio`) and matched in loudness, because the louder of two
nearly always seems better. They sit on the tape, so every tool of the
instrument works on them too. Nobody has listened to them yet: that each
version differs in the way it says was measured, not heard.

**A third course with maps.** "Know the genres" is about the shape of a whole
track, and that is hard to hear and easy to see. So the keys make way for a
map: layers from top to bottom, bars from left to right, and a line that
follows the music. The examples are whole songs of two to six minutes on the
tape, put together from eight-bar clips the moment a lesson needs them; that
takes a quarter of a second on a computer, and nothing is written to the disk.
Every style has its own tempo, so every set of clips has its own bar length, a
whole number of the engine's blocks, which keeps loops exact. The maps of the
fifteen real tracks come from measuring them and carry no sound. What was
measured, read or guessed is told apart in [GENRES.md](GENRES.md).

**OpenGL, not Vulkan.** Sprocket only draws flat shapes, and OpenGL is the
well-worn path on phones. (There is an open
[report](https://github.com/godotengine/godot/issues/126777) of Godot's Vulkan
renderer crashing on the Pixel 10's graphics chip.)

## What has been tested

Everything here was run with Godot 4.8, automatically.

| Check | How | Result |
|---|---|---|
| The C engine matches the original | Both rendered the same sounds, drums and recorded song | Never more than 0.000003 apart |
| FAM, makers and effects | Rendered and measured: loudness, timing, silence after letting go | Steps within one sample of the grid; unequal lengths, rules and repeats land where they should; every effect lets go cleanly |
| Memory safety of the C code | The same checks under gcc's address and undefined-behavior checkers | No memory errors. One remark about the borrowed fast math, which shifts a negative number; harmless with every compiler used here, so the file stays as it was written |
| Speed | Twelve held notes, all drums, FAM and seventeen effects at once | 2.5% of one server core |
| Loudness | All factory sounds, and 40 rolled grooves | Rolled grooves average the same as the plain drum pattern (-15 dB); voice and kick stay within a few decibels of each other |
| Every control | Pretend fingers, mouse and keyboard, in the phone and the computer layout | All 67 checks pass, among them chords with three fingers, a knob turned while a key is held, drawing a tune, patching a cable, holding two effects, tapping and painting a map |
| Every knob at its ends | In every mode, with notes held | No errors |
| Files | Save, open, pack into a `.sprocket` file and unpack, damaged files, WAV export | Tape comes back bit for bit; damaged files are refused |
| Every lesson can be completed | A script does what each step asks | All 422 steps of the 53 lessons, wrong answers included |
| Every screen | Pictures as a Pixel 10, a Pixel 11 Pro and a computer | Looked through by eye. Every lesson text and remark is also measured: letters of 13 dp or more on a phone, nothing cut off or under a button |
| On a virtual phone | Android 14, the size and camera hole of a Pixel 10. GitHub repeats this for every build | The app installs and starts; the first lesson, the menu, scrolling, leaving and coming back work with real touches. Its self-test passes: music plays through Android's own sound path at the right speed, all control and file checks, the microphone question and a recording, the on-screen keyboard (the text stays above it), sharing, opening a project from the file picker, saving a copy |
| On Windows and macOS | GitHub's machines, without a screen or speakers | The compiled engine loads and plays; every control, knob and file check passes (last run just before the final touches to the lesson strip and messages) |

Not tested, because it needs real hardware:

- **The two Pixels themselves.** The virtual phone has no real sound hardware
  and draws very slowly, so the sound delay you will get, how smooth it looks,
  and how the keys feel under a thumb are known only once it runs in your hand.
  MENU, Set-up shows the measured delay.
- **How it sounds.** Pitch, timing, loudness and spectra were measured, but
  nobody has listened to it.
- **Bluetooth, headphones coming and going, a phone call in the middle.** The
  code handles them; none was tried.
- **iPhones and iPads.** There is no app for them.

### Running the checks

```
# the C engine
native/build.sh test
native/build.sh check-memory

# the whole instrument: controls, lesson texts, knobs, files, and pictures of everything
godot --path . -- --tour=/tmp/shots
godot --path . -- --tour=/tmp/shots --phone=2424x1080@420,130     # as a Pixel 10

# play through every lesson
godot --headless --path . -- --solve

# four seconds of live sound
godot --headless --path . --script res://tests/live_test.gd

# the original engine
godot --headless --path . --script res://tests/audio_test.gd -- /tmp/sprocket_test
```

`android/try_on_emulator.sh` is the virtual-phone test.

## Roadmap

Roughly in the order they seem most worth doing.

**Soon**

- A hardware port: listen for simple network messages (`note 60 1`,
  `knob 2 0.5`) so a home-made controller built on an ESP32 or similar can
  play notes and turn knobs. Godot can do this with no add-ons.
- USB MIDI keyboards (Godot reads them on desktop).
- Export the patterns as a MIDI file.
- Record pad and key hits straight into a pattern while it plays.
- A "Draw" engine whose wave is a function in a mod file. The synth already
  has the playback side (`E_DRAW` in `core/audio/synth.gd`).

**Later**

- Chain patterns into a song.
- Tape tricks: half speed, reverse, bouncing tracks together.
- Knobs of their own for steps in SEQ and DRUM, as FAM has.
- More lessons: reading rhythms.
- A portrait layout for phones.
- Sound-engine mods as drop-in files, like screens are now.
- Export individual tracks, and compressed formats.
- A build for iPhones (it needs a Mac and an Apple developer account).

## Names

"Sprocket" is a working title: the toothed wheel that pulls tape along. To
change it, edit `APP_NAME` in `core/config.gd` and `config/name` in
`project.godot`. (Changing the second moves the folder where settings,
projects and mods are stored.)
