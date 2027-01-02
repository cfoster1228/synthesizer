# Modding guide

Sprocket is meant to be taken apart. There are seven easy things to add without
touching the rest of the project, and everything else can be read and changed
too.

| You want to... | Write a... | Put it in |
|---|---|---|
| Draw your own screen | `.gd` script | `mods/screens/` |
| Recolor the device | `.json` theme | `mods/themes/` |
| Teach something | `.json` lesson | `mods/lessons/` |
| Write a piece of music as text | `.json` style | `mods/styles/` |
| Keep a sound, or a drum kit | `.json` sound, kit | `mods/sounds/`, `mods/kits/` |
| Build a wall as text | `.json` wall | `mods/walls/` |

## Right on the device

Open **MENU, Mods**. Under *Your own files* you can start a new screen or a
new set of colors, write your project down as a style, tap a file to edit it,
and press **Save and run**. If there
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
| `catches(pos) -> bool` | Say `true` where a finger should draw or push something: then `touch` and `drag` get it, and a tap there doesn't flip to the visual |
| `drag(pos)` | That finger moved |

Things you can read:

| Name | What |
|---|---|
| `w`, `h` | Width and height of the screen. About 480 by 240 on a computer, 400 by 180 on a phone, and less tall during a lesson, so measure from these instead of using fixed numbers |
| `time` | Seconds since the screen appeared |
| `wave()` | The latest sound wave: about 1000 numbers from -1 to 1 |
| `level()` | How loud the output is, 0 to 1 |
| `notes()` | MIDI numbers of the notes sounding now |
| `bpm()`, `is_playing()` | Tempo and whether the transport is running |
| `pads_held()` | The FX pads sounding now, as a list of numbers: 0 to 11, and 12 to 23 for the second dozen |
| `app` | The whole instrument: `app.song` is the project, `app.engine` the audio engine, `app.knobs_now()` the eight knobs of the sound as they stand this moment, also while the pattern turns them |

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
"synth:sawmill"  "synth:glass"  "synth:string"  "synth:pipes"  "synth:sampler"  "synth:draw"
"synth:storm"  "synth:acid"  "synth:swarm"  "synth:choir"  "synth:chopper"  "synth:duo"  "synth:buzz"
"drum"  "fam"  "seq"  "song"  "tape"  "fx"  "mix"  "map"
```

```gdscript
func kind() -> String:
	return "tape"      # this script is now the tape deck
