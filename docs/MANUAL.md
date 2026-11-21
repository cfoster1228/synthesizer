# Sprocket manual

If you are new to all of this, do the lessons first (press **LEARN**). This
manual is the reference for when you want to look something up.

## The layout

```
┌──────────────────────────────────────────────────────────────────────┐
│ top bar: names the notes and chords you play / the lesson teacher     │
├───────────────────────┬──────────────────────────────────────────────┤
│                       │   knob 1     knob 2     knob 3     knob 4     │
│        screen         │                                              │
│  (tap it for visuals) │   [page] [page] [page] [page] [page]          │
├───────────────────────┴──────────────────────────────────────────────┤
│ SYNTH DRUM SEQ TAPE MIX │ ● ▶ ■ loop click │ tempo │ LEARN MODS FILE  │
│ a row of controls that changes with the mode                          │
├──────────────────────────────────────────────────────────────────────┤
│                 piano keys   (drum pads in DRUM mode)                 │
└──────────────────────────────────────────────────────────────────────┘
```

- **Knobs**: drag up and down, or scroll over them. Hold Shift for fine
  moves. Each knob has its own colour and its own shape in the middle.
- **Pages**: the buttons under the knobs choose what the four knobs control.
- **Screen**: shows what the current mode is doing. Tap it to switch to a
  visual; tap again to come back.

## The five modes

### SYNTH: play and shape sounds

| Control | What it does |
|---|---|
| ENGINE | Chooses how the sound is made (see below) |
| 1 to 8 | Eight sounds per project. Each remembers its engine, knobs and effect |
| EFFECT | Off, Echo, Chorus, Crush, Sweep |
| OCTAVE | Slides the keys lower or higher |
| LOCK | Scale lock: keys outside the scale play the nearest scale note |
| KEY, SCALE | The home note and the scale used by LOCK and CHORD |
| CHORD | Off, three-note chords, four-note chords from one key |

Knob pages: **SOUND** (and **MORE** on Saw Mill) are the engine's own knobs.
**ENVELOPE** is Attack, Decay, Sustain, Release. **MOTION** is Speed (of the
wobble), Vibrato (pitch wobble), Wobble (tone or loudness wobble) and Glide
(sliding between notes). **EFFECT** holds the knobs of the chosen effect.

#### Engines

| Engine | Knobs | Good for |
|---|---|---|
| **Saw Mill** | Shape, Fat, Cutoff, Reso; MORE: Snap, Sub, Noise, Drive | Basses, leads, pads, most classic synth sounds |
| **Glass** | Ratio, Depth, Fade, Shimmer | Bells, chimes, electric pianos |
| **String** | Bright, Sustain, Pick, Twin | Guitar, harp and koto-like plucks |
| **Pipes** | Sub, Main, Octave, Fifth | Organs, soft flutes |
| **Sampler** | Start, Length, Tune, Loop | Voices, noises, anything you record |

- *Snap* makes the filter open with each note and close again (plucky).
- *Sub* adds a pure tone an octave below. *Drive* adds grit.
- *Ratio* in Glass is how fast the wobbling wave runs compared to the one you
  hear: whole numbers sound sweet, the in-between ones sound like metal.
- *Twin* adds a second string tuned very slightly sharp.
- The Sampler's sound is set under **FILE**: record from the microphone or
  load a WAV file. Middle C plays it as recorded.

### DRUM: pads and patterns

The keys are replaced by eight pads: Kick, Snare, Hat, Open Hat (bottom row),
Clap, Tom, Tick, Bell (top row). Hitting a pad lower down is louder.

- Tap a pad to select that drum. The 16 step buttons then show its part.
- Tap a step: off, on, accent (yellow), off.
- **PATTERN** switches between eight patterns. While playing, the switch
  happens at the next bar.
- **RUN** mutes or unmutes the drum pattern. **CLEAR** empties it.
- Knobs: **DRUM** page is Tune, Decay, Tone, Level for the selected drum.
  **GROOVE** page is Swing and Tempo.

### SEQ: note patterns

The same 16 steps, but for notes played by the current sound.

- Tap a step to select it, then play a note or chord: it is written into the
  step and the selection moves on. Tap the selected step again to deselect.
- **STEP** page: Length (how many steps the note lasts) and Loudness for the
  selected step.
- **ERASE STEP** clears the selected step. With nothing selected the button
  reads **CLEAR** and empties the note pattern.
- **RUN** mutes or unmutes the note pattern.

