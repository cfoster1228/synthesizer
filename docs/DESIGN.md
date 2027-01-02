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
on an Android phone. Version 0.3 a sixth: look at what larger setups have, and
fit in what fits, with lessons that lead from jungle to trance, acid and techno.
Version 0.4 is for playing around: a strip to slide on, and nearly fifty more sounds.
Version 0.5 teaches written music and the theory behind it, 0.6 lets knobs remember,
turns the tape round and patches every sound, and 0.7 puts up a wall of modules.

## Where the ideas come from

| Idea | Seen in | How Sprocket uses it |
|---|---|---|
| A four-track tape as the way songs are built | Portable tape-style workstations | Four mono tracks; record what you hear, layer, undo. One lap of the loop per take keeps beginners out of trouble. What was done with a real tape can be done afterwards: backwards, half and double speed, fading, copying, bouncing |
| A screen that draws what the sound is doing | The same family, and the custom-firmware scene around it | Every mode has a picture of its own knobs at work, and every screen is a replaceable script |
| Sixteen step buttons with accents | Classic drum machines and most modern grooveboxes | One bar of sixteen at a time, shared by drums, notes and FAM |
| Scale mode and one-finger chords | Pad-based grooveboxes | LOCK and CHORD, plus a strip that names what you played so the help doubles as teaching |
| Sampling as just another sound source | Samplers and sampling workstations | The Sampler and the Chopper are two of thirteen ways to make a sound |
| Sliding instead of pressing | Pocket organs played with a stylus, ribbon controllers, the theremin | RULER: a strip with the numbers of the scale, equal distances for equal jumps, and vibrato at the upper edge. It looks like a ruler because that is what it teaches |
| Modules and patch cables | Modular synthesizers since the sixties, and the free software racks of today | WALL: two rows of modules with plain names, one kind of signal, a slider on every plug, and CHECK, which says why it is silent |
| User-replaceable firmware | Open-source instrument firmware | A mods folder for screens, colors, lessons, sounds, kits and whole pieces, with an editor on the device |

### What larger setups have

For version 0.3 the current grooveboxes and a small studio were the yardstick.
What they had and Sprocket lacked, and what became of it:

| | In Sprocket |
|---|---|
| Several tracks with their own sounds | Four note tracks beside the drums and FAM, each with its own length |
| Patterns longer than a bar, chained into songs | One, two or four bars, sixteen patterns, SONG with sections that rest, open and build |
| A step that plays twice, sometimes, or with its own setting | Repeats, chance, slides, accents and a filter of its own for every step |
| Playing into the pattern | CATCH |
| A modulation matrix | Patch cables for every sound: nine sources, up to ten sockets, one page. A table of numbers would do the same, but nobody would play with it |
| Knob movements that are recorded and edited | CATCH for the hand, MOVES for the line, in every pattern and for every knob of a track |
| A mixer with sidechain | A fader, pan, width and Space for each part, and the PUMP |
| Genre staples: supersaw, acid box, hoover, vocal synth, chopped breaks | Six new ways to make a sound: Storm, Acid, Swarm, Choir, Draw, Chopper |
| An arpeggiator, a second effect | Both, for every sound |
| Drum kits by style | 14 kits, 40 kinds of drum, all synthesized |
| Effects for transitions | A second dozen FX pads |
| A wall of modules | WALL. The names other people use for its modules are in the word list of its course |
| A piano roll | The big grid |
| Stems and MIDI out | Every part as its own WAV, the notes as a MIDI file |
| Knobs and keys to touch | MIDI on computers, home-made controllers over Wi-Fi |

Left out on purpose: compressors and equalizers for every part (the
styles are balanced already, and beginners would have three more pages of
knobs), and plug-ins.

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
keys ────────► synth ─► 2 effects ─┐
4 tracks ────► synth ─► 2 effects ─┤ level, pan, width, pump
drums ─────────────────────────────┼─► live sound ──► tape (when recording)
FAM ─────────► effect ─────────────┤       │
the wall (hears all of the above) ─┘       │
                                           ▼
                   tape tracks ──► mix ──► Space ──► sweep ──► FX pads ──► finishers ──► limiter ──► out
                                                        ▲
                                     pads on the tape ──┘
