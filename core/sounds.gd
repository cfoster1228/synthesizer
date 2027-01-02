extends RefCounted
## The sound library: ready-made sounds and drum kits to load into a project.
##
## One line is one sound:
##   name, what it is for, engine, its knobs, envelope, motion, effect 1,
##   effect 2, the octave it feels at home in, loudness, and a few words.
## Knobs go from 0 to 1, in the order they have on the screen. An effect is
## [which, four knobs], see core/audio/fx.gd. The loudness evens the sounds
## out against each other; tools/even_out.gd works it out.
##
## Your own sounds go into mods/sounds/ as small files: press SAVE in the
## sound list and look at what comes out.

const GROUPS: PackedStringArray = ["Bass", "Lead", "Pluck", "Pad", "Keys", "Voice", "Noise"]

const OFF := [0, 0.0, 0.0, 0.0, 0.0]

## Sounds of the Draw engine whose wave is made of overtones: how strong each
## one is, in decibels below the strongest. Measured from recordings of the real
## instruments that are in the public domain (Versilian Community Sample
## Library); nothing of the recordings themselves is in here.
const OVERTONES := {
	"Harmonica": [0, -8, -9, -13, -9, -10, -12, -8, -9, -9, -15, -16, -15, -21, -16, -13, -17, -18, -18, -21, -20, -20, -16, -19],
	"Tenor Sax": [0, -3, -8, -6, -9, -16, -18, -14, -22, -27, -30, -24, -27, -26, -27, -30, -30, -31, -29, -33, -38, -38, -35, -36],
	"Cathedral": [0, -1, -3, -1, -9, -7, -16, -8, -19, -25, -31, -20, -36, -39, -40, -24, -42, -39, -46, -44, -52, -58, -61, -36],
	"School Recorder": [0, -25, -10, -39, -30, -42, -37, -48, -45],
}

