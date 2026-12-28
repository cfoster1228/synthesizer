# Modding guide

Sprocket is meant to be taken apart. There are three easy things to add
without touching the rest of the project, and everything else can be read and
changed too.

| You want to... | Write a... | Put it in |
|---|---|---|
| Draw your own screen | `.gd` script | `mods/screens/` |
| Recolor the device | `.json` theme | `mods/themes/` |
| Teach something | `.json` lesson | `mods/lessons/` |

## Right on the device

Open **MENU, Mods**. Under *Your own files* you can start a new screen or a
new set of colors, tap a file to edit it, and press **Save and run**. If there
is a mistake, Sprocket says so and keeps the old screen running. **Send**
passes a file to somebody else; **Add a file** takes one in. (A screen is a
program. Only add ones from people you trust.)

## From a computer

Your mods folder is separate from the project, so updating never overwrites
your work. **Open folder** in MENU, Mods shows it:

| System | Path |
|---|---|
| Windows | `%APPDATA%\Godot\app_userdata\Sprocket\mods` |
| macOS | `~/Library/Application Support/Godot/app_userdata/Sprocket/mods` |
| Linux | `~/.local/share/godot/app_userdata/Sprocket/mods` |

After changing a file, press **Reload all** in MENU, Mods. You do not need to
restart, and any text editor will do. Running from the Godot editor is handy
while you are learning, because mistakes are listed in its Output panel with
line numbers. To move a screen to a phone, send the file there any way you
like and use **Add a file**.

The built-in screens, themes and lessons are in the project's own `mods/` and
`lessons/` folders. They are the best examples: copy one and change it.

---

## 1. Screens

A starter file, `my_first_screen.gd`, is created in your mods folder the
first time Sprocket runs. This is all of it:

```gdscript
extends "res://core/screen_mod.gd"

var dots: Array = []


func title() -> String:
	return "My First Screen"


func note_on(note: int, vel: float) -> void:
	# every note adds a dot; higher notes appear further right
	var x := remap(note, 36, 96, 20.0, w - 20.0)
	dots.append({"x": x, "y": h - 30.0, "size": 6.0 + vel * 14.0})


func update(dt: float) -> void:
	for d in dots:
		d["y"] -= 60.0 * dt      # float upward
		d["size"] *= 0.99        # and slowly shrink
	dots = dots.filter(func(d): return d["y"] > -20.0)


func draw(c: CanvasItem) -> void:
	text(c, Vector2(w / 2, 30), "play something", 16, col("dim"), 1)
	for d in dots:
		dot(c, Vector2(d["x"], d["y"]), d["size"], col("c"))
```

It appears in MENU, Mods as "My First Screen". Tap the device's screen to show
the chosen visual.

### What a screen can do

Override any of these. All are optional.

| Function | Called |
|---|---|
| `title() -> String` | For the name in the list |
| `kind() -> String` | To decide what the screen is for (see below) |
| `start()` | When the screen appears |
| `note_on(note, vel)` | A note started. `note` is a MIDI number (60 is middle C), `vel` is 0 to 1 |
| `note_off(note)` | A note ended |
| `drum(index)` | A drum hit: 0 kick, 1 snare, 2 hat, 3 open hat, 4 clap, 5 tom, 6 tick, 7 bell |
| `kick(vel)` | FAM's kick hit, by hand or by its pattern |
| `voice(note)` | FAM's voice played a note |
| `beat(step)` | The sequencer reached step 0 to 15 |
| `update(dt)` | Every frame; `dt` is seconds since the last one |
| `draw(c)` | Every frame; paint here |
| `touch(pos, pressed)` | The screen was tapped |

Things you can read:

| Name | What |
|---|---|
| `w`, `h` | Width and height of the screen. About 480 by 240 on a computer, 400 by 180 on a phone, and less tall during a lesson, so measure from these instead of using fixed numbers |
| `time` | Seconds since the screen appeared |
| `wave()` | The latest sound wave: about 1000 numbers from -1 to 1 |
| `level()` | How loud the output is, 0 to 1 |
| `notes()` | MIDI numbers of the notes sounding now |
| `bpm()`, `is_playing()` | Tempo and whether the transport is running |
| `pads_held()` | The FX pads sounding now, as a list of numbers from 0 to 11 |
| `app` | The whole instrument: `app.song` is the project, `app.engine` the audio engine |

