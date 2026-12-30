extends RefCounted
## Numbers the whole instrument agrees on.
## Change them here and everything else follows.

## Samples per second. Tape recordings are stored at this rate.
const SR := 44100
## Samples rendered per step of the audio loop. Tape positions are always a
## multiple of this, which keeps every block inside one tape chunk.
const BLOCK := 128
## How many synth notes can sound at once.
const VOICES := 8
## Number of drum sounds in a kit.
const DRUMS := 8
## Steps in a pattern (sixteenth notes in one bar of 4/4).
const STEPS := 16
## Pattern slots per project.
const PATTERNS := 16
## Sound slots per project.
const SLOTS := 8
## Tape tracks.
const TRACKS := 4
## Tape is stored in chunks of this many samples (a multiple of BLOCK).
const TAPE_CHUNK := 65536
## Longest tape, in seconds.
const TAPE_SECONDS := 480

const APP_NAME := "Sprocket"
const VERSION := "0.3.1"