const LIST := [
	# ------------------------------------------------------------------ bass
	["Round Bass", "Bass", "sawmill", [0.6, 0.0, 0.3, 0.25, 0.45, 0.6, 0.0, 0.2], [0.0, 0.35, 0.4, 0.15], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 1.56, "Goes under anything"],
	["Deep Sub", "Bass", "pipes", [0.0, 1.0, 0.0, 0.0], [0.12, 0.5, 0.9, 0.2], [0.5, 0.0, 0.0, 0.12], OFF, OFF, 2, 0.88, "Felt more than heard: use headphones"],
	["Reese", "Bass", "sawmill", [0.33, 0.8, 0.4, 0.12, 0.08, 0.45, 0.0, 0.35], [0.08, 0.5, 0.95, 0.2], [0.28, 0.0, 0.18, 0.1], [5, 0.2, 0.5, 0.3, 0.5], OFF, 2, 1.34, "Two saws rubbing: jungle's dark bass"],
	["Rolling Bass", "Bass", "sawmill", [0.33, 0.12, 0.36, 0.2, 0.42, 0.5, 0.0, 0.3], [0.0, 0.36, 0.1, 0.1], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 3.09, "Trance: place it between the kicks"],
	["Psy Bass", "Bass", "sawmill", [0.36, 0.0, 0.34, 0.22, 0.52, 0.55, 0.0, 0.25], [0.0, 0.24, 0.0, 0.05], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 2.64, "Short, three to a beat"],
	["Acid Line", "Bass", "acid", [0.3, 0.78, 0.62, 0.45, 0.0, 0.7, 0.35, 0.35], [0.0, 0.5, 0.9, 0.12], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 1.34, "The squelch. Turn Cutoff while it runs"],
	["Acid Square", "Bass", "acid", [0.26, 0.72, 0.6, 0.35, 1.0, 0.75, 0.3, 0.3], [0.0, 0.5, 0.9, 0.1], [0.5, 0.0, 0.0, 0.0], [1, 0.4, 0.35, 0.5, 0.2], OFF, 2, 1.04, "Hollow and rubbery"],
	["Acid Scream", "Lead", "acid", [0.42, 0.9, 0.7, 0.5, 0.0, 0.9, 0.4, 0.8], [0.0, 0.5, 0.9, 0.12], [0.5, 0.0, 0.0, 0.0], [6, 0.45, 0.62, 0.35, 0.65], [1, 0.4, 0.3, 0.6, 0.18], 3, 0.60, "Through a fuzz pedal"],
	["Organ Bass", "Bass", "pipes", [0.25, 1.0, 0.5, 0.12], [0.0, 0.42, 0.0, 0.1], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 3.24, "House music's bouncy bottom"],
	["Rubber Bass", "Bass", "glass", [0.0, 0.42, 0.28, 0.0], [0.0, 0.42, 0.25, 0.12], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 2.87, "Two sine waves, all bounce"],
	["Donk", "Bass", "glass", [0.0, 0.8, 0.1, 0.0], [0.0, 0.33, 0.0, 0.1], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 3, 3.47, "Hollow knock between the kicks"],
	["Garage Bass", "Bass", "sawmill", [0.62, 0.0, 0.34, 0.3, 0.4, 0.55, 0.0, 0.25], [0.0, 0.4, 0.55, 0.14], [0.5, 0.0, 0.0, 0.16], OFF, OFF, 2, 1.14, "Slides about, speaks in short words"],
	["Wobble", "Bass", "sawmill", [0.4, 0.5, 0.4, 0.4, 0.0, 0.6, 0.0, 0.45], [0.02, 0.5, 1.0, 0.15], [0.68, 0.0, 0.75, 0.0], OFF, OFF, 2, 1.28, "The filter goes round and round"],
	["Filter Bass", "Bass", "draw", [0.15, 0.42, 0.45, 0.45, 0.35, 0.4, 0.0, 0.35], [0.0, 0.4, 0.45, 0.12], [0.5, 0.0, 0.0, 0.08], OFF, OFF, 2, 2.08, "French and funky"],
	["Robot Bass", "Bass", "sawmill", [0.66, 0.05, 0.38, 0.5, 0.5, 0.35, 0.0, 0.3], [0.0, 0.3, 0.3, 0.08], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 1.84, "Electro: stiff and proud"],
	["Rumble", "Bass", "sawmill", [0.1, 0.3, 0.2, 0.1, 0.0, 0.7, 0.25, 0.5], [0.25, 0.5, 0.9, 0.4], [0.4, 0.0, 0.2, 0.0], [1, 0.2, 0.55, 0.25, 0.5], OFF, 1, 3.44, "A train under the floor"],
	["Growl", "Bass", "swarm", [0.5, 0.0, 0.35, 0.3, 0.3, 0.6, 0.35, 0.6], [0.03, 0.5, 0.95, 0.15], [0.6, 0.0, 0.4, 0.1], OFF, OFF, 2, 1.82, "Many reeds, one bad mood"],
	["Solid Bass", "Bass", "duo", [0.0102, 0.5, 0.42, 0.3, 0.3334, 0.6667, 0.2, 0.4], [0.0, 0.4, 0.55, 0.08], [0.5, 0.0, 0.0, 0.08], OFF, OFF, 3, 2.24, "A saw on top of a square, one note at a time"],
	["Bumblebee", "Bass", "buzz", [0.25, 0.0, 0.18, 0.0, 0.55, 0.55, 0.3, 0.2], [0.0, 0.3, 1.0, 0.0], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 1.64, "Round and furry. Slide on the RULER"],
	["Long Boom", "Bass", "glass", [0.15, 0.26, 0.18, 0.0], [0.0, 0.82, 0.0, 0.25], [0.5, 0.0, 0.0, 0.0], [6, 0.75, 0.3, 0.6, 0.5], OFF, 1, 1.46, "A drum machine kick that never learned to stop"],
	["Bass Guitar", "Bass", "string", [0.2, 0.7, 0.3, 0.0], [0.0, 0.5, 1.0, 0.12], [0.5, 0.0, 0.0, 0.0], [4, 0.0, 0.0, 0.17, 0.9], OFF, 2, 5.06, "Four strings, two fingers"],
	["Double Bass", "Bass", "string", [0.05, 0.62, 0.05, 0.0], [0.0, 0.5, 1.0, 0.2], [0.5, 0.0, 0.0, 0.0], [4, 0.0, 0.0, 0.12, 1.0], OFF, 2, 3.44, "Plucked, standing up"],
	["Slap Bass", "Bass", "glass", [0.15, 0.62, 0.22, 0.0], [0.0, 0.62, 0.25, 0.08], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 2.02, "Thumb on the string, 1985"],
	["Undertow", "Bass", "sawmill", [0.33, 0.7, 0.36, 0.2, 0.05, 0.5, 0.0, 0.3], [0.03, 0.5, 0.95, 0.16], [0.28, 0.0, 0.0, 0.08], [5, 0.2, 0.4, 0.3, 0.4], OFF, 2, 1.35, "Sinks and rises with the tide, every four bars"],
	["Chatter Bass", "Bass", "choir", [0.5, 0.3, 0.0, 0.2], [0.0, 0.5, 1.0, 0.1], [0.61, 0.0, 0.0, 0.1], [6, 0.25, 0.6, 0.35, 0.7], OFF, 2, 1.27, "Talks with its mouth full"],
	# ------------------------------------------------------------------ lead
	["Singing Lead", "Lead", "sawmill", [0.33, 0.45, 0.62, 0.3, 0.25, 0.0, 0.0, 0.15], [0.03, 0.4, 0.75, 0.3], [0.6, 0.3, 0.0, 0.25], [1, 0.55, 0.4, 0.5, 0.3], OFF, 5, 0.87, "Slides from note to note"],
	["Storm Lead", "Lead", "duo", [0.8878, 0.49, 0.723, 0.505, 0.3334, 0.6667, 0.744, 0.0], [0.0, 0.95, 0.3, 0.02], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 2, 1.53, "Play it low: a growling saw, a square high above it, dirt"],
	["Power Fifth", "Lead", "duo", [0.3980, 0.45, 0.72, 0.55, 0.3334, 0.3334, 0.15, 0.2], [0.0, 0.5, 0.8, 0.15], [0.5, 0.0, 0.0, 0.08], [1, 0.4, 0.3, 0.6, 0.2], OFF, 4, 1.91, "One finger plays two notes, a fifth apart"],
	["Razor Saws", "Lead", "storm", [0.42, 0.72, 0.9, 0.08, 0.12, 0.0, 0.45, 0.3], [0.0, 0.45, 0.75, 0.22], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.3, 0.7, 0.24], OFF, 5, 1.27, "Seven thin saws and an echo"],
	["Super Saw", "Lead", "storm", [0.5, 0.85, 0.85, 0.05, 0.1, 0.25, 0.2, 0.15], [0.05, 0.5, 0.85, 0.35], [0.5, 0.0, 0.0, 0.0], [2, 0.25, 0.4, 0.5, 0.35], [1, 0.55, 0.35, 0.6, 0.22], 4, 0.61, "The wall of sound"],
	["Anthem", "Lead", "storm", [0.62, 0.9, 0.95, 0.05, 0.05, 0.4, 0.1, 0.25], [0.02, 0.5, 0.9, 0.4], [0.5, 0.06, 0.0, 0.08], [1, 0.55, 0.42, 0.6, 0.28], OFF, 4, 0.94, "Hands in the air"],
	["Festival Lead", "Lead", "storm", [0.3, 0.5, 0.72, 0.2, 0.35, 0.5, 0.0, 0.55], [0.0, 0.42, 0.5, 0.15], [0.5, 0.0, 0.0, 0.1], [2, 0.2, 0.3, 0.5, 0.25], OFF, 4, 2.18, "One bold line for a big room"],
	["Hoover", "Lead", "swarm", [0.62, 0.55, 0.75, 0.15, 0.45, 0.45, 0.7, 0.35], [0.02, 0.5, 0.95, 0.25], [0.55, 0.12, 0.0, 0.18], OFF, OFF, 4, 0.89, "Rave's vacuum cleaner"],
	["Screech", "Lead", "storm", [0.25, 0.4, 0.8, 0.45, 0.5, 0.2, 0.0, 0.9], [0.0, 0.45, 0.8, 0.12], [0.62, 0.2, 0.0, 0.2], [6, 0.5, 0.55, 0.5, 0.75], OFF, 5, 0.56, "Hardstyle's angry bird"],
	["Square Lead", "Lead", "sawmill", [0.66, 0.1, 0.7, 0.15, 0.2, 0.0, 0.0, 0.1], [0.0, 0.4, 0.7, 0.15], [0.6, 0.15, 0.0, 0.1], [1, 0.4, 0.3, 0.6, 0.2], OFF, 5, 0.54, "Hollow and clear"],
	["Arcade", "Lead", "sawmill", [1.0, 0.0, 0.9, 0.0, 0.0, 0.0, 0.0, 0.0], [0.0, 0.3, 0.6, 0.06], [0.7, 0.12, 0.0, 0.0], OFF, OFF, 5, 1.34, "Insert coin"],
	["Whistle", "Lead", "pipes", [0.0, 1.0, 0.0, 0.05], [0.12, 0.4, 0.9, 0.2], [0.63, 0.28, 0.12, 0.25], [1, 0.55, 0.4, 0.5, 0.25], OFF, 5, 0.69, "Someone walking home at night"],
	["Talker", "Lead", "sawmill", [0.4, 0.4, 0.8, 0.0, 0.1, 0.2, 0.0, 0.3], [0.02, 0.4, 0.9, 0.2], [0.5, 0.05, 0.0, 0.2], [9, 0.4, 0.8, 0.45, 0.9], [1, 0.4, 0.3, 0.6, 0.2], 4, 0.45, "Says wow, over and over"],
	["Glider", "Lead", "sawmill", [0.05, 0.0, 0.7, 0.0, 0.0, 0.0, 0.0, 0.0], [0.1, 0.4, 0.9, 0.3], [0.6, 0.2, 0.0, 0.55], [1, 0.75, 0.45, 0.4, 0.3], OFF, 5, 0.89, "Never lets go of the last note"],
	["Rave Lead", "Lead", "swarm", [0.4, 0.1, 0.85, 0.2, 0.2, 0.2, 0.4, 0.3], [0.0, 0.45, 0.7, 0.12], [0.5, 0.0, 0.0, 0.0], [1, 0.4, 0.3, 0.6, 0.22], OFF, 5, 0.87, "Bright, cheap and very happy"],
	["Cello Line", "Lead", "storm", [0.12, 0.3, 0.55, 0.1, 0.05, 0.3, 0.0, 0.2], [0.35, 0.5, 0.95, 0.35], [0.6, 0.22, 0.0, 0.2], [2, 0.2, 0.35, 0.5, 0.4], OFF, 3, 1.02, "Slow and serious"],
	["Honeybee", "Lead", "buzz", [0.45, 0.0, 0.62, 0.0, 0.0, 0.8, 0.15, 0.25], [0.0, 0.3, 1.0, 0.0], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.08, "One thin reed. Tap RULER and slide"],
	["Hornet", "Lead", "buzz", [0.72, 0.0, 0.45, 0.0, 0.0, 0.95, 0.62, 0.2], [0.0, 0.3, 1.0, 0.0], [0.83, 0.25, 0.0, 0.0], OFF, OFF, 4, 2.76, "Thin, loud and in a bad mood"],
	["Mosquito", "Lead", "buzz", [0.95, 0.35, 0.85, 0.0, 0.0, 1.0, 0.0, 0.0], [0.15, 0.3, 1.0, 0.1], [0.78, 0.45, 0.0, 0.12], OFF, OFF, 5, 1.09, "It is three in the morning"],
	["Theremin", "Lead", "pipes", [0.0, 1.0, 0.06, 0.0], [0.45, 0.5, 1.0, 0.35], [0.8, 0.42, 0.0, 0.35], [1, 0.55, 0.35, 0.5, 0.2], OFF, 4, 0.64, "Played without touching it. Or on the RULER"],
	["Old Synth", "Lead", "duo", [0.256, 0.5, 0.64, 0.22, 0.3334, 0.3334, 0.15, 0.2], [0.02, 0.5, 0.7, 0.28], [0.55, 0.0, 0.0, 0.06], [1, 0.45, 0.3, 0.5, 0.2], OFF, 4, 1.77, "No two notes quite in tune, as in the seventies"],
	["Harmonica", "Lead", "draw", [0.0, 0.95, 0.2, 0.3, 0.0, 0.0, 0.18, 0.02], [0.5, 0.6, 0.8, 0.2], [0.78, 0.16, 0.0, 0.0], OFF, OFF, 4, 0.83, "A train goes by, far away"],
	["Tenor Sax", "Lead", "draw", [0.0, 0.66, 0.28, 0.3, 0.0, 0.0, 0.12, 0.04], [0.18, 0.45, 0.87, 0.2], [0.78, 0.2, 0.0, 0.08], OFF, OFF, 3, 1.14, "Late, and the street is wet"],
	["School Recorder", "Lead", "draw", [0.0, 0.56, 0.3, 0.04, 0.0, 0.0, 0.2, 0.1], [0.38, 0.7, 0.93, 0.12], [0.8, 0.06, 0.0, 0.0], OFF, OFF, 5, 0.58, "Every parent knows it"],
	["Brass Fanfare", "Lead", "storm", [0.22, 0.45, 0.42, 0.08, 0.55, 0.0, 0.1, 0.1], [0.4, 0.5, 0.75, 0.2], [0.78, 0.06, 0.0, 0.0], [2, 0.3, 0.3, 0.4, 0.35], OFF, 3, 0.90, "Hair spray and shoulder pads, 1984"],
	["Tin Trumpet", "Lead", "buzz", [0.82, 0.0, 0.42, 0.0, 0.0, 0.72, 0.15, 0.0], [0.3, 0.4, 0.85, 0.1], [0.8, 0.25, 0.0, 0.0], OFF, OFF, 4, 2.06, "Found inside a party cracker"],
	["Extra Life", "Lead", "buzz", [0.5, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0], [0.0, 0.45, 0.35, 0.08], [0.85, 0.2, 0.0, 0.0], [1, 0.35, 0.35, 0.7, 0.25], OFF, 5, 2.79, "One more try"],
	["Bagpipe", "Lead", "buzz", [0.85, 0.3, 0.3, 0.0, 0.0, 0.85, 0.25, 0.0], [0.1, 0.3, 1.0, 0.05], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.59, "Neither loud nor soft. Only on"],
	# ----------------------------------------------------------------- pluck
	["Nylon", "Pluck", "string", [0.6, 0.55, 0.5, 0.0], [0.0, 0.5, 1.0, 0.35], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 2.08, "A plucked string"],
	["Trance Pluck", "Pluck", "storm", [0.4, 0.7, 0.45, 0.15, 0.6, 0.15, 0.15, 0.1], [0.0, 0.4, 0.0, 0.2], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.5, 0.6, 0.35], OFF, 5, 2.31, "Falls like water, with an echo"],
	["Music Box Saw", "Pluck", "duo", [0.6429, 0.4, 0.62, 0.12, 0.0, 0.3334, 0.2, 0.4], [0.0, 0.46, 0.0, 0.25], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.4, 0.6, 0.28], OFF, 4, 3.83, "A soft wave with a bright one far above"],
	["Glass Pluck", "Pluck", "glass", [0.5, 0.35, 0.2, 0.2], [0.0, 0.45, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.45, 0.6, 0.3], OFF, 5, 2.20, "Small and shiny"],
	["Harp", "Pluck", "string", [0.45, 0.75, 0.35, 0.35], [0.0, 0.5, 1.0, 0.5], [0.5, 0.0, 0.0, 0.0], [2, 0.2, 0.3, 0.5, 0.3], OFF, 4, 1.87, "Two soft strings at once"],
	["Muted Guitar", "Pluck", "string", [0.2, 0.15, 0.85, 0.0], [0.0, 0.3, 1.0, 0.1], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 3, 2.91, "The palm rests on the strings"],
	["Steel", "Pluck", "string", [0.95, 0.6, 0.95, 0.3], [0.0, 0.5, 1.0, 0.3], [0.5, 0.0, 0.0, 0.0], [5, 0.25, 0.4, 0.4, 0.4], OFF, 3, 1.24, "Bright wire"],
	["Dub Stab", "Pluck", "storm", [0.3, 0.5, 0.36, 0.3, 0.35, 0.2, 0.1, 0.2], [0.0, 0.4, 0.0, 0.25], [0.35, 0.0, 0.2, 0.0], [5, 0.15, 0.6, 0.4, 0.6], [1, 0.62, 0.72, 0.35, 0.5], 4, 1.85, "Play a minor chord and listen to it sink"],
	["Chord Stab", "Pluck", "storm", [0.35, 0.6, 0.65, 0.15, 0.4, 0.2, 0.2, 0.3], [0.0, 0.38, 0.0, 0.12], [0.5, 0.0, 0.0, 0.0], [1, 0.4, 0.3, 0.5, 0.2], OFF, 4, 2.40, "House and techno: short chords"],
	["Marimba", "Pluck", "glass", [0.45, 0.3, 0.12, 0.0], [0.0, 0.48, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 2.98, "Wooden bars"],
	["Kalimba", "Pluck", "glass", [0.75, 0.22, 0.16, 0.1], [0.0, 0.58, 0.0, 0.4], [0.5, 0.0, 0.0, 0.0], [1, 0.75, 0.3, 0.5, 0.18], OFF, 5, 1.67, "Thumbs on metal tongues"],
	["Sequencer", "Pluck", "sawmill", [0.33, 0.1, 0.4, 0.45, 0.55, 0.2, 0.0, 0.1], [0.0, 0.32, 0.0, 0.12], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.4, 0.5, 0.28], OFF, 3, 2.43, "The sound of machines keeping time"],
	["Harpsichord", "Pluck", "sawmill", [0.23, 0.01, 0.78, 0.42, 0.08, 0.03, 0.15, 0.09], [0.0, 0.84, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 0.96, "Feathers plucking strings, since about 1500"],
	["Concert Harp", "Pluck", "sawmill", [0.45, 0.06, 0.36, 0.12, 0.27, 0.01, 0.1, 0.33], [0.05, 0.89, 0.0, 0.55], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 0.97, "Forty-seven strings and seven pedals"],
	["Silk Zither", "Pluck", "duo", [0.5, 0.43, 0.34, 0.49, 0.14, 0.16, 0.43, 0.8], [0.0, 0.73, 0.0, 0.35], [0.78, 0.1, 0.0, 0.0], OFF, OFF, 4, 2.80, "Sixteen strings across your knees"],
	["Porch Guitar", "Pluck", "duo", [0.5, 0.355, 0.28, 0.585, 0.455, 0.24, 0.2, 0.375], [0.0, 0.735, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 3, 3.27, "Three strings and a stick"],
	["Banjo", "Pluck", "string", [0.6, 0.35, 0.5, 0.0], [0.0, 0.5, 1.0, 0.1], [0.5, 0.0, 0.0, 0.0], [4, 0.0, 0.0, 0.5, 0.85], OFF, 4, 3.34, "Faster, please"],
	["Pizzicato", "Pluck", "storm", [0.3, 0.6, 0.5, 0.05, 0.35, 0.0, 0.1, 0.0], [0.0, 0.55, 0.0, 0.2], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 2.32, "The violins tiptoe"],
	["Funky Clav", "Pluck", "string", [0.75, 0.32, 0.6, 0.0], [0.0, 0.5, 1.0, 0.02], [0.5, 0.0, 0.0, 0.0], [4, 0.7, 0.35, 0.5, 0.9], [5, 0.45, 0.5, 0.4, 0.4], 3, 3.55, "Keep your left hand busy"],
	["Xylophone", "Pluck", "glass", [0.695, 0.873, 0.071, 0.44], [0.0, 0.67, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 5, 1.33, "Bones in a hurry"],
	["Folk Guitar", "Pluck", "string", [0.7, 0.62, 0.4, 0.14], [0.0, 0.5, 1.0, 0.35], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.89, "Soft where you touch it softly, and no two plucks alike"],
	["Glass Rain", "Pluck", "glass", [0.5, 0.34, 0.25, 0.15], [0.0, 0.6, 0.0, 0.5], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.5, 0.6, 0.35], OFF, 5, 1.36, "Every drop hits another glass"],
	["Disco Tom", "Pluck", "pipes", [0.0, 1.0, 0.08, 0.0], [0.0, 0.46, 0.0, 0.25], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.25, 0.6, 0.15], OFF, 3, 2.56, "Every key is a drum that falls"],
	# ------------------------------------------------------------------- pad
	["Soft Pad", "Pad", "sawmill", [0.36, 0.6, 0.45, 0.1, 0.15, 0.2, 0.05, 0.0], [0.6, 0.6, 0.8, 0.65], [0.25, 0.0, 0.25, 0.0], [2, 0.2, 0.6, 0.5, 0.6], OFF, 4, 0.93, "Warm and slow"],
	["Trance Pad", "Pad", "storm", [0.55, 0.9, 0.62, 0.05, 0.0, 0.25, 0.25, 0.0], [0.62, 0.6, 0.95, 0.65], [0.2, 0.0, 0.12, 0.0], [2, 0.2, 0.5, 0.5, 0.5], [1, 0.75, 0.45, 0.5, 0.22], 4, 1.15, "Wide as the sky"],
	["Warm Strings", "Pad", "storm", [0.3, 0.75, 0.5, 0.05, 0.05, 0.2, 0.1, 0.0], [0.55, 0.5, 0.95, 0.55], [0.55, 0.08, 0.05, 0.0], [2, 0.3, 0.5, 0.5, 0.5], OFF, 4, 1.32, "An old string machine"],
	["Choir Aah", "Pad", "choir", [0.0, 0.5, 0.15, 0.6], [0.5, 0.5, 1.0, 0.55], [0.55, 0.08, 0.0, 0.0], [2, 0.2, 0.4, 0.5, 0.4], OFF, 4, 1.13, "Nobody has to breathe"],
	["Choir Ooh", "Pad", "choir", [0.95, 0.45, 0.12, 0.6], [0.55, 0.5, 1.0, 0.6], [0.5, 0.06, 0.0, 0.0], [2, 0.2, 0.4, 0.5, 0.4], OFF, 4, 0.72, "The same people, lips together"],
	["Gated Pad", "Pad", "storm", [0.5, 0.85, 0.7, 0.05, 0.0, 0.3, 0.2, 0.1], [0.2, 0.5, 0.95, 0.4], [0.3, 0.0, 0.1, 0.0], [7, 0.3, 1.0, 0.45, 0.25], [1, 0.42, 0.4, 0.6, 0.28], 4, 1.32, "Hold a chord, the rhythm comes by itself"],
	["Glass Pad", "Pad", "glass", [0.35, 0.25, 0.97, 0.5], [0.6, 0.5, 0.9, 0.7], [0.3, 0.05, 0.3, 0.0], [2, 0.2, 0.6, 0.5, 0.6], OFF, 4, 0.73, "Frost on a window"],
	["Night Air", "Pad", "choir", [0.6, 0.6, 0.75, 0.9], [0.68, 0.5, 1.0, 0.72], [0.2, 0.05, 0.3, 0.0], [5, 0.12, 0.7, 0.5, 0.7], [1, 0.75, 0.5, 0.4, 0.3], 4, 3.57, "Breath, mostly"],
	["Deep Space", "Pad", "swarm", [0.2, 0.0, 0.42, 0.1, 0.3, 0.4, 0.8, 0.0], [0.7, 0.6, 0.95, 0.75], [0.18, 0.04, 0.2, 0.0], [5, 0.1, 0.8, 0.5, 0.8], [1, 0.75, 0.55, 0.4, 0.3], 3, 0.90, "Detroit looking at the stars"],
	["Dark Drone", "Pad", "draw", [0.5, 0.35, 0.2, 0.0, 0.7, 0.5, 0.1, 0.3], [0.6, 0.5, 1.0, 0.6], [0.15, 0.03, 0.3, 0.0], [5, 0.08, 0.7, 0.6, 0.7], OFF, 2, 0.71, "Hold one low note. That is the song"],
	["Wine Glasses", "Pad", "glass", [0.037, 0.071, 0.98, 0.99], [0.57, 0.5, 0.8, 0.6], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 5, 0.77, "A wet finger on the rim"],
	["Warped Tape", "Pad", "storm", [0.35, 0.7, 0.45, 0.0, 0.0, 0.15, 0.15, 0.1], [0.45, 0.5, 0.9, 0.5], [0.42, 0.35, 0.1, 0.0], [2, 0.25, 0.5, 0.5, 0.5], [3, 0.8, 0.85, 0.1, 0.3], 4, 1.19, "It lay in the car all summer"],
	["Tidal Pad", "Pad", "storm", [0.5, 0.85, 0.44, 0.1, 0.0, 0.25, 0.2, 0.0], [0.58, 0.6, 0.95, 0.65], [0.25, 0.0, 0.0, 0.0], [2, 0.2, 0.5, 0.5, 0.5], [1, 0.75, 0.4, 0.5, 0.2], 4, 1.15, "Comes in and goes out, once in four bars"],
	["Breathing Pad", "Pad", "storm", [0.42, 0.8, 0.7, 0.05, 0.0, 0.2, 0.25, 0.0], [0.45, 0.6, 0.95, 0.5], [0.25, 0.0, 0.0, 0.0], [2, 0.2, 0.5, 0.5, 0.4], OFF, 4, 1.25, "Steps aside for every kick"],
	# ------------------------------------------------------------------ keys
	["Warm Keys", "Keys", "sawmill", [0.22, 0.15, 0.55, 0.12, 0.3, 0.0, 0.0, 0.0], [0.02, 0.5, 0.55, 0.35], [0.5, 0.0, 0.0, 0.0], [2, 0.3, 0.4, 0.4, 0.4], OFF, 4, 2.13, "Good for finding out"],
	["Glass Bell", "Keys", "glass", [0.65, 0.55, 0.5, 0.4], [0.0, 0.75, 0.0, 0.6], [0.5, 0.0, 0.0, 0.0], [1, 0.55, 0.35, 0.6, 0.25], OFF, 5, 0.95, "Rings for a long time"],
	["Chapel", "Keys", "pipes", [0.5, 1.0, 0.6, 0.3], [0.05, 0.3, 1.0, 0.3], [0.62, 0.15, 0.2, 0.0], OFF, OFF, 4, 0.72, "A small pipe organ"],
	["House Organ", "Keys", "pipes", [0.6, 0.9, 0.1, 0.65], [0.0, 0.42, 0.25, 0.08], [0.6, 0.0, 0.0, 0.0], [2, 0.5, 0.35, 0.3, 0.35], OFF, 4, 2.01, "Chicago, every weekend"],
	["Rave Piano", "Keys", "glass", [0.0, 0.62, 0.42, 0.3], [0.0, 0.62, 0.1, 0.22], [0.5, 0.0, 0.0, 0.0], [2, 0.25, 0.3, 0.4, 0.35], OFF, 4, 0.82, "Hit it hard, in chords"],
	["Tine Piano", "Keys", "glass", [0.95, 0.12, 0.25, 0.05], [0.0, 0.66, 0.2, 0.3], [0.55, 0.0, 0.25, 0.0], [2, 0.3, 0.35, 0.4, 0.4], OFF, 4, 0.62, "An electric piano late at night"],
	["Music Box", "Keys", "glass", [0.8, 0.3, 0.18, 0.15], [0.0, 0.6, 0.0, 0.5], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 6, 1.34, "Wind it up"],
	["Fairground", "Keys", "draw", [0.35, 0.75, 0.0, 0.0, 0.2, 0.0, 0.0, 0.0], [0.03, 0.4, 0.9, 0.12], [0.62, 0.18, 0.1, 0.0], [2, 0.5, 0.5, 0.4, 0.5], OFF, 4, 0.92, "Slightly out of tune on purpose"],
	["Grand Piano", "Keys", "storm", [0.1, 0.35, 0.52, 0.3, 0.11, 0.02, 0.05, 0.5], [0.08, 0.9, 0.0, 0.32], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.23, "The big one, with the lid open"],
	["Cathedral", "Keys", "draw", [0.12, 1.0, 0.0, 0.0, 0.0, 0.3, 0.03, 0.0], [0.48, 0.5, 1.0, 0.55], [0.5, 0.0, 0.0, 0.0], [1, 0.72, 0.35, 0.35, 0.2], OFF, 3, 1.60, "Two thousand pipes and a very tall ceiling"],
	["Upright Piano", "Keys", "storm", [0.98, 0.014, 0.466, 0.366, 0.166, 0.01, 0.163, 0.895], [0.1, 0.77, 0.0, 0.3], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.89, "It stood in the school hall"],
	["Eighties Piano", "Keys", "glass", [0.692, 0.485, 0.918, 0.032], [0.0, 0.94, 0.0, 0.32], [0.5, 0.0, 0.0, 0.0], [2, 0.28, 0.4, 0.4, 0.45], OFF, 4, 0.64, "The slow song at the end of the dance"],
	["Accordion", "Keys", "buzz", [0.42, 0.85, 0.25, 0.0, 0.25, 0.78, 0.05, 0.0], [0.35, 0.4, 0.95, 0.15], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.05, "Three reeds for every key, not quite in tune"],
	["Toy Keyboard", "Keys", "buzz", [0.25, 0.0, 0.8, 0.3, 0.0, 0.7, 0.1, 0.25], [0.0, 0.6, 0.55, 0.12], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.12, "Flea market, batteries included"],
	["Flat Battery", "Keys", "buzz", [0.35, 0.0, 0.7, 1.0, 0.0, 0.7, 0.35, 0.3], [0.0, 0.6, 0.9, 0.15], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 4, 1.41, "Somebody left it on overnight"],
	["Rock Organ", "Keys", "pipes", [0.7, 1.0, 0.6, 0.7], [0.0, 0.3, 1.0, 0.06], [0.9, 0.1, 0.1, 0.0], [6, 0.35, 0.6, 0.2, 0.6], [2, 0.85, 0.35, 0.2, 0.5], 3, 0.88, "Turned up until it growls"],
	["Vibraphone", "Keys", "glass", [0.412, 0.097, 0.4, 0.028], [0.1, 0.9, 0.0, 0.45], [0.5, 0.0, 0.0, 0.0], [7, 0.02, 0.45, 0.9, 0.95], OFF, 4, 1.00, "Little motors turning under the bars"],
	["Tower Bells", "Keys", "glass", [0.25, 0.5, 0.94, 0.08], [0.0, 0.93, 0.0, 0.85], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 3, 0.84, "Noon in a small town"],
	["Touch Piano", "Keys", "glass", [0.15, 0.2, 0.5, 0.06], [0.0, 0.74, 0.1, 0.3], [0.5, 0.0, 0.0, 0.0], [2, 0.25, 0.35, 0.4, 0.35], OFF, 4, 1.06, "Purrs when you are gentle and barks when you are not"],
	# ----------------------------------------------------------------- voice
	["Aah", "Voice", "sampler", [0.0, 1.0, 0.5, 1.0], [0.05, 0.3, 1.0, 0.3], [0.55, 0.1, 0.0, 0.0], OFF, OFF, 4, 1.19, "One sung note, spread over the keys"],
	["Diva Stab", "Voice", "choir", [0.25, 0.62, 0.1, 0.3], [0.0, 0.42, 0.1, 0.15], [0.6, 0.15, 0.0, 0.0], [1, 0.42, 0.4, 0.6, 0.3], OFF, 4, 4.00, "Half a word, over and over"],
	["Ghost Choir", "Voice", "choir", [0.5, 0.3, 0.35, 1.0], [0.6, 0.5, 1.0, 0.7], [0.4, 0.1, 0.5, 0.1], [1, 0.75, 0.6, 0.4, 0.4], OFF, 3, 1.86, "The vowels keep changing"],
	["Robot Voice", "Voice", "choir", [0.4, 0.5, 0.0, 0.0], [0.02, 0.4, 1.0, 0.1], [0.62, 0.0, 0.7, 0.0], [8, 0.35, 0.0, 0.7, 0.35], OFF, 3, 2.02, "Hello. I am a. Synthesizer"],
	["Break Chopper", "Voice", "chopper", [0.5, 0.5, 1.0, 0.0], [0.0, 0.5, 1.0, 0.1], [0.5, 0.0, 0.0, 0.0], OFF, OFF, 3, 1.45, "A drum break cut into slices, one on each key"],
	["Broken Break", "Voice", "chopper", [0.75, 0.42, 0.6, 0.35], [0.0, 0.5, 1.0, 0.1], [0.5, 0.0, 0.0, 0.0], [3, 0.7, 0.55, 0.2, 0.6], OFF, 3, 1.57, "Smaller slices, some of them backwards"],
	["Monks", "Voice", "choir", [0.82, 0.18, 0.12, 0.55], [0.5, 0.5, 0.95, 0.5], [0.5, 0.0, 0.0, 0.0], [1, 0.75, 0.4, 0.3, 0.22], OFF, 2, 1.64, "A stone room at five in the morning"],
	["Kazoo", "Voice", "buzz", [0.6, 0.0, 0.55, 0.0, 0.0, 0.85, 0.55, 0.0], [0.25, 0.3, 0.95, 0.08], [0.82, 0.2, 0.0, 0.05], [9, 0.2, 0.25, 0.7, 0.35], OFF, 4, 2.11, "Hum into it"],
	["Alien Visitor", "Voice", "choir", [0.5, 0.75, 0.1, 0.2], [0.3, 0.5, 0.9, 0.35], [0.6, 0.3, 0.5, 0.3], [8, 0.35, 0.3, 0.6, 0.55], [1, 0.55, 0.45, 0.5, 0.3], 4, 1.94, "Take me to your mixer"],
	["Hollow Log", "Voice", "buzz", [0.116, 0.013, 0.388, 0.05, 0.247, 0.562, 0.161, 0.5], [0.33, 0.57, 0.5, 0.3], [0.62, 0.0, 0.45, 0.0], OFF, OFF, 2, 1.90, "A long tube and a lot of breath"],
	["Nonsense Singer", "Voice", "choir", [0.5, 0.52, 0.12, 0.45], [0.05, 0.5, 1.0, 0.25], [0.56, 0.08, 0.0, 0.05], [2, 0.2, 0.4, 0.5, 0.35], OFF, 4, 1.77, "A new vowel for every note"],
	["Gibberish", "Voice", "choir", [0.5, 0.6, 0.04, 0.05], [0.0, 0.5, 1.0, 0.06], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.25, 0.6, 0.15], OFF, 4, 1.38, "Talks very fast and says nothing"],
	# ----------------------------------------------------------------- noise
	["Rave Stab", "Noise", "swarm", [0.55, 0.2, 0.8, 0.1, 0.2, 0.5, 0.6, 0.6], [0.0, 0.4, 0.0, 0.15], [0.5, 0.0, 0.0, 0.0], [1, 0.4, 0.3, 0.5, 0.2], OFF, 3, 3.16, "One finger, a whole warehouse"],
	["Siren", "Noise", "sawmill", [0.4, 0.2, 0.8, 0.2, 0.0, 0.0, 0.0, 0.2], [0.05, 0.4, 1.0, 0.3], [0.3, 1.0, 0.0, 0.0], [1, 0.75, 0.55, 0.5, 0.35], OFF, 5, 0.54, "Up and down, up and down"],
	["Laser", "Noise", "swarm", [0.2, 1.0, 0.8, 0.3, 0.18, 0.0, 0.0, 0.4], [0.0, 0.35, 0.0, 0.1], [0.5, 0.0, 0.0, 0.0], [1, 0.2, 0.55, 0.6, 0.35], OFF, 5, 2.88, "Pew"],
	["Wind", "Noise", "draw", [0.0, 0.5, 0.85, 0.0, 0.0, 0.0, 1.0, 1.0], [0.7, 0.5, 1.0, 0.75], [0.12, 0.0, 0.7, 0.0], OFF, OFF, 4, 1.17, "Nothing but noise and a filter"],
	["Machine Room", "Noise", "draw", [0.7, 0.5, 0.5, 0.2, 1.0, 0.3, 0.2, 0.7], [0.1, 0.5, 0.9, 0.3], [0.66, 0.1, 0.5, 0.0], [8, 0.3, 0.5, 0.5, 0.7], [1, 0.2, 0.6, 0.4, 0.35], 2, 1.77, "Please wear ear protection"],
	["Riser", "Noise", "storm", [0.8, 1.0, 0.75, 0.3, 0.0, 0.0, 0.3, 0.3], [1.0, 0.5, 1.0, 0.2], [0.5, 0.35, 0.0, 0.0], [5, 0.3, 0.8, 0.6, 0.6], OFF, 5, 4.00, "Hold it until something happens"],
	["Surf", "Noise", "draw", [0.0, 0.58, 0.03, 0.0, 0.0, 0.0, 1.0, 1.0], [0.86, 0.85, 0.75, 0.85], [0.02, 0.0, 0.5, 0.0], OFF, OFF, 4, 4.10, "Close your eyes"],
	["Thunder", "Noise", "draw", [0.0, 0.42, 0.1, 0.5, 0.0, 0.0, 1.0, 1.0], [0.05, 0.95, 0.0, 0.8], [0.35, 0.0, 0.35, 0.0], OFF, OFF, 2, 3.28, "Count the seconds"],
	["Steam Train", "Noise", "draw", [0.0, 0.6, 0.15, 0.0, 0.0, 0.0, 1.0, 1.0], [0.05, 0.5, 1.0, 0.15], [0.5, 0.0, 0.0, 0.0], [7, 0.06, 1.0, 0.45, 0.35], OFF, 4, 6.24, "All aboard. It keeps to the tempo"],
	["Helicopter", "Noise", "draw", [0.0, 0.46, 0.3, 0.0, 0.0, 0.0, 1.0, 1.0], [0.5, 0.5, 1.0, 0.5], [0.95, 0.0, 0.9, 0.0], OFF, OFF, 3, 4.04, "Keep your hat on"],
	["Old Telephone", "Noise", "glass", [0.85, 0.35, 0.98, 0.9], [0.0, 0.5, 1.0, 0.25], [0.5, 0.0, 0.0, 0.0], [7, 0.1, 1.0, 0.55, 0.05], OFF, 6, 0.67, "Somebody answer that"],
	["Bubbles", "Noise", "swarm", [0.0, 1.0, 0.5, 0.1, 0.22, 0.0, 0.0, 0.0], [0.0, 0.24, 0.0, 0.05], [0.5, 0.0, 0.0, 0.0], [1, 0.2, 0.4, 0.6, 0.3], OFF, 6, 2.39, "The fish are fine"],
	["Crickets", "Noise", "buzz", [0.5, 0.0, 0.9, 0.0, 0.0, 1.0, 0.0, 0.0], [0.0, 0.3, 1.0, 0.1], [1.0, 0.0, 0.9, 0.0], [7, 0.5, 1.0, 0.35, 0.2], OFF, 7, 1.33, "A warm night, nobody awake"],
	["Film Computer", "Noise", "pipes", [0.0, 1.0, 0.0, 0.12], [0.0, 0.5, 1.0, 0.06], [0.5, 0.0, 0.0, 0.0], [1, 0.42, 0.25, 0.6, 0.15], OFF, 5, 0.57, "Thinking. Please wait"],
	["Flying Saucer", "Noise", "pipes", [0.0, 1.0, 0.1, 0.06], [0.35, 0.5, 1.0, 0.5], [0.72, 0.0, 0.0, 0.1], [1, 0.55, 0.5, 0.5, 0.35], OFF, 5, 0.55, "Hovers over the field behind the house"],
]

