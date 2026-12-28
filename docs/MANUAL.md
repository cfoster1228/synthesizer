# Sprocket manual

If you are new to all of this, do the lessons first (**MENU**, Lessons). This
manual is the reference for when you want to look something up.

## The layout

```
┌───────┬──────────────────────────────────────────────────────┬───────┐
│ SYNTH │  notes strip: what you play, or the lesson teacher   │  REC  │
│ DRUM  ├───────────────────────┬──────────────────────────────┤  PLAY │
│ FAM   │        screen         │   page  page  page  page     │  STOP │
│ SEQ   │ (tap it for visuals)  │   knob  knob  knob  knob     │  LOOP │
│ TAPE  ├───────────────────────┴──────────────────────────────┤ CLICK │
│ FX    │  a row of controls that changes with the mode        │ tempo │
│ MIX   ├──────────────────────────────────────────────────────┤  MENU │
│       │  piano keys, drum pads, FAM's steps or the FX pads   │       │
└───────┴──────────────────────────────────────────────────────┴───────┘
```

- **Knobs**: drag up and down. With a mouse you can also scroll over them,
  and hold Shift for fine moves. Each knob has its own color and shape.
- **Pages**: the tabs above the knobs choose what the four knobs control.
  When there are more than fit, slide them sideways.
- **Boxes with two arrows** step through choices. On SOUND, a tap on the
  name opens the whole list.
- **Tempo**: drag the number up or down, or tap its upper or lower half.
- **Screen**: shows what the current mode is doing. Tap it to switch to a
  visual; tap again to come back.

![FAM mode on a computer](layout.png)

On a phone the layout fills the screen, keeps clear of the camera hole, and
shows ten white keys. MENU, Set-up makes them wider or narrower. The phone's
back gesture closes whatever is open. Going back twice leaves a lesson, and
twice more leaves the app, so an accidental swipe while playing does nothing.

## The seven modes

### SYNTH: play and shape sounds

| Control | What it does |
|---|---|
| SOUND | Eight sounds per project. Tap the name for the list, and to change how the sound is made |
| EFFECT | Off, Echo, Chorus, Crush, Sweep |
| OCTAVE | Slides the keys lower or higher |
| LOCK | Scale lock: keys outside the scale play the nearest scale note |
| KEY, SCALE | The home note and scale. LOCK, CHORD, and all of FAM follow them |
| CHORD | Off, three-note chords, four-note chords from one key |

Knob pages: **SOUND** (and **MORE** on Saw Mill) are the sound's own knobs.
**ENVELOPE** is Attack, Decay, Sustain, Release. **MOTION** is Speed (of the
wobble), Vibrato (pitch wobble), Wobble (tone or loudness wobble) and Glide
(sliding between notes). **EFFECT** holds the knobs of the chosen effect.

| How the sound is made | Knobs | Good for |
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
- **MENU, Sampler** records from the microphone or loads a WAV file. Middle C
  plays it as recorded.

### DRUM: pads and patterns

Eight pads: Kick, Snare, Hat, Open Hat (bottom row), Clap, Tom, Tick, Bell
(top row). Hitting a pad lower down is louder.

- Tap a pad to select that drum. The 16 step buttons then show its part.
- Tap a step: off, on, accent (yellow), off.
- **PATTERN** (top right) switches between eight patterns. While playing, the
  switch happens at the next bar.