Drawing helpers:

| Helper | |
|---|---|
| `col("ink")` | A theme color: `ink`, `dim`, `bg`, `a`, `b`, `c`, `d` |
| `text(c, pos, "words", size, color, align)` | `align` 0 left, 1 centered, 2 right |
| `dot(c, pos, radius, color)` | Filled circle. Looks the same as `c.draw_circle` and is much quicker on a phone |
| `rounded(c, rect, radius, color)` | Filled rounded rectangle |
| `header(c, "left", "right")` | A title line like the built-in screens have |

Everything else is Godot's own 2D drawing on `c`:
`c.draw_line(from, to, color, width)`, `c.draw_circle(center, radius, color)`,
`c.draw_rect(rect, color)`, `c.draw_arc(...)`, `c.draw_polyline(points, color, width)`,
`c.draw_colored_polygon(points, color)`. To draw a picture file, load it once
in `start()` with `Image.load_from_file(path)` and
`ImageTexture.create_from_image(image)`, then `c.draw_texture(texture, position)`.

Use the theme colors where you can, so your screen follows the chosen theme.

### Replacing a built-in screen

`kind()` returns `"visual"` by default, which puts the screen in the visuals
list. Return one of these instead and your script takes over that job:

```
"synth:sawmill"  "synth:glass"  "synth:string"  "synth:pipes"  "synth:sampler"
"drum"  "fam"  "seq"  "tape"  "fx"  "mix"  "map"
```

```gdscript
func kind() -> String:
	return "tape"      # this script is now the tape deck
```

Delete or rename the file and reload to get the original back. The built-in
versions are in `mods/screens/` to copy from; `tape.gd` shows how to read the
tape position and the track pictures. `"map"` is what the screen shows next to a
map of a song in the lessons; `app.song_map` and `app.map_bar()` tell it where we are.

### If it doesn't appear

- The first line must be exactly `extends "res://core/screen_mod.gd"`.
- GDScript indents with tabs.
- MENU, Mods lists files it could not load. The reason and line number are in
  Godot's Output panel.
- A mistake inside `draw()` or `update()` prints an error there each frame
  and the rest of that function is skipped; the instrument keeps running.

---

## 2. Themes

A theme is a list of colors. Copy `mods/themes/dusk.json` into your mods
folder's `themes/`, rename it, and change the values:

```json
{
	"name": "My Theme",
	"colors": {
		"body": "#222b33",
		"screen_bg": "#0d1218",
		"screen_a": "#ff6b5a"
	}
}
```

You only need to list the colors you want to change.

| Color | Used for |
|---|---|
| `body`, `panel`, `panel_lo`, `edge` | The case and its recesses |
| `label`, `label_dim` | Text on the case |
| `button`, `button_on`, `button_text`, `button_text_on` | Buttons, unlit and lit |
| `key_white`, `key_white_down`, `key_black`, `key_black_down`, `key_text` | Piano keys |
| `in_scale`, `out_scale` | Scale-lock dots and grayed keys |
| `hint` | Lesson highlights |
| `rec`, `play` | The record and play symbols |
| `screen_bg`, `screen_ink`, `screen_dim` | Screen background, main ink, faint ink |
| `screen_a`, `screen_b`, `screen_c`, `screen_d` | The four accent inks; also the four knob colors |

---

## 3. Lessons

A lesson is a JSON file with a list of steps. Put your own in the mods
folder's `lessons/`; they appear at the end of the lesson list.