## Kits: eight drums each, always in the same order (kick, snare, hat, open
## hat, clap, tom, and two extras), so a beat still makes sense when the kit
## changes. One drum is [kind, tune, decay, tone, level]; kinds are KINDS.
const KINDS: PackedStringArray = [
	"Kick", "Snare", "Hat", "Open Hat", "Clap", "Tom", "Tick", "Bell",
	"Boom Kick", "Punch Kick", "Knock Kick", "Hard Kick", "Stomp Kick", "Dust Kick", "Snap Snare", "Buzz Snare",
	"Rim", "Dust Snare", "Big Snare", "Tin Hat", "Tin Open", "Crisp Hat", "Crisp Open", "Shaker",
	"Ride", "Crash", "Tambourine", "Fingers", "Stack Clap", "Conga", "Clave", "Wood",
	"Zap", "Blip", "Clang", "Blast", "Fall", "Backwards", "Chord Stab", "Shout",
]
const KIND_GROUPS := {
	"Kicks": [0, 8, 9, 10, 11, 12, 13],
	"Snares": [1, 14, 15, 17, 18, 16],
	"Claps": [4, 28, 27, 39],
	"Hats": [2, 3, 19, 20, 21, 22, 23, 26],
	"Cymbals": [24, 25, 37],
	"Drums": [5, 29, 30, 31, 6, 7],
	"Odd": [32, 33, 34, 35, 36, 38],
}
const ABOUT_KINDS := {
	8: "long and round, for electro and hip hop", 9: "tight and strong, for house and trance", 10: "short and woody, for garage and drum & bass",
	11: "driven until it screams, for gabber", 12: "with its own rumble, for techno", 13: "from an old record, for jungle",
	14: "thin and snappy", 15: "all rattle", 16: "stick on the rim", 17: "from an old record", 18: "with a cut-off hall",
	19: "small and metallic", 20: "small and metallic, open", 21: "bright and clean", 22: "bright and clean, open", 24: "the bell of a big cymbal",
	28: "five hands and a hall", 35: "something heavy fell over", 36: "drops through the floor", 37: "a crash played in reverse", 38: "a whole minor chord", 39: "hey!",
}

