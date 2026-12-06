# Super Mario COAL Project

A platform game written in 16-bit x86 assembly for the EL-2003 Computer Organization and Assembly Language semester project at FAST-NUCES, Chiniot–Faisalabad Campus. It uses NASM and runs in DOSBox.

## Team

Section: BSE-3A  
Group number: 3  
Instructor: Talha Dar

| Member | Roll number | Assigned work |
| --- | --- | --- |
| Abu Bakar Saim | 25F-3072 | Startup and interrupt setup, Mario and entity drawing, player movement and tile collision, enemy movement and shell contacts, demo keys |
| Huzaifa Faheem | 25F-6036 | Frame buffering and background drawing, HUD and score routines, camera and clock, stomps and damage |
| Maryam Tahira | 25F-3033 | Tile map and castle drawing, menu and result screens, blocks and items, flag finish and time bonus |

## Files

| File | Purpose |
| --- | --- |
| `MARIO.ASM` | Complete source, including map, sprites, font, and game data |
| `MARIO.COM` | DOS executable assembled from the final source |
| `README.md` | Build instructions, controls, memory details, and project notes |

Sprite and map data are stored inside the source file.

## Build

Install NASM and DOSBox 0.74-3 or later. In a Windows terminal, open the folder containing `MARIO.ASM` and run:

```bat
nasm -f bin MARIO.ASM -o MARIO.COM
```

NASM must be available on the terminal's PATH, or the command must use its full executable path. Reassemble after changing the source.

## Run in DOSBox

For example, place `MARIO.COM` in `C:\Assembly\Mario`. Open DOSBox and enter:

```dos
mount c "C:\Assembly\Mario"
c:
mario.com
```

Replace the example Windows folder with the actual folder containing the executable. If an Assembly folder is already mounted, change to the game's folder on that DOSBox drive and run `mario.com` there.

On the title screen, use Up or Down to select START GAME and press Enter. To finish, press Esc during gameplay to return to the title, then press Esc again or select EXIT. The program restores text mode and returns to DOS.

Build command reference: [NASM manual](https://www.nasm.us/doc/nasm02.html). Mount command reference: [DOSBox documentation](https://www.dosbox.com/wiki/MOUNT).

## Controls

| Key | Action |
| --- | --- |
| Left / Right arrow | Move left / right |
| Left Shift with a direction | Run |
| Space | Jump; hold for a higher jump |
| Up / Down arrow | Change the title menu selection |
| Enter | Select a menu option or continue from an end screen |
| P | Pause or resume |
| Esc | Return to the title during play or pause; exit from the title |

## Gameplay

The level is 60 tiles wide and 12 tiles high. Mario begins with three lives, one health point, and 300 seconds. Coins, blocks, mushrooms, Goombas, Koopas, pits, stairs, and a flag pole are included. The camera follows to the right after Mario passes the screen midpoint and stops at the end of the level.

Mushrooms give Super Mario two health points. An enemy hit removes the larger form and starts a short invulnerability period. Losing a life resets the map, enemies, camera, player form, and clock. Starting a new game also resets score, coins, and lives. Collecting 100 coins awards a life and resets the coin count. The HUD shows score, coins, time, lives, and health. Score is capped at 999,999.

## Memory and interrupts

The program is a `.COM` file with `ORG 100h`. Its code, static data, and reserved 4 KB stack share the program segment. The writable game array contains player values, key tables, the working map, enemy records, and item records. A separate original map is retained so the level can be restored after a death.

At startup, DOS function `INT 21h / AH=4Ah` resizes the program's memory block to 4,096 paragraphs. DOS function `AH=48h` then allocates 4,000 paragraphs, or 64,000 bytes, for the off-screen frame buffer. The returned segment is stored in `G_BUFFER`. VGA mode 13h provides a 320 by 200 display at segment `A000h`. `ClearFrame` fills the buffer using `REP STOSW`, and `Present` copies 32,000 words to video memory using `REP MOVSW`.

The keyboard handler uses INT 09h to track held keys and new presses. The timer handler hooks INT 1Ch, increments a tick counter, and chains to the previous handler. Both original vectors are saved and restored on exit. The allocated frame buffer is released before DOS termination.

## Game states

| State | Purpose |
| --- | --- |
| TITLE | Show START GAME and EXIT |
| PLAYING | Update the player, enemies, items, camera, and clock |
| PAUSED | Freeze gameplay until resumed or returned to the title |
| DYING | Run the death sequence and deduct a life |
| LIFE_LOST | Show remaining lives before resetting the level |
| WIN_SEQUENCE | Move Mario down the flag pole and finish the sequence |
| LEVEL_COMPLETE | Show completion and the remaining-time bonus |
| GAME_OVER | Show the final score when lives run out |
| EXIT | Restore handlers and text mode, release memory, and return to DOS |

## Demo and debug keys

These shortcuts are handled during the PLAYING state and are included for demonstration and testing.

| Key | Effect |
| --- | --- |
| F1 | Set the remaining time to five seconds |
| F2 | Set the coin count to 99 |
| F3 | Change Mario to Super form |
| F4 | Start the death sequence |
| F5 | Move Mario to a low position at the flag |
| F6 | Move Mario to a high position at the flag |
| F7 | Place a stationary Koopa shell near Mario |
| F9 | Add one coin and 200 points |

For the extra-life check, press F2 followed by F9. Use F5 and F6 in separate runs to compare low and high flag scores. These keys change the game state, so begin a new game before recording normal-play results.

## Implementation choices and deviations

- The game uses the existing BIOS timer through INT 1Ch, giving about 18.2 simulation updates per second. It keeps the default timer rate. Movement constants are scaled for this update rate, which differs from the brief's suggested rate of about 30 frames per second.
- World positions use an 8.8 fixed-point low word plus a signed region word. This extends the position range for the 960-pixel world while keeping arithmetic on 16-bit registers.
- The flag ending uses a slide followed by Mario disappearing before the completion screen. A walk into the castle is a possible improvement to the ending animation.

## Additional features

The source includes standing, running, and jumping sprite selection, a rising coin effect, and demo shortcuts. The debug shortcuts are listed above so their use is documented.

## Limitations

- One built-in level is available. More levels could be added with separate map and spawn tables.
- Progress and score are kept in memory during the session. File handling could preserve a high score between runs.
- Sound effects are currently absent. PC speaker effects could be added for jumps, coins, and damage.
- The frame rate follows the default BIOS timer. A reprogrammed timer with correct chaining and restoration could support a higher update rate.
- The ending animation could be extended with a visible walk into the castle.