- **RUN** mutes or unmutes the drum pattern. **CLEAR** empties it.
- Knobs: **DRUM** is Tune, Decay, Tone, Level for the selected drum.
  **GROOVE** is Swing and Tempo. **MAKER** writes a rhythm for the selected
  drum (see [Makers](#makers)).

### FAM: David Amo's voice and kick

FAM is a second instrument inside this one, built from the sound engines of
two instruments by David Amo: [MY-FAM](https://github.com/davidamomusic/my-fam)
and [FM-KICK](https://github.com/davidamomusic/fm-kick). It has a **VOICE**
(two oscillators, one note at a time) and a **KICK**, each with its own
sound and its own steps in every pattern. It keeps Sprocket's tempo, swing,
key and scale, and records to tape like everything else.

**The steps.** The lamps along the top switch steps on; a second tap makes an
accent, a third switches off. Slide along them to switch on several. Under
them is one *lane*, chosen in the row above; draw in it with a finger:

| Lane | Drawing higher means |
|---|---|
| NOTE (voice) | A higher note. Only notes of the key are there |
| PITCH (kick) | Tuned up or down, 12 half steps either way |
| LOUD | Louder |
| LENGTH (voice) | A longer note. At the very top it rings out by itself |
| REPEAT | The step splits into 2, 3 or 4 quick hits |
| CHANCE | Rules: 1st of 2, 2nd of 2 and so on up to 4th of 4 say in which rounds the step plays. At the very top, a coin toss |
| SLIDE (kick) | Slide into this step instead of hitting it, or play it backwards |

**Hold a lit lamp and turn a knob**, and only that step gets the new value.
A dot marks it. Up to four knobs per step.

**KEYS** plays the voice (or the tuned kick) by hand. **CABLES** is a small
patch bay: drag from a source above to a socket below, and set how strongly it
pulls with AMOUNT. Drag the plug away to pull it out.

**DICE** makes new things that fit your key and scale:

| Die | Rolls |
|---|---|
| GROOVE | A new voice, kick, tune and rhythm |
| SPREAD | Both rhythms, with their hits evenly spread |
| ANSWER | A phrase and its answer |
| MELODY | Only the tune |
| DRUMMY | A voice that behaves like a drum |
| VOICE, KICK, CABLES | Only that |

UNDO steps back through the last rolls.

Knob pages, VOICE: **OSC A**, **OSC B** (pitch, wave, level, and how far the
pitch sweep bends it), **BLEND** (FM, sync, noise), **FILTER**, **SHAPE**
(attack, decay), **DIRT** (drive, accent, glide), **CABLE**, **EFFECT**,
**GROOVE**, **MAKER**. On GROOVE, *Steps* sets how long this part's pattern
is; the voice and the kick can differ, and then slide past each other.

Knob pages, KICK: *Kind* chooses between seven ways of making a kick (808,
909, 606, Analog, FM, Shaper, Thunder) and FAM's own drum. The pages after it
are **TONE** (different for each kind), **BEND** (the pitch drop), **CLICK**,
**PUNCH**, **DIRT**, **FILTER**, **SUB**, **NOISE**, **EQ** and **EXTRA**.

#### Makers

A maker fills the steps with a rhythm from a simple recipe. Turn the first
knob on the MAKER page to choose one; the other three shape it.

| Maker | Recipe |
|---|---|
| Euclid | Spreads its hits as evenly as it can |
| Poly | Two pulses of different lengths, laid over each other |
| Metric | Strong beats are more likely than weak ones |
| Syncopate | Pushes beats a little early |
| Bounce | A bouncing ball: the gaps get shorter and shorter |
| Mirror | A random idea, then the same idea backwards |
| Fractal | Patterns that repeat inside themselves |
| Bits | Counts in binary: every number is a rhythm |
| Rolls | A steady beat with a drum roll in it |

### SEQ: note patterns

The same 16 steps, for notes played by the current sound.

- Tap a step to select it, then play a note or chord: it is written into the
  step and the selection moves on. Tap the selected step again to deselect.
- **STEP** page: Length (how many steps the note lasts) and Loudness for the
  selected step.
- **ERASE STEP** clears the selected step. With nothing selected the button
  reads **CLEAR** and empties the note pattern.

Scale lock and chord mode apply while you write.

### TAPE: record and layer

Four mono tracks. What goes onto a track is everything you hear *live*: your
playing, the drums, FAM, the note pattern. Tracks that are already playing
are not re-recorded.

| Control | What it does |
|---|---|
| TRACK 1 to 4 | Chooses the track that REC writes to |
| MUTE | Silences the selected track |
| UNDO | Removes the most recent recording (or brings back an erased track) |
| ERASE | Empties the selected track |
| COUNT-IN | Four clicks before recording starts from stopped |
| rewind | Back to the start (of the loop, when LOOP is on) |
| EXPORT | Makes an audio file |

Knobs: **TRACK** is Level and Pan for the selected track. **LOOP** is the
loop's Start bar and Length in bars.

- **With LOOP on**, REC captures **one lap** of the loop, counted from the
  moment recording starts, and stops by itself while playback carries on. A
  pattern that was playing into that take is on tape now, so its live version
  is muted for you (press RUN to bring it back).
- **With LOOP off** the tape runs straight on for up to eight minutes and REC
  keeps going until you stop.
- Recording **adds** to whatever is on the track (overdubbing).
- Things you play by hand are shifted slightly earlier on tape to cancel the
  delay between touching and hearing. If your takes still land early or late,
  see [Set-up](#menu).

A typical sketch: a beat on track 1; bass on track 2; chords on track 3;
melody on track 4; balance in MIX; perform the FX; export.

### FX: play the whole mix

Twelve effects from FM-KICK, on pads. Each works on everything you hear, for
as long as you hold it. Hold several at once.

- The knobs belong to the last pad you touched.
- **STAY ON** keeps pads down after you lift your finger; tap one again to
  let it go.
- **SNAP, SQUASH, TONE, DRIVE, LIMIT** are finishers. They stay on until you
  switch them off, and are part of the project.
- **The tape remembers your pads.** While REC is on, they are written along
  with the sound and play themselves back every time round. Record them on
  their own over finished tracks if you like. **CLEAR TAPE** removes only the
  pads; UNDO brings them back.

### MIX: balance

Pages: **LEVELS** (four track levels), **PAN** (left to right), **MASTER**
(Volume, Space, Room, Tempo). *Space* is the amount of reverb and *Room* is
how large the imaginary room is.

## MENU

| Page | |
|---|---|
| **Lessons** | Three courses: *Play the instrument*; *Talk about sound*, which has a word list of its own; and *Know the genres*, with maps of whole songs. Starting a lesson saves what you were working on and plays in a fresh project |
| **Project** | Name, save, open, delete, start over. **Send this project** packs everything into one `.sprocket` file for another phone or computer; **Open a project file** unpacks one |
| **Export** | A finished stereo WAV of the loop (as many rounds as you choose) or, with LOOP off, of the whole tape. On a phone, **Share** passes it to any other app |
| **Sampler** | Record from the microphone or load a WAV file |
| **Mods** | Visuals, colors, and your own screens: write and change them right there. See the [modding guide](MODDING.md) |
| **Set-up** | Width of the keys, buzzing, the sound delay, and a nudge for recordings that land off the beat |
| **About** | Credits and licenses |

Whatever you were working on, tape included, is remembered automatically and
comes back next time. Saving is for keeping a named copy.

A project is a folder of ordinary files, and a `.sprocket` file is an
ordinary zip of that folder: rename it to `.zip` on a computer and you can
open each tape track in any audio editor.

### Maps of songs

In *Know the genres* a map takes the place of the keys. Time runs from left to right, every layer of the
song has a row, and a row is colored in the bars where its layer plays.

- **Tap a section** (or anywhere in it) to play from its start. LOOP then repeats that section.
- **Tap a layer's name** to mute it. The name lights up while the layer sounds.
- **The arrows** above a map leaf through others. Maps of real tracks make no sound: start the track in your own
  player and tap a section at the moment you hear it begin, and the line follows along.
- **On the empty map** a tap on a square switches a layer on or off for eight bars, and sliding paints several.
  COPY puts the result on the clipboard as a sentence.

What the maps show, and where it comes from: [Know the genres](GENRES.md).

## Computer keyboard

```
 piano layout (LOCK off)            scale layout (LOCK or CHORD on)
   W E   T Y U   O P                 Q W E R T Y U I O P   upper octave
  A S D F G H J K L ; '              A S D F G H J K L ; '  scale steps 1, 2, 3...
```

| Key | |
|---|---|
| Z / X | Octave down / up |
| 1 to 8 | Sound (SYNTH), drum (DRUM), pattern (SEQ, FAM), track (TAPE, MIX), finisher (FX) |
| A S D F G H J K | The eight pads, in DRUM mode |
| Q W E R T Y, A S D F G H | The twelve pads, in FX mode |
| Space / Enter / Backspace | Play or stop / record / stop, twice to rewind |
| Tab | Next knob page |
| Left / Right | Choose a knob. Up / Down turns it |
| Esc | Silence everything |
| F11 | Full screen |

## Troubleshooting

**Notes feel late.** Bluetooth headphones and speakers add a delay of their
own, often a fifth of a second, that no app can remove. Play over the phone's
speaker or a cable. MENU, Set-up shows the delay Sprocket itself adds.

**Recordings are off the beat.** MENU, Set-up has a nudge: *earlier* if your
takes land late, *later* if they land early.

**The microphone records silence.** The app has to be allowed to use it. On a
phone: Settings, Apps, Sprocket, Permissions. Loading a WAV file always works.

**No sound after a phone call or another app.** Leave Sprocket and come back,
or press PLAY; it takes the sound back when the other app lets go.

**A mod doesn't show up.** MENU, Mods, *Reload all*, and read the message
there. The editor checks a screen before running it and says if something is
wrong.

**"The fast sound engine could not be loaded"** (in Set-up, on a computer).
Sprocket then plays through its original engine, written in GDScript, which
has everything except FAM and the FX pads. See
[DESIGN.md](DESIGN.md#the-two-sound-engines) for which systems have a
compiled one.