const KITS := [
	["Sprocket", "Clean and friendly", [[0, 0.5, 0.32, 0.4, 0.9], [1, 0.5, 0.45, 0.55, 0.8], [2, 0.5, 0.3, 0.5, 0.55], [3, 0.5, 0.5, 0.5, 0.5], [4, 0.5, 0.45, 0.5, 0.7], [5, 0.45, 0.5, 0.3, 0.8], [6, 0.5, 0.3, 0.5, 0.6], [7, 0.5, 0.45, 0.5, 0.55]]],
	["Boom Box", "Round kicks, tin hats: electro, hip hop", [[8, 0.5, 0.6, 0.35, 0.92], [14, 0.5, 0.45, 0.5, 0.78], [19, 0.5, 0.3, 0.5, 0.6], [20, 0.5, 0.45, 0.5, 0.55], [4, 0.5, 0.5, 0.45, 0.74], [29, 0.5, 0.5, 0.4, 0.72], [30, 0.5, 0.4, 0.5, 0.55], [7, 0.5, 0.45, 0.5, 0.52]]],
	["Punch Box", "Tight and strong: house, techno, trance", [[9, 0.5, 0.42, 0.5, 0.92], [18, 0.5, 0.35, 0.5, 0.72], [21, 0.5, 0.3, 0.5, 0.58], [22, 0.5, 0.4, 0.5, 0.56], [28, 0.5, 0.4, 0.5, 0.72], [5, 0.5, 0.45, 0.4, 0.76], [16, 0.5, 0.4, 0.5, 0.62], [24, 0.5, 0.45, 0.5, 0.5]]],
	["Dusty Crate", "Off an old record: jungle, breakbeat", [[13, 0.5, 0.5, 0.5, 0.92], [17, 0.5, 0.5, 0.5, 0.86], [2, 0.45, 0.35, 0.4, 0.55], [3, 0.42, 0.4, 0.4, 0.5], [16, 0.5, 0.4, 0.5, 0.6], [5, 0.55, 0.45, 0.5, 0.78], [26, 0.5, 0.4, 0.5, 0.45], [24, 0.45, 0.5, 0.4, 0.5]]],
	["Drum & Bass", "Hard and clean, for speed", [[10, 0.5, 0.45, 0.6, 0.92], [18, 0.58, 0.3, 0.6, 0.84], [21, 0.55, 0.25, 0.5, 0.55], [22, 0.5, 0.35, 0.5, 0.5], [17, 0.6, 0.35, 0.6, 0.6], [5, 0.4, 0.5, 0.4, 0.76], [23, 0.5, 0.35, 0.5, 0.5], [24, 0.5, 0.5, 0.5, 0.5]]],
	["Warehouse", "Rave and breakbeat hardcore", [[13, 0.52, 0.45, 0.6, 0.94], [17, 0.62, 0.45, 0.6, 0.86], [2, 0.55, 0.3, 0.5, 0.52], [3, 0.5, 0.42, 0.5, 0.5], [4, 0.5, 0.4, 0.5, 0.7], [38, 0.5, 0.45, 0.6, 0.66], [39, 0.5, 0.5, 0.5, 0.62], [36, 0.5, 0.5, 0.5, 0.72]]],
	["Trance", "Punchy, bright, with a crash", [[9, 0.52, 0.36, 0.62, 0.94], [18, 0.5, 0.3, 0.6, 0.7], [21, 0.52, 0.28, 0.6, 0.56], [22, 0.52, 0.42, 0.6, 0.6], [28, 0.5, 0.45, 0.55, 0.74], [5, 0.5, 0.45, 0.4, 0.74], [23, 0.5, 0.35, 0.5, 0.5], [25, 0.5, 0.6, 0.5, 0.6]]],
	["Hard", "Happy hardcore, gabber, hardstyle", [[11, 0.5, 0.5, 0.6, 0.94], [15, 0.5, 0.35, 0.5, 0.7], [21, 0.55, 0.25, 0.6, 0.54], [22, 0.55, 0.35, 0.6, 0.56], [28, 0.55, 0.35, 0.6, 0.7], [35, 0.5, 0.4, 0.5, 0.72], [32, 0.5, 0.4, 0.5, 0.6], [25, 0.55, 0.55, 0.6, 0.58]]],
	["Basement", "Techno: a kick with a rumble", [[12, 0.48, 0.5, 0.45, 0.94], [16, 0.5, 0.45, 0.5, 0.6], [19, 0.5, 0.28, 0.5, 0.58], [20, 0.52, 0.36, 0.5, 0.52], [4, 0.45, 0.4, 0.4, 0.66], [5, 0.35, 0.5, 0.3, 0.74], [30, 0.45, 0.4, 0.4, 0.45], [24, 0.55, 0.45, 0.6, 0.46]]],
	["House Party", "Soft kick, claps, shaker, congas", [[9, 0.46, 0.45, 0.35, 0.9], [14, 0.48, 0.45, 0.5, 0.66], [21, 0.48, 0.28, 0.45, 0.52], [22, 0.48, 0.45, 0.45, 0.56], [4, 0.5, 0.5, 0.5, 0.74], [29, 0.52, 0.45, 0.4, 0.62], [23, 0.5, 0.4, 0.5, 0.5], [7, 0.52, 0.4, 0.4, 0.42]]],
	["Garage", "Short, dry and skippy", [[10, 0.46, 0.4, 0.5, 0.9], [16, 0.46, 0.5, 0.5, 0.74], [21, 0.5, 0.2, 0.5, 0.54], [22, 0.5, 0.28, 0.5, 0.5], [4, 0.55, 0.35, 0.6, 0.66], [31, 0.5, 0.4, 0.5, 0.6], [23, 0.55, 0.3, 0.5, 0.48], [27, 0.5, 0.4, 0.5, 0.6]]],
	["Big Room", "Everything twice as large", [[9, 0.44, 0.6, 0.7, 0.96], [18, 0.46, 0.45, 0.6, 0.76], [21, 0.5, 0.28, 0.5, 0.54], [22, 0.5, 0.45, 0.5, 0.52], [28, 0.48, 0.6, 0.6, 0.78], [5, 0.38, 0.6, 0.5, 0.8], [37, 0.5, 0.6, 0.5, 0.56], [35, 0.45, 0.6, 0.5, 0.74]]],
	["Robots", "Electro: zaps and blips", [[8, 0.52, 0.4, 0.55, 0.92], [14, 0.55, 0.4, 0.6, 0.76], [19, 0.55, 0.22, 0.6, 0.56], [20, 0.55, 0.36, 0.6, 0.52], [4, 0.55, 0.4, 0.6, 0.68], [32, 0.45, 0.45, 0.5, 0.64], [33, 0.5, 0.4, 0.5, 0.5], [34, 0.55, 0.35, 0.5, 0.5]]],
	["Kitchen", "Pots, pans, spoons and a cupboard", [[12, 0.55, 0.3, 0.6, 0.86], [31, 0.4, 0.5, 0.6, 0.74], [26, 0.6, 0.3, 0.6, 0.5], [34, 0.62, 0.4, 0.5, 0.48], [27, 0.45, 0.5, 0.6, 0.66], [29, 0.4, 0.5, 0.6, 0.7], [30, 0.6, 0.4, 0.6, 0.5], [7, 0.62, 0.55, 0.4, 0.5]]],
]