```

Delete or rename the file and reload to get the original back. The built-in
versions are in `mods/screens/` to copy from; `tape.gd` shows how to read the
tape position and the track pictures, `synth_draw.gd` how to draw with a finger. `"map"` is what the screen shows next to a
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
| `demo` | Notes the instrument plays: `[note, seconds]`, `[[notes], seconds]` for a chord, `[null, seconds]` for a rest. `"score"` plays what is on the sheet |
| `score` | A sheet of music or a picture in the place of the screen and the knobs, see [Sheets and pictures](#sheets-and-pictures). It stays until another step brings a new one, or `do` has `["score"]` |
| `choices` | Two to eight buttons with these words, for `wait` with `choose` |
| `picks` | With `"choose": true`: a list of `do` instructions for every button |
| `ear` | `true`: the keys stay dark during the demo until the step is done, and hints only say higher or lower |
| `after` | Praise shown when the step is completed |
| `keys` | Keys to light up (MIDI numbers). Filled in automatically from `wait` |
| `hide_keys` | `true` to not light the answer |
| `pads`, `steps` | Drum pads (0 to 7) and step buttons (0 to 15) to light up |
| `fx` | FX pads (0 to 11, on the page that is open) to light up |
| `cells` | Squares of the big grid to light up: `[[row, step], ...]`. The row is a drum (0 to 7), or a note number in SEQ |
| `ab` | Two versions to switch between with buttons: a list of two `{"name": "dry", "do": [...], "demo": [...]}`. The first is on when the step starts. Such a step waits for NEXT, so there is time to go back and forth |
| `wrong` | What to say to a wrong answer, for a step with `pick`, `section` or `choose`. With `choose` it can be a list, one for each button |
| `otherwise` | For steps on the wall: what to see to when somebody skips the step, like `wall_has` below. Cables that `wait` names exactly are plugged by themselves |
| `controls` | Controls to pulse: `knob1`..`knob4`, `keys`, `pads`, `steps`, `lanes`, `cables`, `dice`, `fxpads`, `play`, `rec`, `stop`, `loop`, `click`, `tempo`, `menu`, `mode_synth` (and `_drum`, `_fam`, `_seq`, `_tape`, `_fx`, `_mix`), `page_SOUND` (any page name), `sound`, `fx`, `octave`, `lock`, `key`, `scale`, `chord`, `ruler`, `slide_rule` (the strip itself), `patch_bay`, `plug_wobble` (any source), `socket_k2` (any socket), places on the wall (`out:wave.saw`, `in:filter.cutoff`, `knob:tide.speed`, `mod:envelope`, `screen:steps`), its buttons `wall_add`, `wall_list`, `wall_check`, `wall_undo`, `wall_power`, `wall_keys`, `wall_amount`, `wall_turn`, `wall_copy`, and `tile_wave` (any module in ADD), `pattern`, `run`, `clear`, `part_voice`, `part_kick`, `fam_sound`, `lane_note` (any lane), `surface_keys` (and `_cables`, `_dice`), `score` (the sheet), `paper` (SCORE in the big grid), `finish1`..`finish5`, `latch`, `clear_fx`, `track1`..`track4`, `mute`, `undo`, `erase`, `tricks`, `trick_back` (or any other trick), `count_in`, `rewind`, `export`, `screen`, `map`; in DRUM and SEQ `kit`, `lane`, `grid_open`, `bar`; `catch` (a lesson that points at it brings it up); in the big grid `grid`, `grid_close`, `lane_a`..`lane_d`, `bars`, `bar1`..`bar4`, `lower`, `higher`, `vary`, `moves`, `lines` (the movements), `moves_add` (+ KNOB), `move_erase`, `pat_undo`; in SONG `song_strip`, `section_add` (and `_copy`, `_name`, `_delete`, `_left`, `_right`), `rest_drums` (or any part); in MIX `faders`, `part_a` (or any part); in FX `fx_bank` |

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
| `{"hear": "drums a"}`, `{"silent": "b"}` | Those parts are on / muted in MIX: `drums`, `a`, `b`, `c`, `d`, `fam`, `kick`, `wall`, `keys` |
| `{"no_drum_steps": {"0": [4, 12]}}` | Nothing on those steps |
| `{"hits": 8}` | The pattern has eight drum hits |
| `{"note_track": "b"}`, `{"grid": true}`, `{"pattern": 2}`, `{"bars_long": 2}`, `{"bank": 2}` | That track, the big grid, that pattern (1 is the first), that length in bars, that page of FX pads |
| `{"note_steps": [2, 6]}`, `{"of": [45]}` | The current track has notes on these steps / and none but these, in any octave |
| `{"line_notes": 3}`, `{"note_accents": 2}`, `{"slides": 1}` | So many different notes, accents, slides on the current track |
| `{"sound": "Acid Line"}`, `{"kit": "Trance"}`, `{"kind": [0, [9, 11]]}` | That sound or kit is chosen; pad 0 has one of these kinds of drum |
| `{"sound_changed": "Warm Keys"}`, `{"kit_changed": "Sprocket"}` | Any other than this one |
| `{"sections": 4}`, `{"song_bars": 32}`, `{"chosen": 2}` | The song has so many sections / bars; section 2 is chosen (1 is the first) |
| `{"ending": ["Build"]}`, `{"sweep": 1}`, `{"rests": "drums"}`, `{"arranged": true}` | About the chosen section: how it ends, its filter (1 opens, 2 closes), who rests. `arranged`: somewhere in the song a part rests and somewhere there is an ending |
| `{"song_at": 3}`, `{"any_song_at": true}` | The song is playing and has come to section 3 / to its last one |
| `{"arp_on": true}`, `{"held": 3}` | The arpeggiator is on; three keys are down at once |
| `{"ruler": true}`, `{"run": 7}`, `{"shake": 0.6}` | The ruler is there instead of the keys; one finger has passed seven notes without lifting; it is that far up in the waves (0 to 1) |
| `{"pump_above": 0.5}`, `{"swing_above": 0.2}` | The pump and the swing are at least that strong |

| `{"choose": 1}` | The second of the `choices` was tapped. `{"choose": true}`: any of them |
| `{"read": true}` | Every note on the sheet was played, in order, as slowly as you like |
| `{"tap": true}`, `{"perform": true}` | One round of the sheet in time with the music: tapped on any pad or key, or played on the right keys. `"loose": 2.2` allows for more ticks of imprecision (1.7 otherwise; a quarter has 12) |
| `{"place": [60, 67]}` | Those notes were tapped onto a sheet with `"touch": true` |
| `{"walk": [0, 7, 2]}` | C, G and D were played in that order, in any octave, or tapped on the `circle` |
| `{"chords": ["Am", "F", "C"]}` | Those chords were played one after another. `"travel": 7` allows no more than seven half steps of movement from one to the next |
| `{"chord_is": "C/E"}` | That chord is being held, with that note at the bottom |
| `{"path": 8, "end": "C"}` | Any eight chords, the last one C |
| `{"pairs": 5}` | Five different distances between two held notes |
| `{"paper": true}` | SCORE is on in the big grid |
| `{"wall_cable": "wave.saw > filter.in"}` | That cable is on the wall. A list means all of them, and `*` stands for anything: `"wave.* > out.*"` |
| `{"wall_no_cable": "* > out.left"}`, `{"wall_more": 2}` | There is none like it; two cables have been plugged in since the step began |
| `{"wall_knob": "tide.speed"}` | That knob of a module has been turned, or is `"above"` or `"below"` a place. `"moved": 0.2` says how far. A list means any of them |
| `{"wall_knobs": {"steps.length": [0.5, 0.6]}}` | All of these knobs are between two places |
| `{"wall_amount": "filter.cutoff", "above": 0.6}` | How strongly the cable in that input pulls, -1 to 1; `"below"` and `"moved"` as well |
| `{"wall_mods": ["echo", "wave2"]}` | These modules are there |
| `{"wall_bars": 4}`, `{"wall_lamps": 2}` | So many bars of STEPS were moved, so many of its lamps switched |
| `{"wall_told": "envelope"}`, `{"wall_check": true}`, `{"wall_open": true}` | The name of that module was tapped; CHECK was asked; another wall was put up (or one from a list of names) |
| `{"wall_finger": 1.5}`, `{"wall_heard": 0.02}`, `{"wall_on": false}` | A finger has been on FINGER for so many seconds; the wall is at least that loud; it is off |
| `{"plug": ["k2", "wobble"]}` | The chosen sound has a cable from Wobble to its third knob. `true`: any cable at all |
| `{"tricks": true}`, `{"trick": "back"}` | The tape tricks are open; that one has been done: `back`, `half`, `double`, `earlier`, `later`, `fade_in`, `fade_out`, `again`, `bounce` or `undo`. A list means any of them, `"times": 3` so often |
| `{"catching": true}`, `{"moves_view": true}` | CATCH is on; MOVES is on in the big grid |
| `{"moves": "k0", "span": 0.3}` | That knob of the current track moves by itself, over at least so much of its range, and no finger is on it. `""` is any knob. With `"rises": 0.4` the line has to fill the pattern and end that much higher than it began. Names as in [the moves of a style](#4-styles) |
| `{"moving": 2}`, `{"overruled": true}` | So many knobs of the track move; a finger has turned one against its movement |
| `{"melody": ["lands", "steps"]}` | The current track is a tune with these qualities: `lands`, `steps`, `peak`, `returns`, `breathes`, `home`, `open`, `asks`, `range`, and for a bass `roots` and `walks`. `"least": 10` also wants ten notes, `"need": 5` keeps the hints back until there are five |
| `{"ticks": 5}` | Any five of the first six of them |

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

For tracks, songs and styles: `style` (id, pattern from 1, and the parts to hear, such as
`"drums a"`: loads a piece from `styles/`), `parts` (`"drums a"`, or `""` for all),
`note_track` (`"a"`), `notes` (`"a"`, a line in [the words of a style](#4-styles)), `beat`
(`"kick"`, `"x...x...x...x..."`), `bars`, `sound`, `kit`, `swing`, `arp` (kind, speed,
octaves, length), `turn` (knob of the sound, 0 to 7, value), `shape` (`"env"`, `"mot"`,
`"fxp"` or `"fxp2"`, which one, value), `mono` (1: one note at a time, 2: tied, 0: many), `plug` (`"k2"`, `"wobble"`, 0.4: a cable of the
chosen sound; without a source it comes out, and `["plug"]` takes out all), `ruler` (true: the strip in place of the keys), `part_level`, `width` (part, value), `pump` (how
deep, how long in beats, `"kick"` or `"beat"`), `grid`, `bank` (1 or 2), `select_part`,
`section` (go there, 1 is the first), `go` (to a bar of the song), `ending` (section, how),
`filter` (section, 0 to 2), `song_loop`, `track_len` (`"a"`, steps: this track starts over after
so many), `move` (`"a"`, `"k0"`, `"0:20 32:90"`: this knob moves by itself, in the words of
[a style](#4-styles); without the last one it stops), `moves_view` (true: the big grid shows
the movements), `catch`, `paper` (true: the big grid as sheet music), `keep` (a name: saves a copy of what the
lesson has led to among the projects), and `fresh`: an empty instrument.

For the wall: `["wall", "bells"]` puts up a wall from `walls/`, and `["wall", {...}]` one that is
written right there, [as in such a file](#6-walls). `wall_has` sees to it that something is there and
leaves everything else alone: `["wall_has", {"rows": [["echo"], []], "set": {"echo.mix": 0.4},
"cables": ["wave.saw > echo.in"], "without": ["filter.in"]}]`. `wall_keys` (true or false) brings
the keys or puts them away.

For listening lessons: `names` (what is on each tape track; also empties the tape),
`tape` (track, `[[clip, bar, bars, first bar], ...]`: puts clips from `lessons/audio` on
it, the last three optional), `level` (track, 0 to 1; glides), `pan` (track, -1 to 1),
`mutes` (the muted tracks), `space` (0 to 1), `tricks` (true: the tape tricks instead of the keys), and `["tempo", "clips"]` for the clips' own
tempo.

For songs and maps: `song` (a name from `lessons/songs.json`: puts the whole song on the
tape and shows its map where the keys were), `excerpt` (name, first bar, bars: only
those, looped, without a map), `map` (name, and if you like a list of names to leaf
through: a map without sound), `stay` (first bar, bars: loops them), `run` (bar: plays on
from there to the end), `mark` (first bar, bars: points at them; `["mark"]` stops).

A lesson can also have `"course": "theory"`, `"wall"`, `"sound"`, `"genres"` or `"road"` to appear in one
of the other courses, and an `"ending"`, said after the last lesson.

The built-in lessons in `lessons/` use all of these.

### Sheets and pictures

```json
"score": {"text": "C4:q E4 G4:h | r:q F4:e. G4:s E4+G4+C5:h", "names": true}
```

A note is a letter, `#` or `b` if needed, and an octave; `+` puts notes on one stem, `r` is a
rest, and `x` a tap without a pitch. After a colon comes its length: `w` `h` `q` `e` `s` for whole,
half, quarter, eighth and sixteenth, with `.` for a dot, `t` for one of three, `~` for a tie to the
next note. The length stays the same until another one comes. Bar lines (`|`) are for your own
eyes. What the signature says is read from KEY and SCALE.

