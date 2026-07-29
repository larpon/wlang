# Tools

W programs to extract the original art and audio out of the original Amiga release.

## Checksum

The `Dogfight11.lha` archive file we used for this project was downloaded from:
[https://aminet.net/game/2play/Dogfight11.lha](https://aminet.net/game/2play/Dogfight11.lha) the checksum is/was `c8beff53`:

```bash
wlang run tools/sum.w Dogfight11.lha
# c8beff53  139439  Dogfight11.lha
```

## Extraction

The game does all of this itself while it compiles, see `../assets.w`. These tools are for looking at
what comes out and for poking around the release by hand.

`origdump.w` does all of it in one go:

```bash
cd /path/to/dogfight
wlang run tools/origdump.w ./Dogfight11.lha df11/
```

The step by step: (includes intermediate files):

```bash
cd /path/to/dogfight
```

```bash
# 1. unpack the LHA archive
wlang run tools/lha.w ./Dogfight11.lha extract df11/
```

```bash
# 2. "Dogfight v1.1" Amiga executable / load file. Several banks are available in "chip memory" hunks:
wlang run tools/hunk.w "df11/Dogfight v1.1"
wlang run tools/hunk.w "df11/Dogfight v1.1" dump 8 df11/sprites.bank
wlang run tools/hunk.w "df11/Dogfight v1.1" dump 9 df11/icons.bank
wlang run tools/hunk.w "df11/Dogfight v1.1" dump 10 df11/sound.bank
```

```bash
# 3. one PNG per image, plus meta data with hot spots and palette info
wlang run tools/spritedump.w df11/sprites.bank df11/sprites sprite
wlang run tools/spritedump.w df11/icons.bank df11/sprites icon

# 4. sample bank as WAV
wlang run tools/sounddump.w df11/sound.bank df11/sounds sound 8363 7594,9846,11878
```

The named banks seem to be:
Hunk 5 seems to be AMOS's own mouse pointers.
Hunk 8 `Sprites` (168 images).
Hunk 9 `Icons` (13).
Hunk 10 `Datas`, 27088 bytes of raw 8 bit signed samples.
Hunk 12 is a second, 48 byte `Datas` bank containing a 16 color palette

Some AMOS file format and techinal information can be found here:
https://amospromanual.dev
https://github.com/fredrik-rambris/amospromanual/
https://alvyn.sourceforge.net/amos_file_formats.html
https://github.com/fatman2021/AMOSProfessional/