```json
{
	"title": "Three blind mice",
	"unit": "My lessons",
	"summary": "The first line of a nursery rhyme.",
	"minutes": 2,
	"steps": [
		{
			"say": "Here is the tune. Press HEAR IT to listen again.",
			"do": [["mode", "synth"], ["slot", 0], ["lock", false]],
			"demo": [[64, 0.5], [62, 0.5], [60, 1.0]]
		},
		{
			"say": "Now you: E, D, C.",
			"wait": {"seq": [64, 62, 60]},
			"after": "That's it."
		}
	]
}
```

Each step can have:

| Field | Meaning |
|---|---|
| `say` | The text shown. Keep it under about 230 characters, so it stays readable on a phone |
| `say_phone` | Other words to use on a phone, for steps that mention a mouse or keyboard |
| `wait` | What must happen before moving on (table below). Leave it out for a NEXT button |
| `do` | Set-up instructions carried out when the step starts (table below) |
| `demo` | Notes the instrument plays: `[note, seconds]`, `[[notes], seconds]` for a chord, `[null, seconds]` for a rest |
| `after` | Praise shown when the step is completed |
| `keys` | Keys to light up (MIDI numbers). Filled in automatically from `wait` |
| `hide_keys` | `true` to not light the answer |
| `pads`, `steps` | Drum pads (0 to 7) and step buttons (0 to 15) to light up |
| `fx` | FX pads (0 to 11) to light up |
| `ab` | Two versions to switch between with buttons: a list of two `{"name": "dry", "do": [...], "demo": [...]}`. The first is on when the step starts. Such a step waits for NEXT, so there is time to go back and forth |
| `wrong` | What to say to a wrong answer, for a step with `pick` or `section` |
| `controls` | Controls to pulse: `knob1`..`knob4`, `keys`, `pads`, `steps`, `lanes`, `cables`, `dice`, `fxpads`, `play`, `rec`, `stop`, `loop`, `click`, `tempo`, `menu`, `mode_synth` (and `_drum`, `_fam`, `_seq`, `_tape`, `_fx`, `_mix`), `page_SOUND` (any page name), `sound`, `fx`, `octave`, `lock`, `key`, `scale`, `chord`, `pattern`, `run`, `clear`, `part_voice`, `part_kick`, `fam_sound`, `lane_note` (any lane), `surface_keys` (and `_cables`, `_dice`), `finish1`..`finish5`, `latch`, `clear_fx`, `track1`..`track4`, `mute`, `undo`, `erase`, `count_in`, `rewind`, `export`, `screen`, `map` |

### `wait` conditions

Several can be combined; all must be true.

