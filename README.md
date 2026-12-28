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
| **SYNTH** | Eight sounds, made five ways: waves through a filter, bells, plucked strings, organ pipes, and anything you record |
| **DRUM** | Eight synthesized drums, 16-step patterns with accents and swing, and rhythm makers |
| **FAM** | A second synth voice and a kick, by David Amo: draw notes, loudness, repeats and chance with a finger, plug in patch cables, or roll the dice |
| **SEQ** | 16 steps of notes or chords per pattern, eight patterns |
| **TAPE** | Four tracks: record, layer, undo a take, loop a section or run straight on |
| **FX** | Twelve effects to hold while the music plays (stutter, filter, crush, echo...) and five finishers. The tape remembers what you did |
| **MIX** | Levels, panning, reverb |
| **Scale lock and chords** | Pick a key and scale; wrong notes become impossible and one key can play a whole chord |
| **Lessons** | Twenty-five interactive lessons, from "what is a note" to a finished, exported song |
| **Talk about sound** | A second course, thirteen short listening lessons: compare two versions, learn the word for the difference |
| **Know the genres** | A third one, fifteen lessons on how songs are put together: maps of whole tracks to play, tap and rebuild, for atmospheric breakcore and six styles around it |
| **Theory on screen** | The strip along the top names every note, interval and chord you play |
| **Mods** | Every screen is a small script you can replace, right on the phone; colors and lessons are plain files |
| **Files** | Stereo WAV to share anywhere, and whole projects as one file to pass between phones |

It plays from a touchscreen (many fingers at once), a mouse or a computer
keyboard.

## Documents

- [Manual](docs/MANUAL.md): every control, the tape workflow, shortcuts, troubleshooting
- [Music theory handbook](docs/THEORY.md): the reference that goes with the lessons
- [Words for sound](docs/SOUND_WORDS.md): the vocabulary of the second course, and how to give a note
- [Know the genres](docs/GENRES.md): the styles of the third course side by side, their layers, lengths and sources
- [Modding guide](docs/MODDING.md): write your own screens, colors and lessons
- [Design notes and roadmap](docs/DESIGN.md): how it is built, what was tested, what comes next

## Folder map

```
core/            the instrument: song, modes, files
  audio/         the way to the sound engine, and the original engine in GDScript
  amo/           David Amo's sounds, dice and rhythm makers
  music/         scales and chords
ui/              the on-screen device and the lesson player
mods/            the built-in screens and color themes (copy these!)
lessons/         three courses, one file per lesson; songs.json and audio/ are what the last two play
native/          the sound engine in C; native/amo is David Amo's code
addons/          the same engine, compiled
android/         icon, signing key, and the virtual-phone test
tools/           how the clips in lessons/audio were made
tests/           automatic checks (see docs/DESIGN.md)
```

## Building the app

GitHub builds it: open **Actions**, **Android app**, **Run workflow**. After
about ten minutes the finished `sprocket.apk` is at the bottom of that run's
page, tried out on a virtual phone.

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

Made with [Godot](https://godotengine.org/license), under the MIT license.