| Field | Meaning |
|---|---|
| `kind` | `"notes"` (this is what you get without one), `"rhythm"` (one line, no pitches), or a picture, see below |
| `track` | Instead of `text`: a track of the pattern, `"a"` to `"d"` |
| `clef` | `"treble"`, `"bass"` or `"grand"` for both. Chosen by itself if left out |
| `beats` | 3 for a waltz; 4 otherwise |
| `names`, `count`, `numbers` | Write the names, the counting (1 e & a) or the numbers of the scale underneath |
| `above` | Words over the notes: `[[tick, "Am"], ...]`. A quarter has 12 ticks, a bar 48 |
| `lines` | On how many lines to print it |
| `line` | `true`: a red line moves with the music |
| `touch` | `true`: a finger can put notes on the staff |
| `no_meter` | `true`: no 4/4 at the front |

The pictures follow what is being played:

| `kind` | Shows | Its fields |
|---|---|---|
| `comb` | The overtones of one or two notes, and where they meet | `notes`, `lit` (numbers of teeth), `mix` (`true`: as loud as they are in the chosen sound, for sounds drawn from overtones), `empty` (what to say before a note is played) |
| `circle` | The twelve notes in fifths | `words` (lines beside it), `seen`, `path` |
| `fifths` | The same as a row, with a window over the key | `tap_key` (`true`: a tap changes the key) |
| `family` | The seven chords of the key, sorted by what they do. A tap plays one | |
| `voices` | The last chords, and how far each voice had to move | `columns`, `chords` (to show some from the start) |
| `tune` | The current track as a line over the chords of the others | `empty` |
| `coach` | A list of what makes a tune work, with ticks | `rules` |