| Condition | True when |
|---|---|
| `{"note": 60}` | That note is played |
| `{"seq": [60, 62, 64]}` | Those notes are played in order |
| `{"chord": [60, 64, 67]}` | Those notes are held together |
| `"any_octave": true` | Added to the three above: any octave counts |
| `{"notes": 8}` | Any eight notes are played |
| `{"distinct": 5}` | Five different note names are played |
| `{"drum": 0}` / `{"drums": 8}` | That pad is hit / any eight hits |
| `{"mode": "drum"}`, `{"page": "ENVELOPE"}` | The mode or knob page is showing |
| `{"engine": "glass"}`, `{"slot": 1}`, `{"fx": 1}` | Engine, sound number (from 0) or effect is chosen |
| `{"lock": true}`, `{"chord_mode": 1}`, `{"key": 7}`, `{"scale": "minor"}`, `{"octave": 5}` | Those settings match |
| `{"knob": 2}` | Knob 3 has been moved (knobs count from 0) |
| `{"knob": 2, "above": 0.5}` / `"below"` | Knob 3 is past that position (0 to 1) |
| `{"any_knob": true}` | Any knob has been moved |
| `{"playing": true}`, `{"recording": true}` | Transport state |
| `{"bars": 2}` | Two bars have played |
| `{"tempo_above": 130}` / `{"tempo_below": 80}` | Tempo |
| `{"drum_steps": {"0": [0, 8]}}` | Drum 0 has steps 0 and 8 switched on |
| `{"drum_accents": {"0": [0]}}` | Drum 0 has an accent on step 0 |
| `{"steps_filled": 4}` | The note pattern has four steps with notes |
| `{"step_selected": true}` | A step is selected in SEQ mode |
| `{"take": true}` | A recording has just finished |
| `{"track": 1}` | Track 2 is selected (tracks count from 0) |
| `{"track_audio": 0}` / `{"track_empty": 0}` | Track 1 has / has no audio |
| `{"loop": true}`, `{"drum_on": true}`, `{"seq_on": true}` | Loop and pattern switches |
| `{"part": "kick"}`, `{"lane": "loud"}`, `{"surface": "cables"}` | What FAM mode is showing |
| `{"voice_steps": [0, 4]}`, `{"voice_accents": [0]}`, `{"kick_steps": [0, 8]}` | Those FAM steps are on (or accented) |
| `{"fam_steps": 12}`, `{"kick_hits": 3}`, `{"tune": 4}` | At least 12 voice steps on; exactly 3 kicks; at least 4 different notes |
| `{"lane_used": "chance"}`, `{"rules": 2}`, `{"locks": 1}` | Some lit step uses that lane; so many steps have a rule; so many have knobs of their own |
| `{"new_sound": true}`, `{"roll": "groove"}` | FAM's sound has changed; that die was rolled |
| `{"maker": 1}`, `{"length": 12}` | A rhythm maker is chosen (1 is Euclid); FAM's pattern is that long |
| `{"cable": [3, 6]}`, `{"unplugged": true}` | Input 3 (Cutoff) is fed by source 6 (Random); a cable was pulled out |
| `{"pads_tried": [9, 2]}`, `{"pads_together": 2}`, `{"select_fx": 9}` | FX pads were held, at some time or at once; the knobs show that effect |
| `{"finisher": 1}`, `{"latch": true}`, `{"fx_on_tape": true}` | A finisher (0 to 4) is on; STAY ON is on; pads are on the tape |
| `{"visual": true}` | The screen is showing a visual |
| `{"export": true}` | A file has been exported |
| `{"muted": [0, 1]}` | Exactly those tracks are muted |
| `{"both": true}` | Both versions of an `ab` have been heard |
| `{"pick": 1}` | A question: the buttons are mixed up and say only A and B, and THIS ONE was pressed while version 1 played (0 is the first) |
| `{"section": [2]}` | That section of the map was tapped (any of the listed ones; 0 is the first) |
| `{"reach": 8}` | The music has played past bar 8 of the map |
| `{"tried": 3}` / `{"tried": [2, 3]}` | Three different names on a chart were tapped / those two were |
| `{"leafed": 3}`, `{"shown": ["m10", "m13"]}` | Three other maps were looked at; one of these is showing |
| `{"cells": {"0": [0, 1, 1, null]}}` | On an empty map, layer 0 is off, on, on, and anything in the last column |
| `{"copied": true}` | COPY was pressed |

### `do` instructions

Each is a small list: `["mode", "drum"]`.

`mode`, `page`, `slot`, `engine`, `reset_slot`, `fx`, `knob` (index, value),
`lock`, `chord`, `key`, `scale`, `octave`, `tempo`, `metronome`, `pattern`,
`clear` (`"all"`, `"drums"`, `"notes"` or `"fam"`), `drum_step` (drum, step, 0/1/2),
`set_step` (step, [notes], length), `select_drum`, `drum_on`, `seq_on`,
`loop` (on, start bar, bars), `track`, `play`, `stop`, `rewind`, `visual`.

For FAM and the effects: `part`, `lane`, `surface`, `fam_on`, `kick_on`,
`fam_sound` (`"voice"` or `"kick"`, number), `fam_steps` (`"voice"` or
`"kick"`, sixteen numbers 0/1/2), `fam_notes` (sixteen scale steps),
`fam_len` (`"voice"` or `"kick"`, steps), `cable` (input 0 to 7, source 0 to 7,
amount 0 to 127 with 64 in the middle),
`unplug`, `dice_seed`, `select_fx`, `fx_latch`, `clear_fx`, `finishers_off`.