## Sounds that play one note at a time.
const MONO: PackedStringArray = [
	"Storm Lead", "Solid Bass", "Long Boom", "Bass Guitar", "Double Bass", "Tenor Sax", "School Recorder", "Tin Trumpet", "Bagpipe", "Kazoo", "Alien Visitor", "Hollow Log",
]
## And these are tied as well: the tone goes on and only its pitch changes.
const TIED: PackedStringArray = ["Bumblebee", "Honeybee", "Hornet", "Mosquito", "Theremin"]

## Patch cables that come with a sound, see core/patch_cables.gd.
const CABLES := {
	"Undertow": {"k2": ["tide", 0.3], "k7": ["tide", 0.2]},
	"Chatter Bass": {"k0": ["wobble", 0.5], "k2": ["snap", 0.35]},
	"Old Synth": {"k2": ["random", 0.06], "pitch": ["random", 0.09]},
	"Folk Guitar": {"k0": ["random", 0.1], "k2": ["touch", 0.45], "pitch": ["random", 0.06]},
	"Glass Rain": {"k0": ["random", 0.45], "k1": ["random", -0.14]},
	"Disco Tom": {"pitch": ["snap", 0.95]},
	"Tidal Pad": {"k0": ["tide", -0.15], "k2": ["tide", 0.3]},
	"Breathing Pad": {"level": ["kick", -0.9]},
	"Touch Piano": {"k1": ["touch", 0.42]},
	"Nonsense Singer": {"k0": ["random", 0.6]},
	"Gibberish": {"k0": ["stairs", 0.6], "pitch": ["stairs", 0.3]},
	"Film Computer": {"pitch": ["stairs", 1.0]},
	"Flying Saucer": {"pitch": ["wobble", 0.5], "level": ["wobble", 0.35]},
}


## A line of the list as a sound a project can hold.
static func make(row: Array) -> Dictionary:
	var k: Array = (row[3] as Array).duplicate()
	while k.size() < 8:
		k.append(0.0)
	return {
		"name": row[0], "engine": row[2], "k": k, "env": (row[4] as Array).duplicate(), "mot": (row[5] as Array).duplicate(),
		"fx": int(row[6][0]), "fxp": (row[6] as Array).slice(1), "fx2": int(row[7][0]), "fxp2": (row[7] as Array).slice(1),
		"arp": [0, 3, 1, 0.6], "trim": float(row[9]), "wave": [], "mono": 2 if TIED.has(row[0]) else int(MONO.has(row[0])),
		"cables": CABLES.get(row[0], {}).duplicate(true),
	}


static func find(sound: String) -> Array:
	for row in LIST:
		if row[0] == sound:
			return row
	return []


static func kit(name: String) -> Array:
	for row in KITS:
		if row[0] == name:
			return (row[2] as Array).duplicate(true)
	return []
