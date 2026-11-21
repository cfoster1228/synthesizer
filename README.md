# Sprocket

A hackable pocket studio built in Godot 4: a synthesizer, a drum machine, a
step sequencer and a four-track tape recorder in one window, with lessons
that teach you to play it and the music theory behind what you're playing.

Everything is plain GDScript. There is nothing to compile and no add-ons.

![layout](docs/layout.png)

## Run it

1. Install [Godot 4](https://godotengine.org/download). Use 4.7: that is the
   version this was run and tested on (4.7.2). The code avoids anything newer
   than 4.4, but older versions have not been tried. The standard download is
   fine; the .NET version is not needed.
2. Open Godot, choose **Import**, and pick this folder's `project.godot`.
3. Press **F5** (the play button, top right).

The first run opens the lesson list. Lesson 1 takes three minutes.

Use headphones or speakers. If the sound crackles, open **FILE** and raise the
audio buffer; see [the manual](docs/MANUAL.md#troubleshooting).

## What's in the box

| | |
|---|---|
| **Five sound engines** | Saw Mill (waves through a filter), Glass (bells), String (plucked), Pipes (organ), Sampler (any recorded sound) |
| **Drum machine** | Eight synthesized drums, 16-step patterns with accents and swing |
| **Step sequencer** | 16 steps of notes or chords per pattern, eight patterns |
| **Scale lock and chords** | Pick a key and scale; wrong notes become impossible and one key can play a whole chord |
| **Four-track tape** | Record, layer, undo a take, loop a section or run straight on |
| **Effects** | Echo, chorus, bit-crusher and filter sweep per sound; reverb on the mix |
| **Lessons** | Twenty interactive lessons from "what is a note" to a finished, exported song |
| **Theory on screen** | The top bar names every note, interval and chord you play |
| **Mods** | Every screen is a small script you can replace; themes and lessons are plain files |
| **Export** | 16-bit stereo WAV |

It plays from a computer keyboard, a mouse, or a touchscreen (several fingers
at once).

## Documents

- [Manual](docs/MANUAL.md): every control, the keyboard shortcuts, the tape workflow
- [Music theory handbook](docs/THEORY.md): the reference that goes with the lessons
- [Modding guide](docs/MODDING.md): write your own screens, themes and lessons
- [Design notes and roadmap](docs/DESIGN.md): why it is built this way and what comes next

## Folder map

```
core/            the instrument itself
  audio/         sound engine: synth, drums, effects, tape
  music/         scales and chords
  app.gd         the hub every other script talks to
ui/              the on-screen device and the lesson player
mods/screens/    every screen the device can show (edit these!)
mods/themes/     colour themes
lessons/         the course, one JSON file per lesson
docs/            manual, theory handbook, modding guide
tests/           automated checks (see docs/DESIGN.md)
```

## Status

Version 0.1. The sound engine, lessons and screens have been run and checked
automatically on Linux in Godot 4.7.2; see [what was and wasn't
tested](docs/DESIGN.md#what-has-been-tested).
