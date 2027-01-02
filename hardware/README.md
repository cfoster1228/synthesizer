# Controllers you build yourself

Sprocket can be played by anything that can send a line of text over Wi-Fi: an
ESP32 with four knobs, a row of bananas, a doorbell. Two sketches to start from:

- **knob_box**: four potentiometers turn the four knobs on the screen, a
  button is PLAY and STOP, a light blinks on the beat.
- **fruit_keys**: one wire each into seven pieces of fruit. They play the seven
  notes of the key and scale chosen in Sprocket, so nothing sounds wrong.

I could only try the sketches on a pretend ESP32 (`test/run.sh` builds one and
plays it into the real app). That checks the program, not the soldering. If a
real knob trembles or a real banana is shy, the numbers to change are `0.008`
in `knob_box.ino` and `1.5` in `fruit_keys.ino`.

## Getting it to run

1. In Sprocket: MENU, Set-up, "Listen for controllers on the Wi-Fi". It shows
   an address such as `192.168.1.50`. The phone and the ESP32 have to be on the
   same Wi-Fi. (Guest networks often keep devices apart.)
2. Copy `secrets.example.h` into the folder of the sketch as `secrets.h` and
   write in the name and password of your Wi-Fi and that address. Git ignores
   the file, so the password stays on your computer.
3. Open the sketch in the Arduino IDE with the "esp32" boards installed, choose
   your board, upload. The wiring is at the top of each sketch.

Use a USB power bank or a computer for power, and put your fingers only on the
3 volt side.

## The words

One line of text in one UDP packet to port 4711 (several lines in one packet
are fine too). Values go from 0 to 1.

| To Sprocket | What it does |
|---|---|
| `hello My box` | says who you are; from then on Sprocket answers |
| `knob 1 0.5` | turns knob 1 to 4 on the screen, whatever they are right now |
| `turn 1 3` | turns it by so many hundredths, or notches; for encoders that click; `-3` for back |
| `key 60 0.8` | presses a key (60 is middle C); `key 60 0` lets it go |
| `step 1 0.8` | the same, counted along the scale: 1 is the home note, 8 the next one up |
| `pad 1 0.9` | hits a drum, 1 to 8 |
| `fx 3 1` | holds an FX pad, 1 to 24; `fx 3 0` lets it go |
| `play`, `stop`, `rec` | the buttons |
| `mode drum` | synth, drum, fam, wall, seq, song, tape, fx or mix |
| `page 2` | the second page above the knobs |
| `pattern 3` | pattern 1 to 16 |
| `wall filter.cutoff 0.5` | turns a knob of a module on the wall, wherever you are in Sprocket |
| `plug wave.saw > filter.in` | plugs in a cable on the wall. A number at the end says how strongly it pulls: `plug tide.sine > wave.bend 10` |
| `unplug filter.in` | pulls it out |

| From Sprocket | When |
|---|---|
| `beat 0` to `beat 15` | on every sixteenth while music plays |
| `playing 0` | when it stops |
| `knob 1 0.500 CUTOFF = 800 Hz` | when a knob means something else or was turned; good for a small display |

From a computer, for a quick try (with the address from Set-up):

```
echo "hello laptop" | nc -u -w1 192.168.1.50 4711
echo "step 5 0.9"   | nc -u -w1 192.168.1.50 4711
```

The socket is closed until you switch it on, and it only knows these words:
they play the instrument, and there are none for files, projects or settings.
But anybody on the same Wi-Fi can send them while it is on.

## Or over a cable

On a computer Sprocket also listens to USB MIDI: keyboards, pads and knob
boxes work without any set-up. The first four knobs you turn become the four
knobs on the screen. An ESP32-S2 or S3 can pretend to be such a device too.
(On Android, Godot has no way to hear MIDI yet, so there it is Wi-Fi.)