### Songs and their maps

`lessons/songs.json` holds the examples of the course about genres. One of them, shortened:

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

## 4. Styles

A style is a whole small piece of music written down as text: tempo, drums, sounds,
patterns, and the order they come in. MENU, Styles lists the ones in `styles/` and
your own. The quickest start is **This project as a style** in MENU, Mods: it writes
down what you have, and you can read it, change it and press *Save and run* to
hear the difference. A small one:

```json
{
	"name": "Kitchen techno",
	"about": "Pots, pans and one bass note.",
	"bpm": 132, "key": "A", "scale": "minor", "swing": 0.1, "space": 0.3,
	"kit": "Kitchen",
	"drums": {"kick": {"kind": "Stomp Kick", "level": 0.9}},
	"tracks": {
		"A": {"sound": "Deep Sub", "level": 0.8},
		"B": {"sound": "Dub Stab", "level": 0.6, "width": 0.5, "k": {"2": 0.4}}
	},
	"pump": [0.5, 0.6, "kick"],
	"patterns": [
		{"bars": 1, "drums": {"kick": "x...x...x...x...", "hat": "..x...x...x...x."}, "A": ". . A1 . . . A1 . . . A1 . . . A1 ."},
		{"bars": 2, "drums": {"kick": "x...x...x...x...", "clap": ["....x.......x...", "....x.......x.x2"]},
			"A": ". . A1 . . . A1~ C2 . . A1 . . . G1! .",
			"B": [".:6 A3+C4+E4:2 .:8", ".:16"]}
	],
	"chain": [["Beat", 1, 8, {"end": "Fill"}], ["Stabs", 2, 16, {"filter": "opens", "end": "Build"}], ["All", 2, 16]]
}
```