Scale lock and chord mode apply while you write, so a locked scale makes it
hard to write a wrong note.

### TAPE: record and layer

Four mono tracks. What goes onto a track is everything you hear *live*: your
playing, the drum pattern, the note pattern. Tape tracks that are already
playing are not re-recorded.

| Control | What it does |
|---|---|
| TRACK 1 to 4 | Chooses the track that RECORD writes to |
| MUTE | Silences the selected track |
| UNDO TAKE | Removes the most recent recording (or brings back an erased track) |
| ERASE | Empties the selected track |
| COUNT-IN | Four clicks before recording starts from stopped |
| rewind | Back to the start (of the loop, when LOOP is on) |
| EXPORT WAV | Writes the song to an audio file |

Knobs: **TRACK** page is Level and Pan for the selected track. **LOOP** page
is the loop's Start bar and Length in bars.

How recording behaves:

- **With LOOP on** the tape circles the loop. RECORD captures **one lap**,
  counted from the moment recording starts, and then stops recording by
  itself while playback carries on. If a pattern was
  playing into that take, it is now on tape, so the live pattern is muted for
  you (press RUN in DRUM or SEQ mode to bring it back).
- **With LOOP off** the tape runs straight on for up to eight minutes and
  RECORD keeps going until you stop.
- Recording **adds** to whatever is on the track (overdubbing).
- Things you play by hand are shifted slightly earlier on tape to cancel the
  delay between pressing a key and hearing it. If your takes land early or
  late, adjust *Recording nudge* under FILE.

A typical song sketch: program a beat, record it to track 1; bass on track 2;
chords on track 3; melody on track 4; balance in MIX; export.

### MIX: balance

Pages: **LEVELS** (four track levels), **PAN** (left to right), **MASTER**
(Volume, Space, Room, Tempo). *Space* is the amount of reverb and *Room* is
how large the imaginary room is.

## Transport

| Button | Keyboard | |
|---|---|---|
| ● | Enter | Record (see TAPE) |
| ▶ | Space | Play / stop |
| ■ | Backspace | Stop. Press again to rewind |
| loop | | Loop on / off |
| click | | Metronome on / off |
| TEMPO | | 40 to 240 beats per minute |

## Computer keyboard

```
 piano layout (LOCK off)            scale layout (LOCK or CHORD on)
   W E   T Y U   O P                 Q W E R T Y U I O P   upper octave
  A S D F G H J K L ; '              A S D F G H J K L ; '  scale steps 1, 2, 3...
```

| Key | |
|---|---|
| Z / X | Octave down / up |
| 1 to 8 | Sound (SYNTH), drum (DRUM), pattern (SEQ), track (TAPE, MIX) |
| A S D F G H J K | The eight pads, in DRUM mode |
| Tab | Next knob page |
| Left / Right | Choose a knob. Up / Down turns it |
| Esc | Silence everything |
| F11 | Full screen |

## Files

**FILE** has everything to do with saving.

- **Save** stores the project (sounds, patterns, mixer, the tape and the
  sampler sound) under the name you type. **Open** lists saved projects.
- Whatever you were working on, tape included, is remembered automatically
  and comes back the next time you start. **Save** is for keeping a named
  copy; **New** starts over (it asks twice, because it wipes the tape).
- **Export** writes a 16-bit stereo WAV into a `Sprocket` folder inside your
  Music folder. With LOOP on it exports the loop several times (choose the
  number of laps); with LOOP off it exports everything recorded on the tape.
- Projects are folders. Each tape track inside is an ordinary WAV file, so
  you can open individual tracks in any audio editor.

## Troubleshooting

**Crackling or stuttering sound.** Open FILE and press *Audio buffer* to
choose a larger size. Sprocket also raises it by itself when it notices
drop-outs. A larger buffer makes keys respond a little later.

**Notes feel late when I press a key.** Choose a smaller audio buffer. If it
then crackles, your computer needs the larger one.

**My recordings are slightly off the beat.** Change *Recording nudge* under
FILE: positive values move hand-played takes earlier.

**The microphone records silence.** Your system has to allow Godot (or the
exported app) to use the microphone, and a microphone has to be the default
input device. Loading a WAV file always works.

**A mod doesn't show up.** Press RELOAD MODS in the MODS panel and read the
message there. The exact line with the mistake is printed in Godot's Output
panel.

**It is slow on an old computer.** Play fewer notes at once, turn Fat, Twin
and Shimmer down (each doubles the work for that sound), and set Space to
zero.
