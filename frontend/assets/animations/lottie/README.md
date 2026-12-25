# Lottie animations

The squirrel's three acts, played by `SquirrelMotion`
(`lib/widgets/brand/squirrel_motion.dart`) in the only three places it moves:

| File | What it does | Where |
|---|---|---|
| `squirrel-idle.json` | breathes, blinks, looks up, lifts the acorn; loops | the welcome screen |
| `squirrel-trick.json` | is caught, hides the acorn, whistles, brings it back; once per tap | About |
| `squirrel-nibble.json` | bites its acorn; loops | reading a receipt or recipe photo, once that has taken 1.5 s |

They are copies of `brand/motion/`, where `brand/tools/motion.mjs` makes
them from the one drawing. Never edit them here: copy them again after a
change there (`test/widgets/brand/squirrel_motion_test.dart` fails while a
copy differs). 512 x 512 at 60 frames a second, no ground of their own; the
first frame of the idle and the trick is the mark's own pose, so the still
drawing can stand in until the player is there. With reduced motion only the
still drawing shows. In a browser the player (`package:lottie`) and each file
are fetched after the first screen, never with it.

`Checkmark.lottie` is an older file that no screen plays.

Empty and error states are text and one action (`AppEmptyState`, D-20 calm),
so they carry no illustration.