**Drums** have one sign for each step; spaces and `|` are only for the eye. The rows are
`kick`, `snare`, `hat`, `open`, `clap`, `tom`, `extra` and `bell`, whatever the kit puts there.

| Sign | |
|---|---|
| `.` | Nothing |
| `x` `X` `o` | A hit, a loud one, a quiet one |
| `2` `3` `4` | That many quick hits in one step |
| `?` | A hit half of the time |

**Notes** have one word for each step.

| Word | |
|---|---|
| `.` | Nothing |
| `E2`, `F#3`, `Bb1` | A note |
| `E2+G2+B2` | A chord |
| `-` | The note before goes on |
| `E2:8`, `.:8` | A note, or nothing, for eight steps |
| `E2!` `E2~` `E2o` | With an accent, sliding into the next one, quiet |
| `E2x3` `E2?` | Three quick ones, half of the time |

A line that is shorter than its pattern repeats, and a list of lines is read one after
the other, so you can write a line for each bar.

**Knobs that move by themselves** are lines from corner to corner, in `moves`:

```
"moves": {"A": {"k2": "0:20 48:90 60-", "pan": "0:0 63:100"}}
```

`0:20` is 20 percent at step 0, and from there it goes in a straight line to 90 at step
48. The last value stays to the end, unless `60-` lets go of the knob at step 60. The
names: `k0` to `k7` the knobs of SOUND and MORE, `env0` to `env3`, `mot0` to `mot3`, `fx0`
to `fx3` the effect, `fxb0` to `fxb3` the second one, and `level`, `pan` (50 is the
middle), `width`, `space`. Eight for each track at most.