```

- **Everything you see is GDScript**: controls, screens, lessons, songs.
- **Everything you hear is C** (`native/`), compiled into a small library that
  Godot loads. It talks to Godot directly, without any other add-on.
- **The sequencer lives inside the sound engine**, so every step lands on the
  exact sample, no matter what the screen is doing.
- **Exporting uses the same code** as live playback, run as fast as it will
  go. Every export starts from the same clean slate, chance and slow waves
  included, so the same song gives the same file twice, and the parts exported
  one by one add up to the whole.

### The two sound engines

Version 0.1 computed all its sound in GDScript. That is still in the project
(`core/audio/engine.gd` and its neighbors) because it is short and readable,
and because it runs anywhere. But a phone could not have kept up with it, and
David's code is C. So the engine was rewritten in C, sample for sample: played
side by side, the two differ by less than one part in 300,000.

Compiled versions are included for Android (64-bit), Windows and Linux (Intel;
Linux also ARM) and macOS (both). Where none fits, the original engine takes
over by itself. It knows what version 0.1 knew: no FAM, no FX pads, no SONG, and
one note track.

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

**A movement belongs to the pattern, not to the sound.** When CATCH writes down how a
knob was turned, the sound stays as it was; only the pattern knows the way. So one
sound can lie still in the verse and open up in the next pattern. A hand on the knob
always wins, and gives way again when it lets go. What is heard while recording was
made with the knob where it stood, so nothing is shifted to make up for the phone's delay.

**Cables pull at every note by itself.** The usual place for a modulation is the whole
sound. Here each of the sixteen voices looks at its own sources, 1400 times a second, so
that the notes of a chord can be as different as the strings of a guitar. Chance is not
really chance: it is worked out from the number of the note or the step, which is why
an export sounds the same every time.

**Tape tricks are made beside the tape.** New pieces are worked out on the main
thread and then exchanged for the old ones in one go, so the music never waits. The
old pieces are kept until the next take or trick, and UNDO puts them back as they
were, bit for bit.

**The tape remembers FX pads as pads**, not as sound. They act on the whole
mix, so they are stored next to the four tracks (which pads were down, every
3 milliseconds) and can be cleared or redone without touching the music.

**Loudness is evened out.** FAM's factory sounds differ by more than thirty
decibels. Whenever one is chosen or rolled, the engine listens to half a
second of it and sets a level, so changing a sound never buries the other
part.

**Lessons use a project of their own.** Starting one saves what you were
working on first.

**Theory is something you do.** In the course "Music theory" nothing is explained
without a key to press. A sheet of music is a line of text (`C4:q E4 G4:h`) that the
app prints, plays, and listens to being played. A rhythm is judged against what the
ear hears, not against the clock of the sound engine, which is a little ahead; a tap
may be off by about a tenth of a second. Notes are spelled by their place in the row
of fifths around the key, which is why G major has an F# and F major a Bb. The names
of the chords under a tune are worked out from the other tracks, half a bar at a
time; where only a bass plays, the key decides between major and minor. The coach who
looks at your tunes checks six plain rules, can name the note it means, and is
content with five.

**Ears are tested in the dark.** While a question is open, the keys don't light up
during the example. They do once it is answered.

**A course that is about listening.** "Talk about sound" teaches the
words for what music sounds like, so that somebody can say what to change. It
compares two versions with one difference between them, swaps them while the
music runs, and then asks which is which without the names. The clips are the
music test kit of a racing game and altered copies of it, all synthesized
(`tools/lesson_audio`) and matched in loudness, because the louder of two
nearly always seems better. They sit on the tape, so every tool of the
instrument works on them too. Nobody has listened to them yet: that each
version differs in the way it says was measured, not heard.

**A course with maps.** "The genres" is about the shape of a whole
track, and that is hard to hear and easy to see. So the keys make way for a
map: layers from top to bottom, bars from left to right, and a line that
follows the music. The examples are whole songs of two to six minutes on the
tape, put together from eight-bar clips the moment a lesson needs them; that
takes a quarter of a second on a computer, and nothing is written to the disk.
Every style has its own tempo, so every set of clips has its own bar length, a
whole number of the engine's blocks, which keeps loops exact. The maps of the
fifteen real tracks come from measuring them and carry no sound. What was
measured, read or guessed is told apart in [GENRES.md](GENRES.md).

**A song is a list, not a timeline.** Sections play a pattern, and say who rests,
whether a filter opens and how they end. That is less than a timeline can do and
much quicker with a thumb, and it is how dance music is put together anyway: the
same eight bars, with things taken away and given back.

**Styles are text.** The 24 pieces behind "Jungle to trance" are not projects
but short text files in a small notation (`x...x...`, `E2 . E2~ G2`). They are
easy to read, to change by hand and to check by machine, and any project can be
written down that way.

**A named instrument owes you something.** A sound called Harpsichord should come close to
one. So for version 0.4 the sounds named after real instruments were set against free
recordings of them: a computer turned the knobs until the spectrum, at six moments of a
note and on several notes, was as close as that engine gets. As a scale: two different
harpsichords came out about 10 decibels apart, two upright pianos 15 to 18. What an engine couldn't do was
left out (there is no glockenspiel) or got a name that promises nothing. The recordings were only
measured. None of them is in Sprocket, which still makes every sound itself.

**Kick first.** The drums of a style sit about where dance records have them, and
the pump makes room for the kick. All sounds in the list are matched in loudness,
so exchanging one doesn't upset the balance.

**The wall has one kind of cable.** Real racks tell sound, voltage and triggers
apart, and a beginner's first question is what may go where. Here every cable carries
one number for every sample, and every output fits every input. What is meant for what
is said by colors, by rings that light up while a cable is pulled, and by how strongly
an input takes what it gets: a tide into *Bend* starts as a slight vibrato, an envelope
as an octave.

**Worked out sample by sample.** The modules are not chained in blocks like the rest of
the engine, but gone through for every single sample, in the order the cables demand.
That costs more, and it is why a wave can shake another wave, a filter can be swept by
sound, and an echo can go round through a filter: a circle is just one sample late. A
change hands the modules that stay, with everything they remember, to a new wall while
the sound dips for six thousandths of a second, so nothing clicks and no echo is lost.

**No fear of cables.** Nothing on the wall can get louder than full scale or stay broken:
numbers that run away are caught, circles are bent instead of exploding, UNDO takes back
everything, and CHECK walks the cables back from OUT and names the first gap. Modules
have no free places, they close ranks in two rows, because tidying up is no fun on a phone.

**A fork that came home.** The wall began as an app of its own, next to the other one on
the phone, so that trying it took nothing away. It could join Sprocket because it is a part
like the drums or a track: a fader, a button in SONG, a stem of its own. Switched off it
costs nothing, and every style and the old test project sound the same as before, bit for
bit.

**A small door to the outside.** Home-made controllers talk to one UDP port with
plain words. It is closed until somebody opens it in Set-up, there are no words
for files, projects or settings, and long, broken or nonsensical messages are
dropped. On Android this is the only reason the app asks for network access.

**A course with hands on.** "Jungle to trance" doesn't explain a style, it
hands over a half-finished one with something missing: the clap, the filter, the
second acid box. Each step waits until that is done and leaves the music running.
The last three lessons let go of the hand: seven pairs to tell apart, one piece
moved from jungle to trance, and an empty instrument.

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
| The newer half of the engine | Tracks, slides, repeats, arpeggios, songs, endings, sweeps, pump, parts, 13 ways to make a sound, 40 drums, 9 effects, 24 pads, rendered and measured | Notes on the exact sample; all sounds and drums free of offsets, clicks and overloads; two exports are identical, parts add up exactly; 6000 random commands do no harm |
| Cables, moving knobs, tape tricks | Every source into every socket of every way to make a sound; movements recorded, drawn, saved and played back; each trick compared sample by sample | A cable pulls each note by itself and in time, and a sound without cables is the same as before, bit for bit; movements come back within a hundredth of the way; a bounced tape sounds like the four tracks, undo brings back every bit |
| The wall | Pitch, gates, every module by itself and 400 walls by chance, rendered and measured; the sixteen ready-made ones rendered, looked at, and brought within a few decibels of each other | In tune to a hundredth of a half step, steps on the grid, no click when a cable is moved; no wall gets louder than full scale, none falls silent for good. With the wall off, 24 styles and an old project are the same as before, bit for bit |
| Memory safety of the C code | The same checks under gcc's address and undefined-behavior checkers | No memory errors. One remark about the borrowed fast math, which shifts a negative number; harmless with every compiler used here, so the file stays as it was written |
| Speed | Twelve held notes, four tracks of chords, all drums, FAM and 29 effects at once | 6% of one server core |
| Loudness | All 136 sounds, 14 kits, 24 styles, and 40 rolled grooves | Sounds within a decibel or two of each other, styles between -10 and -14 LUFS |
| Sounds named after instruments | 14 of them against [free recordings](https://github.com/sgossner/VCSL) of the real ones (Versilian Community Sample Library) | 6 to 12 decibels apart for eleven of them: saxophone, didgeridoo, vibraphone, harmonica, zither, recorder, harp, strumstick, harpsichord, both pianos. 14 to 16 for the FM piano, the pipe organ and the xylophone |
| Every control | Pretend fingers, mouse and keyboard, in the phone and the computer layout | All pass, among them chords with three fingers, a knob turned while a key is held, drawing a tune, a wave, a beat and the movement of a knob, patching a cable, two faders at once, playing into the pattern, and on the wall pulling, plugging, moving and turning round cables, lifting modules, drawing steps |
| No plan at all | A random tester that taps, drags and types for a minute, thousands of times, everywhere or only on the wall. And for the engine, 20000 times on, off, rebuilt and exported faster than a block of sound | No errors any more. It was the random tester that found a crash in the wall's first version |
| Styles | Every one read, written down again and read once more | The same music |
| Home-made controllers | Both ESP32 sketches run on a pretend board against the real app | Knobs, button, light and fruit do what they should. Never tried with solder |
| Every knob at its ends | In every mode, with notes held | No errors |
| Files | Save, open, pack into a `.sprocket` file and unpack, damaged files, WAV, parts and MIDI, a project from version 0.2 | Tape comes back bit for bit; damaged files are refused; an old project exports the same sound as in version 0.2, to less than one part in 200,000 |
| The update from 0.6 to 0.7 | Somebody's folder from version 0.6, made with that version: nine projects with tape, recordings, songs, moving knobs, faders, settings, lessons done, own sounds, themes and screens, one of them never saved. Opened with 0.7 and compared | Nothing lost or changed. Every loop and song sounds the same bit for bit until its last bar; what rings out after that now comes out the same each time, which it didn't before |
| Every lesson can be completed | A script does what each step asks, and first waits to see that nothing solves itself | All 921 steps of the 120 lessons, wrong answers, wrong notes and tunes of its own included. In the course about the wall it also skips every step, and goes all the way back |
| What it knows about music | Every key and scale spelled, every chord on every note, lines printed and read back, taps a little early and late, good and bad tunes, 1200 practice questions | All as in the book |
| Every practice round | The same script, at every level | All 27, and no round asks what the one before asked |
| The words of the lessons | Every WORD IN CAPITALS is looked for on the screen while its step is shown | All there |
| Lessons point at something | Every glowing ring has a control behind it that can be seen | In all layouts |
| Every screen | Pictures as a Pixel 10, a Pixel 11 Pro and a computer | Looked through by eye. Every lesson text and remark is also measured: letters of 13 dp or more on a phone, nothing cut off or under a button. Words on colored ground can be read in every theme |
| On a virtual phone | Android 14, the size and camera hole of a Pixel 10. GitHub repeats this for every build | The app installs and starts; the first lesson, the menu, scrolling, leaving and coming back work with real touches. Its self-test passes: music plays through Android's own sound path at the right speed, all control and file checks, everything new in version 0.3, the microphone question and a recording, the on-screen keyboard (the text stays above it), sharing, opening a project from the file picker, saving a copy |
| On Windows and macOS | GitHub's machines, without a screen or speakers | The compiled engine loads and plays; every control, knob and file check passes (last run just before the final touches to the lesson strip and messages) |

Not tested, because it needs real hardware:

- **The two Pixels themselves.** The app is played on a Pixel 10, and so far
  nothing bad was reported. But the virtual phone has no real sound hardware and
  draws very slowly, so the sound delay and how smooth it looks were never measured.
  MENU, Set-up shows the delay.
- **How it sounds.** Pitch, timing, loudness and spectra were measured. What was
  listened to are single sounds, most of all Storm Lead.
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

# play through every lesson; --lazy also finds tasks that solve themselves
godot --headless --path . -- --solve
godot --headless --path . -- --solve=road --lazy
godot --headless --path . -- --solve --words              # and compare the texts with the screen
godot --headless --path . -- --solve=practice             # the practice rounds
godot --path . -- --solve=theory --pictures=/tmp/album    # photograph every step, before and after

# a minute of random taps (in a copy of the project, to be safe); STAY=wall keeps it in one mode
godot --path . -- --tour=/tmp/shots:monkey

# the ESP32 sketches on a pretend board
hardware/test/run.sh

# render, check and measure all sounds and styles
godot --headless --path . --script res://tools/render_styles.gd -- /tmp/sty
python3 tools/hear_styles.py /tmp/sty

# one sound against a recording of the real one (how to: see the top of the second file)
godot --headless --path . --script res://tools/play_sound.gd -- "Storm Lead" 40 136 /tmp/ours.wav
python3 tools/against_a_clip.py /tmp/clip.wav /tmp/ours.wav 136

# four seconds of live sound
godot --headless --path . --script res://tests/live_test.gd

# names of notes and chords, sheet music, the rhythm judge, the tune coach
godot --headless --path . --script res://tests/theory_test.gd

# the original engine
godot --headless --path . --script res://tests/audio_test.gd -- /tmp/sprocket_test
```

`android/try_on_emulator.sh` is the virtual-phone test.

## Roadmap

Roughly in the order they seem most worth doing.

**Soon**

- Listening. The sounds, kits and styles were balanced by numbers; a pair of
  ears will want to change some.
- A visual for songs, to look at while they play.

**Later**

- Modules as drop-in files: a formula with names for its knobs and sockets.
- A wall that is rolled with dice.
- MIDI on Android (Godot has no way to hear it yet; it needs a small add-on).
- A portrait layout for phones.
- Sound-engine mods as drop-in files, like screens are now.
- Compressed formats for export.
- A build for iPhones (it needs a Mac and an Apple developer account).

## Names

"Sprocket" is a working title: the toothed wheel that pulls tape along. To
change it, edit `APP_NAME` in `core/config.gd` and `config/name` in
`project.godot`. (Changing the second moves the folder where settings,
projects and mods are stored.)

Its sign is that wheel, with two sockets and a cable inside. The cable hangs, so the wheel
smiles; nobody planned that. It is drawn twice: `android/icons/draw_icons.py` makes the
icon, and `logo()` in `ui/draw.gd` the one that turns in the strip while music plays.
