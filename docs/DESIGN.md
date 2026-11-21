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

## Where the ideas come from

| Idea | Seen in | How Sprocket uses it |
|---|---|---|
| A four-track tape as the way songs are built | Portable tape-style workstations | Four mono tracks; record what you hear, layer, undo. One lap of the loop per take keeps beginners out of trouble |
| A screen that draws what the sound is doing | The same family, and the custom-firmware scene around it | Every engine has a picture of its own knobs at work, and every screen is a replaceable script |
| Sixteen step buttons with accents | Classic drum machines and most modern grooveboxes | One row of sixteen, shared by drums and notes |
| Scale mode and one-finger chords | Pad-based grooveboxes | LOCK and CHORD, plus a top bar that names what you played so the help doubles as teaching |
| Sampling as just another sound source | Samplers and sampling workstations | The Sampler is one of five engines: record or load a sound, play it on the keys |
| User-replaceable firmware | Open-source instrument firmware | A mods folder for screens, themes and lessons, reloadable while running |

What was deliberately left out of a first version: song arrangement,
per-step parameter changes, MIDI, and more than one sound playing at once
outside the tape. The tape covers the last one in the way a four-track
always has: record it and move on.

## How it is built

```
keys / pads ──► synth ─► effect ─┐
                drums ───────────┼─► live sound ──► tape (when recording)
sequencer ───► synth ─► effect ─┘         │
                                           ▼
                   tape tracks ──► mix ──► Space reverb ──► limiter ──► out
```

- **All sound is computed in GDScript**, 44,100 samples a second, and handed
  to Godot through an `AudioStreamGenerator`. No audio add-ons, no compiled
  extension: the project opens in a stock Godot download and every line of
  the sound engine is readable.
- **It runs on its own thread** so a busy frame never causes a click. The
  thread renders 128 samples at a time and keeps about 30 ms queued. The
  rest of the program touches the engine only while holding one lock.
- **The sequencer lives inside the audio loop**, so pattern timing is exact
  to within one block (3 ms) no matter what the frame rate is doing.
- **Exporting uses the same code** as live playback, run flat out with the
  sound card out of the loop, so a file is exactly what you heard.
- **Wavetables are band-limited** (several copies of each wave with fewer
  overtones for higher notes), which is what stops high notes from sounding
  harsh.
- **Drums are synthesized once** into short buffers whenever their knobs
  change, then simply played back.

### Decisions worth knowing about

**Why GDScript for audio.** It is the slow way to do signal processing. It
was chosen because the brief values being able to open the thing up, and a
compiled extension would mean a toolchain per platform. The cost is a budget:
eight notes at once, one effect per sound, a half-rate reverb. Measured on a
slow 2.1 GHz server core, eight notes of the heaviest engine with echo and
reverb use about a fifth of one core; an ordinary laptop has more to spare.

**Two "live" paths.** Notes you play by hand and notes the sequencer plays
go through separate copies of the effect. On tape, the hand-played path is
written slightly earlier, by the measured output delay, so takes line up
with the beat; sequenced notes are already on time and are not shifted.

**One lap per take.** With the loop on, recording stops by itself exactly
one lap after it started, wherever in the loop that was. Otherwise a pattern
left running would be recorded on top of itself each lap. For the same
reason, a pattern that has just been recorded is muted afterwards.

**Mono tape tracks.** Four mono tracks with pan, like a cassette four-track.
It halves memory and work, and stereo width comes back from panning and the
reverb.

**Fixed 1280 x 720 design space.** Controls sit at fixed positions and Godot
scales the whole canvas. It keeps the layout code trivial and the device
looking the same everywhere. A portrait phone layout would be a separate
arrangement of the same widgets.

## What has been tested

Everything below was run in a build of Godot 4.7.2 on Linux.

| Check | How | Result |
|---|---|---|
| Scripts load without errors | Running the project | No script errors, and none of the warnings the Godot editor would list |
| Tuning of every engine | Rendered notes across five octaves, measured by spectrum | Pipes, String and Sampler within 1 cent across five octaves. Saw Mill and Glass sit a few cents either side by design (their second voice is detuned) |
| Sequencer timing and swing | Measured gaps between hits in rendered audio | Hits within 3 ms of the grid at 120 bpm. Swing gaps measured 93 and 157 ms against 94 and 156 expected |
| Tape: record one lap, play back, undo | Offline render compared lap against lap | Recording stops after exactly one lap, the pattern is muted, playback matches, undo empties the track. Starting half-way round wraps correctly |
| Recording shift for hand-played notes | Checked where a note landed on tape | Within one sample of the intended position |
| Save, load, export | Round trip of tracks and a WAV export | Save, New, Open brings back tape, tempo and patterns. Export wrote a valid 44.1 kHz stereo WAV. The working state returns after a restart. The sampler loaded 16-bit, 24-bit and float WAVs at three sample rates |
| Live audio thread | Ran in real time against a silent audio device | Four seconds with a chord, drums and reverb: no drop-outs, 10 to 16% of one slow core |
| Every screen and panel draws | Screenshots under a software renderer | All 9 working screens, 5 visuals, 3 panels and 3 themes rendered and inspected |
| Every lesson can be completed | A script that performs each step | All 167 steps of the 20 lessons completed |
| Mouse and touch input | Synthetic mouse and multi-touch events | 20 of 20: key slides, three-finger chords, knobs, buttons and their lights, pads, steps, computer keys, panel buttons by touch |

Not tested, because it needs real hardware or another operating system:

- **How it sounds.** Pitch, timing, levels and spectra were measured, but
  nobody has listened to it yet. Expect to want to adjust the factory
  sounds.
- **Real sound cards.** The automatic buffer sizing and the recording shift
  are based on what the audio driver reports; the *Recording nudge* setting
  exists because that report is not always right.
- **Microphone recording.** The code path follows Godot's documented
  method but could not be exercised without an input device.
- **Windows, macOS, Android, iOS.** Nothing platform-specific is used, but
  only Linux was run.
- **A real touchscreen.** Multi-touch was exercised with synthetic events.

### Running the checks

```
# sound engine: writes WAV files and a report to the folder given
godot --headless --path . --script res://tests/audio_test.gd -- /tmp/sprocket_test

# play through every lesson automatically
godot --headless --path . -- --solve

# screenshots of every screen (needs a display)
godot --path . -- --tour=/tmp/sprocket_shots
```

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
- Per-step changes to sound knobs.
- More lessons: ear training, reading rhythms, song forms.
- A portrait layout for phones.
- Sound-engine mods as drop-in files, like screens are now.
- Export individual tracks, and compressed formats.

## Names

"Sprocket" is a working title: the toothed wheel that pulls tape along. To
change it, edit `APP_NAME` in `core/config.gd` and `config/name` in
`project.godot`. (Changing the second moves the folder where settings,
projects and mods are stored.)
