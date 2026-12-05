# 🍄 Super Mario Engine (16-Bit x86 Assembly)

![Architecture](https://img.shields.io/badge/Architecture-16--bit_x86_Real_Mode-blue)
![Assembler](https://img.shields.io/badge/Assembler-NASM-orange)
![Emulator](https://img.shields.io/badge/Emulator-DOSBox_0.74+-green)
![Graphics](https://img.shields.io/badge/Graphics-VGA_Mode_13h_(320x200)-red)
![Course](https://img.shields.io/badge/Course-EL2003_COAL-lightgrey)

A single-player, side-scrolling platform game written entirely in **16-bit x86 Assembly** (`mario.asm`) for **NASM** and **DOSBox**—built from scratch with **zero external graphics libraries, sound engines, or high-level code**.

Developed as the semester project for **EL2003 – Computer Organization and Assembly Language** (Section **BCS-3F**, FAST-NUCES Chiniot-Faisalabad Campus) under the supervision of **Sir. Shahzad Tanveer**.

---

## 📸 Gameplay Screenshots

| Title Screen | Gameplay |
| :---: | :---:|
| <img width="450" height="280" alt="Mario (1)" src="https://github.com/user-attachments/assets/15a056e5-9053-4fa4-a0c9-47f2af67b6dd" />| <img width="455" height="283" alt="Mario (2)" src="https://github.com/user-attachments/assets/091982fb-74ab-409f-b036-6232c94213d0" />|
|<img width="450" height="280" alt="Mario (11)" src="https://github.com/user-attachments/assets/804209e2-0c46-41ee-9c86-cba125afd04b" />|<img width="450" height="280" alt="Mario (7)" src="https://github.com/user-attachments/assets/4d155c9c-bbd5-4d04-984f-8f75e475d983" />


| **Title Menu (`START GAME` / `EXIT`)** | **World 1-1 Start & Top Status HUD** |

| Pause Overlay | Level Complete |
|  :---:  |  :--:  |
|<img width="450" height="280" alt="Mario (10)" src="https://github.com/user-attachments/assets/f0031f90-f623-40a4-a1bf-55db4e203ec5" /> | <img width="450" height="283" alt="Mario (12)" src="https://github.com/user-attachments/assets/2e2504c1-3353-42e5-bc98-7bdadc3768d0" />
|
| **Pause State (`P` to Resume)** | **Stage Summary & Time Bonus (`× 50`)** |

| Game Over Screen |
| :---: |
|<img width="450" height="278" alt="Mario (9)" src="https://github.com/user-attachments/assets/886f90eb-b9f8-4bd7-bf16-f563e1685ba7" />

 |
| **Final Score, Coins & Time Summary** |

---

## ✨ Key Features

- **Custom VGA Mode 13h Engine (`320×200`, 256 Colors):** Programs a custom RGB DAC palette (`INT 10h / AX=1010h`) and renders text using the built-in BIOS `8×8` ROM font (`INT 10h / AX=1130h`).
- **Flicker-Free Double Buffering:** Resizes the `.COM` memory block (`INT 21h / AH=4Ah`) and dynamically allocates a separate 64,000-byte off-screen frame buffer (`INT 21h / AH=48h`), blitting completed frames to segment `0A000h` via `REP MOVSW`.
- **Custom Hardware Interrupt Handlers (ISRs):**
  - **Keyboard (`INT 09h`):** Tracks simultaneous key holds (`keys[]`) and single-frame presses (`keyhit[]`) directly from port `60h`, properly filtering `E0h` extended prefixes and key repeats.
  - **System Timer (`INT 08h`):** Reprograms the PIT to `~27.3 Hz` (divisor `43691`) for consistent frame pacing across machines while chaining 2 of every 3 ticks to the original BIOS handler so the DOS clock stays accurate.
- **8.8 Fixed-Point Physics & Axis-Separated Collision:** Sub-pixel acceleration, sprinting, reverse braking, friction, variable jump height, gravity, and tile-aligned collision probing across a **60×12 tile (`960×192` pixel)** scrolling world.
- **Complete Gameplay Mechanics:**
  - **Enemies & Shells:** Goombas (flattening on stomp), Koopa Troopas (ledge detection, shell transformation, shell kicking with 8-frame grace, shell chain kills for `+500` pts).
  - **Blocks & Power-Ups:** Breakable bricks (Super Mario `+50`), coin `?` blocks (`+200`), floating coins, 100-coin `1-UP`s, and Super Mushrooms (`+1000`, Small → Super Mario with 2 HP and 2-second invulnerability blink).
  - **9-State Machine & 32-Bit Scoring:** Jump-table state machine (`TITLE`, `PLAYING`, `PAUSED`, `DYING`, `LIFELOST`, `WIN`, `COMPLETE`, `GAMEOVER`, `EXIT`), flagpole height bonuses (`100` to `5000`), time-left bonus (`×50`), and 32-bit `ADD/ADC` score tracking up to `999,999`.

---

## 🎮 Controls

| Key | Scan Code | Action |
| :--- | :---: | :--- |
| **Left / Right Arrow** | `4Bh` / `4Dh` | Walk left / right |
| **Left Shift** | `2Ah` | Hold to sprint (raises max horizontal speed) |
| **Spacebar** | `39h` | Jump (ground only; hold for a higher jump) |
| **Up / Down Arrow** | `48h` / `50h` | Navigate menu options on the Title Screen |
| **Enter** | `1Ch` | Start game / confirm on end screens |
| **P** | `19h` | Pause / resume gameplay |
| **Esc** | `01h` | Return to Title Screen (or exit from Title Screen) |
| **F1** *(Debug)* | `3Bh` | Set remaining clock time to `5` seconds |
| **F2** *(Debug)* | `3Ch` | Set coin counter to `99` (next coin triggers `1-UP`) |
| **F3** *(Debug)* | `3Dh` | Transform into Super Mario (`2` HP) |

---

## 🛠️ How to Build & Run

### Prerequisites
- **[NASM](https://www.nasm.us/)** (Netwide Assembler)
- **[DOSBox](https://www.dosbox.com/)** (`v0.74-3` or later)

### 1. Assemble the Source Code
Run NASM to compile `mario.asm` into a flat 16-bit `.COM` executable:

```bash
# If mario.asm is inside the src/ folder:
nasm -f bin src\mario.asm -o MARIO.COM

# Or if mario.asm is in the root directory:
nasm -f bin mario.asm -o MARIO.COM
```

### 2. Run in DOSBox
1. Open **DOSBox** and set CPU cycles to maximum for smooth rendering:
   ```text
   cycles=max
   ```
2. Mount your project directory and launch `MARIO.COM`:
   ```text
   mount c C:\path\to\your\project
   c:
   MARIO.COM
   ```

---

## 🏗️ Architecture & Module Breakdown

All procedures follow a strict stack-based calling convention (`arguments pushed left-to-right`, callee cleans stack via `RET n`, and all non-return registers preserved).

| Module | Component | Core Procedures | Key Implementation Details |
| :---: | :--- | :--- | :--- |
| **1** | **Program Skeleton & Setup** | `main`, `Shutdown`, `no_memory` | `.COM` (`org 100h`) setup, DOS memory resize (`4Ah`), buffer allocation (`48h`), clean exit restoration |
| **2** | **Video Mode & Primitives** | `SetPalette`, `GetFont`, `PutPixel`, `FillRect`, `DrawBox`, `DrawChar`, `DrawText`, `NumToText` | VGA Mode `13h`, shift-based `y*320+x` addressing, four-edge clipping, scaled BIOS glyph rendering |
| **3** | **Level Map & Tile Drawing** | `ConvertMap`, `TileOffset`, `GetTile`, `IsSolid`, `DrawTile`, `DrawMap` | `60×12` ASCII level map converted to tile codes (`map_orig` & `map_work`), `21`-column viewport culling |
| **4** | **Sprites & Entities** | `ConvertGfx`, `DrawSprite`, `DrawEntities`, `DrawMario` | `16×16` text-art sprites, color `0` transparency, horizontal mirroring (`FLAG_MIRROR`), stacked Super Mario |
| **5** | **Frame Buffer Operations** | `ClearFrame`, `FlipScreen` | Fast word-aligned `REP STOSW` clear and `REP MOVSW` page flip from `[fb_seg]` to `0A000h` |
| **6** | **Camera & Scrolling** | `UpdateCamera` | Forward-only scrolling past `screen_x > 160`, clamped at `MAX_CAM = 640`, invisible left screen wall |
| **7** | **Keyboard Handler** | `KeyboardISR`, `ConsumeKey`, `FlushHits` | Custom `INT 09h` ISR reading port `60h`, `E0h` extended code handling, one-shot `keyhit[]` consumption |
| **8** | **Timer & Game Clock** | `TimerISR`, `WaitForTick`, `UpdateClock` | `~27.3 Hz` PIT divisor (`43691`), `HLT` frame sync, 2-of-3 BIOS chaining, `300s` countdown & blink timer |
| **9** | **Player Physics** | `UpdateMario`, `MarioHorizontal`, `MarioJumpGravity`, `MarioMoveX`, `MarioMoveY` | `8.8` fixed-point velocity (`ADD`/`ADC`), sprint cap, variable jump cut-off, terminal fall speed |
| **10** | **Collision Detection** | `MarioProbeColumn`, `RectOverlap`, `MarioTouchTiles`, `TouchTile`, `CheckEnd` | Axis-separated AABB & tile probing (feet/mid/head), `AND 0FFF0h` tile snapping, pit/flagpole checks |
| **11** | **Enemies & Shells** | `UpdateEnemies`, `EnemyFall`, `EnemyWalk`, `FindOverlap`, `ShellKills`, `ResolveOne`, `StompEnemy` | `12×16`-byte entity table, fraction speed accumulators, stomp chain multiplier (`100`→`8000` + `1-UP`) |
| **12** | **Blocks, Coins & Items** | `HitBlock`, `SpawnMushroom`, `CollectCoin`, `GiveLife`, `SetHealth` | Dynamic `map_work` mutation, brick smashing, `?` block rewards, mushroom spawning, `100`-coin `1-UP` |
| **13** | **Score, Health & HUD** | `AddScore`, `DrawHUD` | 32-bit score (`ADD`/`ADC`, capped at `999,999`), two-step `DIV` formatter, top `16px` status bar & hearts |
| **14** | **States & UI Screens** | `StateTitle`, `StatePlaying`, `StatePaused`, `DrawTitle`, `DrawPauseOverlay`, `DrawComplete`, `DrawGameOver` | 9-state jump table (`state_table`), title menu, pause overlay, level summary, and Game Over screens |
| **15** | **Win, Lose & Restart** | `StartDying`, `StateDying`, `StartWin`, `StateWin`, `ResetLevel`, `NewGame` | Death hop/pit sequences, flagpole slide & castle walk, instant `REP MOVSW` map/entity reset |

---

## ⚠️ Known Limitations & Future Improvements

- **Software Pixel Blitting:** `DrawSprite` and `DrawChar` plot pixels individually, requiring `cycles=max` in DOSBox; opaque sprite rows could be optimized using `REP MOVSB`.
- **Visual Pop-Up Effects:** Brick debris, coin bounce animations, and floating score pop-ups are not yet animated on screen.
- **Single Stage & Silent Audio:** Currently features World `1-1` without PC-speaker sound effects or persistent high-score file saving.

---

## 👥 Team Members

| Name | Roll Number | Assigned Modules | Key Contributions |
| :--- | :---: | :---: | :--- |
| **Ghulam Shabir** | `25F-0785` | Modules 1 – 5 | `.COM` memory layout, VGA `13h` primitives, ASCII map/sprite converters, double buffering, repo & build setup |
| **M. Kaleem** | `25F-0599` | Modules 6 – 10 | Camera scrolling, `INT 09h` keyboard & `INT 08h` timer ISRs, `8.8` fixed-point physics, tile/AABB collision |
| **Ahmad Mujtaba** | `25F-0803` | Modules 11 – 15 | Enemy/shell/mushroom AI, interactive blocks, 32-bit score & HUD, 9-state jump table, win/loss/reset flows |

---

## 📜 Academic Integrity Declaration

This project (`mario.asm`, custom pixel art, level layout, and documentation) was developed from scratch by our team for **EL2003 – Computer Organization and Assembly Language** at **FAST-NUCES Chiniot-Faisalabad Campus**.
