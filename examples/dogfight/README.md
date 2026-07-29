# Dogfight

A networked (re)implementation in W of **Dogfight** (Richard Ling, Amiga, 1990/1995), using the
original game's assets.

We have chosen to distribute the original game `.lha` archive for a "batteries included" experience.

The archive we use to extract the original game assets from can be found on, the legendary, Aminet:
[https://aminet.net/package/game/2play/Dogfight11](https://aminet.net/package/game/2play/Dogfight11)

The original was two joysticks on one Amiga.

## Credit

Dogfight is Copyright (C) 1990-1996 Richard Ling, released as PostcardWare and freely distributable.

## Building and running

```bash
wlang run dogfight.w --help
```

## Playing with a friend over the internet

One of you hosts the game (hosts are the British):

```bash
wlang run dogfight.w --host # port 27500 by default
```

The other player joins, and flies the German:

```bash
wlang run dogfight.w --join your.friends.host
wlang run dogfight.w --join 203.0.113.9:27500
```

The host needs UDP port 27500 public reachable - forward the port, or use a tunnel.
Hostname and IP works as address.

A dedicated server can also be setup:

```bash
wlang run dogfight.w --server --port 27500
```

Classic local play with two players at one keyboard:

```bash
wlang run dogfight.w --local
```

Single player is also possible via `--solo`. An AI flies the German plane:

```bash
wlang run dogfight.w --solo
```

Other flags: `--port N`, `--scale N` (window pixel scale, default 3), `--dump-tune`, `--help`.

## Controls

The original had **five** controls. Left always turns anticlockwise, so the British plane
(facing right) pulls up while the German (facing left) noses down.

| Key | Effect |
|---|---|
| LEFT / RIGHT | turn anticlockwise / clockwise |
| UP | throttle |
| DOWN | drop a bomb |
| RCTRL, RSHIFT or RETURN | fire the machine gun (hold for repeated fire) |
| SPACE | pause |
| ESC | quit |

**NOTE**
In `--solo` the whole keyboard flies the British plane.
In `--local` it is split: British uses **A**/**D** to turn, **W** throttle, **S** bomb,
**LSHIFT** or **LCTRL** fire; German uses the arrow keys and **RCTRL**.

# Developer Notes

## Testing without a display

```bash
# four seconds of headless play, both planes flown by a script
wlang -d autostart -d demo -d auto_quit=4 run dogfight.w --local

# save a frame to a BMP at a given tick
wlang -d autostart -d demo -d screenshot_at=210 -d screenshot_path=/tmp/shot.bmp -d auto_quit=20 run dogfight.w --local
```

| W `-d` Define | Effect |
|---|---|
| `-d autostart` | skip the menu screen and start the game |
| `-d demo` | deterministic demo mode |
| `-d duel` | start both planes airborne near the river |
| `-d auto_quit=N` | exit after N seconds |
| `-d screenshot_at=T -d screenshot_path=P` | write frame at tick T to P as a BMP |
| `-d menu_screenshot -d screenshot_path=P` | write the menu screen to P as a BMP and exit |

A `-d demo` run is deterministic / reproducible. This is nice if you want to check certain output.
`-d screenshot_at=T` will stop at the tick `T` and dump a screenshot to `-d screenshot_path`.

For example, to check the split screen joins and parts as the planes close and separate:

```bash
wlang -d autostart -d demo -d duel -d join_probe -d auto_quit=20 run dogfight.w --local
```

## Port differences

The original has no single-player mode, no computer opponent and no network mode.

In addition to the above my implementation has some, known, slight differences in controls/feel,
sound, rendering, zeppelin and sub behavior due to me not having access to the source code of the
original game.

### Things that currently does not feel 100% like the original

* loops. They are more tight in the original.
* stalls. Stalling is a bit more brutal in the original.
* engine sound. I have no idea why. The sounds are there but it just does not sound 100% like
  the Amiga version.
* zeppelin movement and boundries behavior.
* zeppelin aim (seems a bit further in front of the planes).
* sub movement.
* network play needs more testing
* edge-case with split screen exists, but involves some state where opponent dies at a certain
  position.

### Random things observed from just playing the game via an Amiga emulator (Amiberry)

* planes render behind zeppelins and clouds.
* AA guns seem to have two types: (and change to a different type if hit and respawns after ~10 seconds).
    - type 1 has a long barrel, and shoots visible bullets, this type seems to be the type the game starts with.
    - type 2 has a shorter barrel and seem to shoot invisible bullets that explodes (much like the submarines),
      type 2 seem to be shooting abit better / is harder to avoid.
* BOTH zeppelin and AA gun (type 1) bullets are visible and goes through the plain on hits, on hit
  the plane goes into death spin and continues in the direction it was heading only now decelleration
  faster, heading twowards the ground.
* Submarine bullets are never visible.
* sometimes when hit by zeppelin, sub marine or AA gun type 2, theres sometimes much deeper explosion
  mid-air (both sound (deeper) AND visuals) and plane goes, shortly to death spin,
  never hit the ground, and just explodes, but this seem to happen only sometimes, hard to tell when,
  maybe on more "precise" hits?
* base respawns are slow... they take at least between 5 to 10 minutes to respawn?
* stalling is much more frequent/agressive.
* planes can not collide with zeppelins, submarines and eachother.
* zeppelins, when hit, their explosions are "heavy" in sound.
* zeppelins can not be bombed, but shot with bullets.
* subs can be bombed, buit not shot with bullets.
* the water is using amiga palette color cycling to animate the water.. it flows towards left.
* zeppelins enters the screen from above to some random level and then exits again by going up and
  out of screen.
* zeppelin bullets are visible and and goes through planes on hit and travel on top of the ground,
  visible until they are covered by the bottom panel.
* zeppelins seem to aim consitently, about a planes length, in front of the plane.. so de zeppelin
  aims about a plane length infront of gb plane and vice versa. thus if a plane is not moving on
  ground it will never be hit (by anything, including zeppelins).
* zeppelins, when hit, plays the explosion anim + sound and while the anim plays it drops towards
  the ground in a soft trajectory (applied x seem to take off a small bit).
* stalling feels off from the original:
    - in general, for all "types" of stalls, once the stall mode is on, the plane can not be saved
      (go out of "stall mode") ever.
    - When in stall mode player can control rotation of plane but it has no effect on the dynamics
      other than visually rotating.
    - When in stall mode it seem to continue for very short while in the direction it was heading,
      before gravity pulls it back down in the trajectory.
    - in sky is limited mode, when plane hits "ceiling" it should go into stall mode (where it falls
      to the ground, and the player can only control rotation.
* fat clouds seem to spawn in left side and go towards right, thin clouds the opposite - spawn right
  go towards left.
* it sounds like a plane going into the water is the explosion sound - and the after, under water,
  explosion is a much much faster pitched explosion sound.
* hitting the top of the tree at runway will make the plane go into death spin anim a short while
  before hitting the ground.
* when accelerating the plane on ground sound plays *before* any movement takes place, so you can be
  on ground and rev up the engine 3 or 4 steps before plane starts moving (once engine sound is
  on it always go twowards the deep/slow ending pitch that plays longer to  ), same thing when
  deccellerating, only when decellerating movement stop way way way sooner than the sound.
* when plane hit the cliffs it goes into death spin anim and in a strightline towards the ground
* you can bomb you own base.
* an opponent plane death / crash / hit is 1 point, except when on the ground/base where it is
  0 points for both bombing and bullet hit.
* base bombing is 2 points.
* bullet hit opponent while airborne is 3 points.