| Field | Meaning |
|---|---|
| `kit`, `drums` | A kit from the list, and changes to single drums: `kind`, `tune`, `decay`, `tone`, `level` |
| `tracks` | For `A` to `D` a `sound` from the list (or `own`: a whole sound, as in a sound file), `level`, `pan`, `width`, `send` (into the Space), `pump` (0 or 1); `k`, `env`, `mot`, `fxp`, `fxp2` change single knobs, counted from 0; `fx`, `fx2`, `arp`, `mono`, `cables` as in a sound file |
| `drums_part`, `keys_part` | The same faders for the drums and your own hands |
| `pump` | How deep, how long in beats, set off by the `"kick"` or every `"beat"` |
| `patterns` | Up to 16. `bars` is 1, 2 or 4; `lens` gives each track its own length in steps, 0 for the whole pattern; `moves` turns knobs, see above; `fine` holds what the signs can't say; `fam` is FAM's part |
| `chain` | The song: name, pattern (1 is the first), bars, and if you like `off` (who rests: `"drums a"`), `filter` (`"opens"`, `"closes"`), `end` (`"Fill"`, `"Crash"`, `"Fill, crash"`, `"Cut"`, `"Roll"`, `"Rise"`, `"Build"`) |

A style can have a `"wall"` as well, written [as in a file of its own](#6-walls), and `"wall_part"` for
its fader (`{"level": 0.7}`).

Mistakes don't stop a style from opening; MENU, Mods says what it didn't understand.
Recordings and the tape are not part of a style.

---

## 5. Sounds and kits

*Keep this sound* and *Save this kit* write a file each. You can open and change them
like everything else:

```json
{"name": "Rusty saws", "engine": "storm", "octave": 4,
	"k": [0.5, 0.8, 0.6, 0.1, 0.0, 0.0, 0.2, 0.3], "env": [0.0, 0.4, 0.7, 0.2], "mot": [0.5, 0.0, 0.0, 0.0],
	"fx": 5, "fxp": [0.2, 0.7, 0.5, 0.5], "fx2": 1, "fxp2": [0.5, 0.4, 0.4, 0.3], "arp": [0, 3, 1, 0.6], "trim": 1.0}
```

`k` are the knobs of SOUND and MORE in order, `env` and `mot` those of ENVELOPE and
MOTION, all from 0 to 1. `fx` and `fx2` count through the list of effects (0 is off), `fxp`
and `fxp2` are their knobs. `arp` is kind, speed, octaves, length. `trim` makes the sound
as loud as its neighbors. `mono` 1 plays one note at a time, 2 ties them (the tone goes on and only its pitch changes). A drawn wave is `wave`, 64 numbers from -1 to 1.

`cables` are the sound's patch cables, one for each socket at most:
`"cables": {"k2": ["wobble", 0.35], "level": ["kick", -0.8]}`. The sockets are `k0` to `k7`,
`pitch` and `level`, the sources `note`, `touch`, `volume`, `snap`, `wobble`, `tide`, `stairs`,
`random` and `kick`, and the number is how strongly it pulls, from -1 to 1.

A kit is `{"name": "...", "kit": [[kind, tune, decay, tone, level], ...]}` with eight rows.
The kinds are numbered as in `KINDS` in `core/sounds.gd`.

---

## 6. Walls

*Keep the wall you have now* (WALL, WALLS) writes a file, and so does your text editor.
This is a whole wall:

```json
{
	"name": "A wave that breathes",
	"about": "Press PLAY",
	"bpm": 100, "key": 9, "scale": "minor",
	"rows": [
		["clock", "steps", "wave"],
		["tide", "filter", "echo", "out"]
	],
	"set": {
		"steps.bars": [0, 0.3, 0.5, 0.2, 0.7, 0.5, 0.3, 0.1],
		"steps.lamps": "x.xx.xxx",
		"filter.cutoff": 0.4
	},
	"cables": [
		"clock.eighth > steps.next",
		"steps.pitch > wave.pitch",
		"wave.saw > filter.in",
		"tide.sine > filter.cutoff 40",
		"filter.low > echo.in",
		"echo.out > out.left"
	]
}
```

- **rows**: the modules from left to right, above and below. A second one of a kind gets a
  number: `wave2`, `wave3`. There is one `out`.
- **set**: knobs from 0 to 1. Only those that differ from how a new module comes.
  `steps.bars` are eight heights, `steps.lamps` a letter for each step (`x` on, `.` off),
  `code.text` a formula, with `\n` between its lines.
- **cables**: `module.output > module.input`, and if you like how strongly it pulls, from
  -100 to 100. Without a number it is what this input usually wants.
- **bpm, key, scale**: optional. They are set when the wall is put up, unless there is
  music in the project already: then the wall follows that.

| Module | Knobs | Inputs | Outputs |
|---|---|---|---|
| `out` | level | left right |  |
| `notes` | from takes glide |  | pitch gate touch hit |
| `clock` | runs |  | bar beat eighth sixteenth |
| `hits` |  |  | p0 p1 p2 p3 p4 p5 p6 p7 all |
| `steps` | length range | next start | pitch gate |
| `rhythm` | hits of turn | next start | hit rest |
| `divide` | every | in start | second fourth every |
| `wave` | tune fine width fat | pitch bend bell width sync | sine saw square |
| `noise` | crackle |  | white soft crackle |
| `drum` | which pitch | hit pitch | out |
| `sample` | which start length | hit pitch start | out |
| `listen` | what direct |  | sound loud hit |
| `filter` | cutoff reso drive | in cutoff reso | low band high |
| `level` | level | in by | out |
| `fold` | fold tilt | in fold | out |
| `times` |  | one two | out |
| `string` | ring bright tune | in pitch | out |
| `mouth` | vowel size | in vowel | out |
| `envelope` | attack decay sustain release | gate hit | out turned |
| `tide` | speed intime | speed again | sine ramp square |
| `finger` |  |  | across up touch |
| `tilt` |  |  | across up shake |
| `dice` | range repeat chance | next in | value smooth coin |
| `scale` | shift | in | out new |
| `chord` | turn open | pitch | one three five seven |
| `slide` | up down | in | out |
| `plus` | times plus | one two | out |
| `above` | line | in line | above below |
| `switch` | ways | next one two three four | out |
| `echo` | time again mix | in time | out echo |
| `room` | size bright mix | in | left right |
| `chorus` | speed depth mix | in | left right |
| `grains` | size crowd pitch scatter | in freeze pitch | left right |
| `mix` | one two three four | one two three four | out |
| `scope` | time | one two |  |
| `code` | k1 k2 k3 | a b c | out out2 out3 |

What runs through a cable is one number for every sample, 44100 in a second. Sounds and slow
waves go from -1 to 1, gates and hills from 0 to 1, and a pitch is counted in octaves from
middle C: 1 is an octave higher. So an envelope on a pitch makes a note fall, and a gate on a
cutoff opens a filter.

**CODE** works such numbers out from a formula. It is gone through once for every sample:

```
fm = sin(6.283 * phase(hz(a) * 3.5))
out = sin(6.283 * (phase(hz(a)) + k1 * fm))
```

| | |
|---|---|
| `a` `b` `c`, `k1` `k2` `k3` | What is plugged in; the knobs, 0 to 1 |
| `out` `out2` `out3` | What comes out |
| any other name | Yours. It keeps its value until the next sample, so `y = y + (a - y) * 0.1` makes a sound duller |
| `t`, `beat`, `noise`, `pi` | Seconds since it was put up, beats of the music, a number by chance from -1 to 1 |
| `+ - * / % ^`, `< > <= >=`, `and or not`, `x ? y : z` | The usual ones |
| `sin cos tanh abs floor sqrt exp2 min max pow mod clamp(x, from, to)` | And these |
| `hz(pitch)`, `phase(f)`, `saw(f)` | How often a note swings in a second; a counter from 0 to 1, `f` times a second; the same from -1 to 1 |

If you know some C: a new kind of module needs an entry in `KINDS` in `core/wall.gd`, which is
all the screen wants, and a `case` in `native/src/wall.c`.

---

## 7. Going further

The rest of the project is ordinary Godot, plus a sound engine in C. Good
places to start reading:

| File | What you can change there |
|---|---|
| `core/song.gd` | The project, and the list of ways to make a sound |
| `core/sounds.gd` | The 136 sounds, the kinds of drum and the kits |
| `core/patch_cables.gd`, `core/moves.gd` | What a cable can connect; the movements of knobs in a pattern |
| `core/wall.gd`, `core/formula.gd` | The modules of the wall, what their sockets are called, and how a formula is read |
| `core/box.gd` | The words home-made controllers can say |
| `core/music/theory.gd` | Scales and chords. Add a scale to `SCALES` and `SCALE_ORDER` and it appears on the SCALE control |
| `core/fam.gd`, `core/rack.gd` | Names and pages of FAM's and the effects' knobs |
| `core/amo/` | David Amo's factory sounds, dice and rhythm makers |
| `core/app.gd` | Keyboard layout (`PIANO_KEYS`), default colors, everything the buttons do |
| `ui/main.gd` | Where every control sits (`arrange()`) |
| `native/src/synth.c`, `voices.c` | How each sound is made |
| `native/src/drums.c`, `drumkinds.c`, `effects.c`, `rack2.c` | The drums, the effects of a sound, the second dozen FX pads |
| `native/src/wall.c` | How each module of the wall works |
| `native/src/engine.c` | The conductor: patterns, song, mixer, tape, export |

To change the sound itself, edit `native/src/` and run `native/build.sh linux`
(or `mac`, `windows`, `android`; see the top of that file for what it needs).
`native/build.sh test` measures the result. The rules in there are the usual
ones for sound code: no waiting, no allocating memory and no printing in
anything that runs per block.

`core/audio/` still holds the original engine, entirely in GDScript. It is a
readable version of the first five ways to make a sound, the drums, four
effects and the tape, and it is what plays when the compiled one can't be
loaded. To hear it, start Sprocket with `-- --old-engine`.

David Amo's files keep his license, the Mozilla Public License 2.0. If you
pass on a changed version of any file in `native/amo/` or `core/amo/`, the
source of that file has to come with it.
