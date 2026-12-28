# Words for sound

The vocabulary behind the second course ("Talk about sound" in MENU, Lessons). The app has the same list, with a
button on every word that opens the lesson that plays it.

It has one job: to let a person and Claude mean the same thing. The last column says what the word turns into when
the music is the hard SF racer's test kit. Names in `code` are in that kit's `make_kit.py` or `music_director.gd`.

## How to give a note

**Where, what, which way, how much.** Any part can be missing.

| | Ask yourself | For example |
|---|---|---|
| Where | Which layer? From when? | "the bed, from bar 9" |
| What | Which word below fits? | "is muddy" |
| Which way | More or less of it? | "clear it up" |
| How much | A touch, clearly, or a lot? | "a touch" |

- **No word for it?** Mute layers until it goes away. Then you have the *where*, which is half of the note.
- **Point at things.** A time in a recording, or a track you know ("more like tunnel vision, less like DNR"), often
  says more than an adjective.
- **Say what it should feel like** when you can't say what is wrong. "The structure feels abandoned; it should feel
  occupied by people who aren't here" is a usable note.
- **Match the volume** before saying which of two versions is better. The louder one nearly always wins.

These complaints sound alike and need different fixes:

| You might say | It could be |
|---|---|
| "The drums are weak" | too quiet (balance), no attack (soft), too far away (wet) |
| "Make it faster" | higher tempo, or more hits per bar (density) |
| "It feels empty" | too few layers, hollow chords, or too much room |
| "It's boring" | nothing changes (fills, drop-outs), or the beat is stiff |
| "It's too much" | too loud, too busy, too bright, or too many layers |
| "I can't hear the bass" | the speaker drops it (try headphones), or it is too quiet |


## What you're hearing

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Layer, stem | One loop in the stack: drums, bass, bed. |  | which file changes |
| Bed, pad | Long, soft chords that never stop. Mood and place. |  | `bed_a` to `bed_d`, `PAD` |
| Texture | Noise or hiss with no notes in it. |  | `texture_air`, `MIX['texture']` |
| Lead | The tune you'd hum. |  | not in the kit yet |
| Mix | All the layers together, and how they sit. |  | `MIX` |

## Time

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Tempo | Speed of the beat, in beats per minute. |  | `BAR` (all stems re-rendered) |
| Bar | Four beats; 1.4 seconds in the kit. |  | the unit every change lands on |
| Phrase | A group of bars that belongs together, eight here. |  | `request_state(..., 8)` |
| Harmonic rhythm | How often the chords change. |  | `LOOPS`: a, b, c are slow, d is fast |
| Density, busy | How many hits fit in a bar. | sparse | `Tier` LIGHT, MAIN, DENSE, or the patterns |

## Drums

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Two-step | Kick on 1 and after 3, snare on 2 and 4. |  | `MAIN_A` and its neighbors |
| Backbeat | The snare on 2 and 4. |  | `S` steps in a pattern |
| Accent | A louder hit. | ghost note | hit level |
| Ghost note | A quiet snare between the loud ones. | accent | `G` steps, `ghost_gain` |
| Half-time | Same tempo, snare on 3 only: feels half as fast. |  | a new pattern |
| Stiff | Every hit exactly on time and equally loud. | loose | timing and loudness spread in `lay_pattern` |
| Fill | A burst of drums leading into the next phrase. |  | `FILLS`, `play_fill()` |
| Drop-out | Drums vanish for a beat or two. |  | `drums_dropouts`, `play_dropout()` |
| Roll | One drum repeated quickly. |  | `FILLS`, half steps in a pattern |
| Stutter | A slice of everything repeated. |  | not in the kit yet |

## Chords

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Root | The note a chord is named after; the bass usually plays it. |  | `BASS` |
| Home | The note everything leans toward, A in the kit. |  | `TRANSPOSE` |
| Resolve | Land at home after some tension. | circle | order of steps in `LOOPS` |
| Tension | The feeling that something has to come next. | release | chord choice in `LOOPS`, `PAD` |
| Plain | Three-note chords, nothing added. | rich | fewer notes in `PAD` |
| Rich, color | Extra notes that make a chord softer and less certain. | plain | more notes in `PAD` |
| Hollow | The happy-or-sad note is missing. Open, cold. | rich | thirds out of `PAD` |
| Bittersweet | Sad with a soft rub in it. |  | the ninth in `PAD[1]` |

