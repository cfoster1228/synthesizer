# Sprocket

A hackable pocket studio for an Android phone or a computer: a synthesizer,
drum machines, sequencers, live effects and a four-track tape recorder in one,
with lessons that teach you to play it and the music theory behind what you're
playing. Made in Godot 4.

![Sprocket on a phone](docs/phone.png)

## Put it on a phone

1. Get `sprocket.apk` onto the phone (it is built by GitHub, see
   [below](#building-the-app)).
2. Tap it. The first time, Android asks whether this app (Files, Chrome,
   Claude...) may install apps: allow it, go back, and press *Install*. If
   Play Protect says it doesn't know the developer, choose *Install anyway*.
3. Open Sprocket and turn the phone sideways.

It needs Android 7 or newer and a 64-bit phone, and was fitted to the Pixel 10
and Pixel 11 Pro. A newer version installs over the old one and keeps your
music.

The app may use the network, for one thing only: home-made controllers on your
own Wi-Fi, and only after you switch them on in Set-up. It talks to nobody else
and has no account, no ads and no tracking.

**A change coming in 2027:** Google is starting to require that apps come from
a developer registered with it, step by step and in the end everywhere
([its explanation](https://support.google.com/android/answer/17065026)).
Sprocket is not registered. Should a phone refuse it for that reason, turn on
*Settings, System, Developer options, Allow apps from unverified developers*.
That is done once per phone and takes a day to come into force
([steps](https://support.google.com/android/answer/17588095)).

## Run it on a computer

1. Install [Godot 4.8](https://godotengine.org/download) (the standard
   download; the .NET version is not needed).
2. Open Godot, choose **Import**, and pick this folder's `project.godot`.
3. Press **F5** (the play button, top right).

The first run opens the lesson list. Lesson 1 takes three minutes.

## What's in the box

| | |
|---|---|
| **SYNTH** | 136 sounds, made thirteen ways: from a grand piano, a harp and an accordion to seven saws for trance, an acid box, a choir, a rave hoover and a jar of bees; a wave you draw with a finger, and anything you record, whole or in slices. Two effects, an arpeggiator and a patch bay for each: run cables from waves, luck, your touch or the kick drum to any knob |
| **The ruler** | A strip to slide on instead of keys: one tone without gaps, vibrato at the upper edge, and numbers instead of note names |
| **DRUM** | 14 kits out of 40 kinds of drum, patterns of up to four bars with accents, rolls, chance and swing, and rhythm makers |
| **FAM** | A second synth voice and a kick, by David Amo: draw notes, loudness, repeats and chance with a finger, plug in patch cables, or roll the dice |
| **WALL** | An instrument you build yourself: 36 kinds of modules in two rows, joined by cables that carry the sound. Sixteen ready-made walls to take apart, and CODE, a module you write as a formula |
| **SEQ** | Four note tracks with chords, accents and slides, a big grid to draw in that knows the chord of every moment, the same as sheet music, and CATCH, which writes down what you play and how you turn the knobs |
| **SONG** | Patterns in a row, with parts that rest, filters that open, fills and builds in between |
| **TAPE** | Four tracks: record, layer, undo a take, loop a section or run straight on. And the old tricks: backwards, half speed, double speed, fades, copies, four tracks bounced onto one |
| **FX** | 24 effects to hold while the music plays (stutter, filter, riser, record stop, freeze...) and five finishers. The tape remembers what you did |
| **MIX** | A fader for every part, panning, width, reverb, and a pump that makes everything breathe with the kick |
| **Scale lock and chords** | Pick a key and scale; wrong notes become impossible and one key can play a whole chord |
| **Styles** | 24 finished little pieces to take apart, from jungle and hardcore over trance, house and acid to techno, electro and future bass, and one pop tune played by two bees |
| **Lessons** | Twenty-nine interactive lessons, from "what is a note" to a finished, exported song |
| **Music theory** | A second course, twenty-seven lessons: reading rhythms and notes, why some notes get along, keys and moods, chords that move, and writing tunes of your own, with a coach who listens. And six kinds of practice rounds for eyes, ears and fingers, with new questions every time |
| **The wall** | A third one, thirteen lessons: from the first cable to a wall that plays by itself, drums from nothing, bells, and echoes that go round in circles |
| **Talk about sound** | A fourth one, thirteen short listening lessons: compare two versions, learn the word for the difference |
| **Know the genres** | A fifth one, fifteen lessons on how songs are put together: maps of whole tracks to play, tap and rebuild, for atmospheric breakcore and six styles around it |
| **Jungle to trance** | A sixth one, twenty-three lessons with your hands on the controls: from the chopped break to the storm lead, then through house, acid and techno, and at the end your own track |
| **Theory on screen** | The strip along the top names every note, interval and chord you play |
| **Mods** | Every screen is a small script you can replace, right on the phone; colors, lessons, sounds, kits and whole pieces of music are plain text files |
| **Home-made controllers** | An ESP32 with four knobs, or wires in a row of bananas, can play it over Wi-Fi. MIDI keyboards work on a computer |
| **Files** | Stereo WAV to share anywhere, every part as its own WAV, the notes as MIDI, and whole projects as one file to pass between phones |

It plays from a touchscreen (many fingers at once), a mouse or a computer
keyboard.

## Documents

- [Manual](docs/MANUAL.md): every control, the tape workflow, shortcuts, troubleshooting
- [Music theory handbook](docs/THEORY.md): the reference that goes with the lessons
- [Words for sound](docs/SOUND_WORDS.md): the vocabulary of *Talk about sound*, and how to give a note
- [Know the genres](docs/GENRES.md): the styles of the two genre courses side by side, their layers, lengths and sources
- [Modding guide](docs/MODDING.md): write your own screens, colors, lessons, sounds, styles and walls
- [Controllers you build yourself](hardware/README.md): sketches for an ESP32 and the words Sprocket understands
- [Design notes and roadmap](docs/DESIGN.md): how it is built, what was tested, what comes next

## Folder map

```
core/            the instrument: song, modes, files
  audio/         the way to the sound engine, and the original engine in GDScript
  amo/           David Amo's sounds, dice and rhythm makers
  music/         scales and chords, notes on paper, the tune coach, practice rounds
ui/              the on-screen device and the lesson player
mods/            the built-in screens and color themes (copy these!)
lessons/         six courses, one file per lesson; songs.json and audio/ are what two of them play
styles/          24 pieces of music as text, for MENU, Styles and the course Jungle to trance
walls/           sixteen walls of modules and cables, as text, for WALLS in WALL
native/          the sound engine in C; native/amo is David Amo's code
addons/          the same engine, compiled
android/         icon, signing key, and the virtual-phone test
hardware/        controllers to build: a knob box and fruit keys for an ESP32
tools/           how the clips in lessons/audio were made, and how sounds and styles were measured
tests/           automatic checks (see docs/DESIGN.md)
```

## Building the app

GitHub builds it: open **Actions**, **Android app**, **Run workflow**. After
about ten minutes the finished `sprocket.apk` is at the bottom of that run's
page, tried out on a virtual phone.

The branch `wall` becomes an app of its own, *Sprocket Wall*, with its own icon and its
own storage. A phone can have both, side by side.

Or on a computer: in Godot, **Project, Export, Android**. Godot needs its
Android export set up once
([how](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html)).

The app is signed with the key in `android/sideload.keystore`, so that updates
install over each other. That key is not secret. It is fine for putting the app
on your own phones; before making this project public or offering the app to
strangers, [make your own](android/README.md).

## Credits and licenses

FAM, the kicks, the rhythm makers and the FX pads come from
[MY-FAM](https://github.com/davidamomusic/my-fam) and
[FM-KICK](https://github.com/davidamomusic/fm-kick) by **David Amo**, used
under the [Mozilla Public License 2.0](core/amo/LICENSE). Everything in
`native/amo/` and `core/amo/`, and the files marked so in `native/src/`, stays
under that license: if you pass on a changed version, its source has to come
along. His code includes fast math by Charles Vestal, under the same license.
Sprocket is not made or endorsed by either of them.

The clefs, notes and rests of the sheet music are a selection from
[Leland](https://github.com/MuseScoreFonts/Leland), the music font of MuseScore,
under the [SIL Open Font License 1.1](ui/notes.license.txt). The selection,
`ui/notes.signs`, has a name of its own because that license asks for one.

Made with [Godot](https://godotengine.org/license), under the MIT license.