For listening lessons: `names` (what is on each tape track; also empties the tape),
`tape` (track, `[[clip, bar, bars, first bar], ...]`: puts clips from `lessons/audio` on
it, the last three optional), `level` (track, 0 to 1; glides), `pan` (track, -1 to 1),
`mutes` (the muted tracks), `space` (0 to 1), and `["tempo", "clips"]` for the clips' own
tempo.

For songs and maps: `song` (a name from `lessons/songs.json`: puts the whole song on the
tape and shows its map where the keys were), `excerpt` (name, first bar, bars: only
those, looped, without a map), `map` (name, and if you like a list of names to leaf
through: a map without sound), `stay` (first bar, bars: loops them), `run` (bar: plays on
from there to the end), `mark` (first bar, bars: points at them; `["mark"]` stops).

A lesson can also have `"course": "sound"` or `"course": "genres"` to appear in the second
or third course, and an `"ending"`, said after the last lesson.

The built-in lessons in `lessons/` use all of these.

### Songs and their maps

`lessons/songs.json` holds the examples of the third course. One of them, shortened:

```json
"phonk": {
	"title": "Drift phonk",
	"about": "a typical shape",
	"bar": 75520,
	"sections": [["Intro", 8], ["Drop", 32]],
	"rows": [
		{"name": "DRUMS", "blocks": [[8, 32, ""]], "parts": [["phonk_drums", 8, 32, 0]]},
		{"name": "COWBELL", "blocks": [[0, 8, "filtered", 0.45], [8, 32, "tune"]],
			"parts": [["phonk_bell_dark", 0, 8, 0], ["phonk_bell", 8, 32, 0]]}
	]
}
```

| Field | Meaning |
|---|---|
| `bar` | Samples in one bar, at 44,100 a second. The clips must have been made to it; the tempo follows from it |
| `sections` | Name and length in bars, one after another |
| `rows` | The layers, four at most, one for each tape track |
| `blocks` | What is drawn: first bar, bars, a word, and how strong the color is (1 if left out) |
| `parts` | What is played: clip, first bar, bars, first bar inside the clip. A clip is eight bars long and goes round when more are asked for |

A map without `bar` has a `bpm` instead, and `lead_in`: the seconds in the recording before its first bar. It makes no
sound and is for following a track that plays somewhere else. `"kind": "build"` is an empty map, with a
`clip` and a list of `on` squares for each row. `"kind": "chart"` uses the rows for anything else, such as
tempos: `from`, `to`, `ticks`, and a `play` for each row (song, first bar, bars) that is heard when its name is tapped.

---

## 4. Going further

The rest of the project is ordinary Godot, plus a sound engine in C. Good
places to start reading:

| File | What you can change there |
|---|---|
| `core/song.gd` | The eight factory sounds (`PRESETS`) and the list of ways to make a sound |
| `core/music/theory.gd` | Scales and chords. Add a scale to `SCALES` and `SCALE_ORDER` and it appears on the SCALE control |
| `core/fam.gd`, `core/rack.gd` | Names and pages of FAM's and the effects' knobs |
| `core/amo/` | David Amo's factory sounds, dice and rhythm makers |
| `core/app.gd` | Keyboard layout (`PIANO_KEYS`), default colors, everything the buttons do |
| `ui/main.gd` | Where every control sits (`arrange()`) |
| `native/src/synth.c`, `drums.c`, `effects.c` | How each sound, drum and effect is made |

To change the sound itself, edit `native/src/` and run `native/build.sh linux`
(or `mac`, `windows`, `android`; see the top of that file for what it needs).
`native/build.sh test` measures the result. The rules in there are the usual
ones for sound code: no waiting, no allocating memory and no printing in
anything that runs per block.

`core/audio/` still holds the original engine, entirely in GDScript. It is a
readable version of the same synth, drums, effects and tape, and it is what
plays when the compiled one can't be loaded. To hear it, start Sprocket with
`-- --old-engine`.

David Amo's files keep his license, the Mozilla Public License 2.0. If you
pass on a changed version of any file in `native/amo/` or `core/amo/`, the
source of that file has to come with it.