## Tone

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Bright | Plenty of highs. | dark | filters in `render_bed`: `fc_open`, lowpass |
| Dark | Few highs; soft, dull or warm. | bright | the same, lower |
| Muddy | Too much low middle; things blur. | clear | cut around 200 to 500 Hz |
| Harsh | Too much high middle; it bites. | smooth | cut around 2 to 5 kHz |
| Hissy | Too much at the very top. |  | lowpass, `texture_air` level |
| Boomy | Too much bass, or bass that rings on. | tight | bass level and envelope |
| Thin | Not enough bass or body. | full | bass level, highpass lower |

## Space

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Dry | Little or no room around it. Close. | wet | `ROOM` down for drums |
| Wet | Lots of room. Far away. | dry | `ROOM`, wet share in `render_bed` |
| Reverb | The sound of a room. |  | `reverb_ir` |
| Tail | What is left after a sound stops. |  | `rt_low`, `rt_mid`, `rt_high` |
| Echo, delay | Repeats you could count. |  | not in the kit yet |
| Wide | Spread to both sides. | narrow | `PAD_WIDTH` |

## Punch and dirt

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Attack | The first instant of a hit. |  | start of `kick`, `snare` |
| Punchy | A strong, short attack. | soft | attack up, compressor `attack_ms` |
| Gritty, crunchy | Distorted until it breaks up. | clean | `tanh` drive in `drum_bus` |
| Warm, saturated | A little distortion, no harshness. | clean | the same, less |
| Squashed | Loud and quiet evened out. | open | `compress`: threshold, ratio |
| Pumping | The mix ducks and swells with the beat. |  | `compress` release, bass envelope |

## Bass

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Sub | The lowest, nearly pure tone. Felt. |  | `bass_tone` |
| Growl, reese | Slightly out-of-tune, buzzy copies on top. | clean | the saw pair in `bass_tone` |
| Wub, wobble | A bass whose filter opens and shuts in time. |  | a new stem |

## Levels

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Balance | How loud the layers are against each other. |  | `MIX`, `layer_trim_db` |
| In front, behind | Louder and drier; quieter and wetter. |  | level and reverb together |
| A touch | Just noticeable, about 1 dB. |  | 1 dB |
| Clearly | About 3 dB. |  | 3 dB |
| A lot | 6 dB or more. |  | 6 dB |

## Changes

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Build | Layers are added. | breakdown | states in `music_director.gd` |
| Drop | The moment everything lands. |  | `request_state(DRUMS_BASS)` |
| Breakdown | Drums out, bed carries on. | build | `BED_BASS` or `BED_ONLY` |
| Riser | Noise climbing into a change. |  | `fx_riser`, `auto_riser` |
| Crash | A big cymbal on the first beat. |  | `fx_impact`, `auto_impact` |
| Cut | A switch with no overlap. | crossfade | drums, bass and effects do this |
| Crossfade | One fades out as the next fades in. | cut | `bed_crossfade_beats` |
| Seam | The join between two parts. |  | bar lines, what stays constant |

## Songs and styles

From the third course, [Know the genres](GENRES.md).

| Word | Means | Opposite | In the racer's kit |
|---|---|---|---|
| Section | A stretch with the same layers, usually 8 bars or a multiple of 8. |  | 8-bar loops |
| Arrangement, map | Which layers play in which bars. |  | the path through the states |
| Intro, outro | The way in and the way out. Often the bed alone. |  | `BED_ONLY` |
| Doorway | The bar or two where one section turns into the next. |  | `auto_riser`, `auto_impact`, `drums_fills` |
| Breakbeat, break | A drum loop cut from a recording of a drummer. "Break" can also mean the breakdown. |  | a new stem |
| Four on the floor | A kick on every beat. | half-time | a new stem |
| Trap hats | Fast hi-hats that stumble into rolls. |  | a new stem |
| 808 | A bass drum with a long, tuned tail. |  | a new stem |
| Stab | One short chord, hit once. Often into an echo. | pad | a new stem |
| Supersaw | Many slightly detuned saw waves at once. Wide and bright. |  | a new stem |
