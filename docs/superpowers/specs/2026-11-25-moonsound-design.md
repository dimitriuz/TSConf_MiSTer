# MoonSound (OPL4) for TSConf: design

Date: 2026-11-25. Status: draft for the owner's approval.

## Intent and why

Add MoonSound (Yamaha YMF278B, OPL4) to the TSConf core, so that OPL4 VGM
files play through the **Wild Commander VGMPlay plugin**. There is a lot of
OPL4 VGM music, and the plugin already supports the card. This is not about
a particular game: the target is VGM playback, checked by ear on the
owner's board.

## Starting point (verified 2026-11-25)

- TSConf already has an OPL3 (the ao486 core, `rtl/sound/opl3`) decoded at
  `#C4`-`#C7` (`rtl/tsconf.v`, `opl_enable`), mixed in `rtl/sound/mixer.v`.
  That is the FM half of the OPL4. The wave half does not exist.
- `~/repo/MiSTer_pico-speccy` (branch `main`) has `fpga/rtl/ps_opl4_pcm.sv`,
  a 24-channel YMF278B wave engine written for Quartus on this same
  Cyclone V, with its ROM tables `ps_opl4_rom.svh`, a DDR arbiter
  `ps_ddr_arbiter.sv`, a clock enable `ps_snd_cen.sv` and simulation under
  `fpga/sim`. It is GPL, written by the owner's own project, and checked
  there against reference vectors. Its memory port is 64-bit qword
  request/grant. It was budgeted at about 3,000 ALMs.
- Gaps in that engine for TSConf: it has **no Z80 read-back** (PicoSpeccy's
  software chip answers reads), and its write port takes PicoSpeccy's
  "slot strokes" (port 0/2 latches the register, 1/3 writes it).
- TSConf does not use the board's DDR3 (`TSConf.sv`, `DDRAM_*` tied to 0).
- Last build: 41% ALMs, 36% DSP, 13% block memory, so there is room.
- The core already loads ROMs from the HPS by `ioctl_index`: 0 = main ROM
  (`boot0.rom`), `0x40` = GS ROM (`boot1.rom`).
- Other OPL4 sources looked at and **not used**: MSXimus_V9958 (Gowin/Tang),
  MoonTANG, mangOPL4. `MiSTer-devel/MSX_MiSTer` has no OPL4 in its tree.

## Goals

1. OPL4 VGMs play correctly through the WC VGMPlay plugin: FM and wavetable,
   using both the built-in ROM instruments and samples the VGM uploads to
   wave RAM (the owner said to support both).
2. The 2 MB yrw801 wave ROM is loaded at boot from an OSD file entry and
   automatically from `boot2.rom` (`ioctl_index` `0x80`), following the
   existing pattern.
3. Wave RAM (1 MB, the card's SRAM) is supported, including Z80 upload and
   read-back through register 6 with auto-increment.
4. Wave ROM and wave RAM live in DDR3, accessed through a new `DDRAM_*`
   master in the core.
5. An OSD option enables MoonSound. With it off, the core behaves as it
   does today. With it on and no yrw801 loaded, the wave ports still work
   and wave RAM plays; only ROM instruments (wave numbers below 384) are
   silent (see "Plugin facts").

## Non-goals

- Cycle-accurate or bit-exact chip timing beyond what the reused engine
  already gives. The check is by ear, plus the reused simulation vectors.
- Shipping the Yamaha yrw801 ROM. The user supplies it.
- A real ZXM card feature set: no flash programming of the ROM, no mixer
  input for external audio.
- Any change to SDRAM timing, the video fetch or CPU priorities.

## Anti-goals (a failure even if it works)

- Regressions to the existing OPL3/TurboSound FM, GS, MT32-pi, dual SD or
  tsshare behaviour, or to the idle (MoonSound off) build.
- Breaking the TR-DOS floppy controller on `#7F`.
- Timing closure lost for the core.
- Touching the owner's images in `/media/fat/games/TSConf/` on the board.

## Constraints

- Quartus 17.0 via `tools/qbuild.sh . TSConf`, 12-15 minutes a build, one
  build at a time; revert `LAST_QUARTUS_VERSION` changes in `TSConf.qsf`.
- The engine's chip clock is 33,868,800 Hz divided by 768 = 44.1 kHz,
  derived from `clk_sys` through `ps_snd_cen` (the existing core runs from
  a 28 MHz peripheral clock).
- Board rules from `CLAUDE.md` apply to any testing on the board.
- Licence: the reused code is GPL (the file headers say v2 or later, the
  README says GPL-3.0). Record provenance and the source commit in
  `rtl/sound/opl4/UPSTREAM.md` the way `rtl/sound/opl3/UPSTREAM.md` does.

## Approaches considered

Wave memory:

- **A. DDR3 (chosen by the owner).** ROM and RAM in DDR3, new `DDRAM_*`
  master, the engine's native port. Leaves SDRAM alone.
- B. SDRAM as a new client of the cycle-locked arbiter in `rtl/dram`.
  Rejected: it risks video and CPU bandwidth, and the SDRAM is already
  shared with Z80 RAM and ROMs.
- C. Wave RAM in FPGA block RAM. Rejected: 1 MB is 8 Mbit, the device has
  5.6 Mbit in total.

Engine source:

- **Reuse `ps_opl4_pcm` from PicoSpeccy (chosen).** Already Quartus, the
  owner's own GPL code, with simulation vectors.
- Port the OPL4 block of MSXimus (Gowin). Rejected: extra porting, and the
  PicoSpeccy engine already exists for this device.

FM half:

- **Keep the existing OPL3 (chosen)** and bind it to the OPL4 FM register
  semantics. Not taking a second OPL3.

## Design

### Layout

New files in `rtl/sound/opl4/`: the engine and ROM tables copied from
PicoSpeccy (renamed if needed), a small DDR3 arbiter/master (trimmed from
`ps_ddr_arbiter`, which has 8 clients and TSConf needs two: the wave engine
and the ROM loader), a read-back and port-decode wrapper, `UPSTREAM.md`.
Wiring goes in `rtl/tsconf.v`, `TSConf.sv` and `files.qip`.

### Plugin facts (read from `demyanenko-d/VGMPLAY.WMF`, v0.9.04-RC1, 2026-11-25)

The WC plugin (`src_sdcc/asm/isr.s`, `src_sdcc/lib/vgm.c`) drives the card
as follows. These are requirements, not options:

- **Ports:** FM on `#C4`-`#C7` (OPL3 banks), wave register/data on
  `#7E`/`#7F`. B is don't-care: only the low address byte is decoded.
- **Busy polling on `#C4`:** before every write to `#7E` and `#7F` the
  plugin reads port `#C4` and waits until **bit 0 (BUSY) is clear**. So a
  read of `#C4` must return the OPL4 status, not just the OPL3 timer bits:
  the BUSY flag (bit 0) must go high after a wave write and clear after the
  chip's busy time, and the LD flag is bit 1. Without this the plugin hangs
  or loses writes.
- **NEW2:** before uploading, the plugin writes FM bank 1 register `#05`
  with `3` (via `#C6`/`#C7`). The wave section ignores everything until
  NEW2 (bit 1) is set, so the FM-bank-1 `#05` write must reach the wave
  engine as well as the OPL3.
- **Memory map:** chip address 0 to 2 MB is the yrw801 ROM; the 1 MB SRAM
  starts at `0x200000`. The plugin sets `#03`/`#04`/`#05` (high, mid, low),
  then register `#02 = 0x11` (header base `0x200000` plus memory-access
  mode), then streams bytes to register `#06` with auto-increment.
- **Samples travel in the VGM.** VGM data blocks `0x84` (ROM image) and
  `0x87` (RAM image) are uploaded into the SRAM. For `0x84` blocks starting
  at address 0 the plugin patches the 128 wave header records and selects
  the SRAM header table (`wavetblhdr`), so those tracks play entirely from
  wave RAM and do not need the yrw801 at all. The yrw801 is needed only
  for VGMs that use the built-in instruments.
- **Speed:** the plugin switches the CPU to 7 MHz around wave writes.

### Ports (confirmed by the plugin; gating is my call)

| Port | Use |
|---|---|
| `#C4`/`#C5`, `#C6`/`#C7` | FM banks 0/1 (already decoded) |
| `#7E`/`#7F` | wave register index / data |

The ZXM card decodes the low byte and offers a jumper choice for gating
with TR-DOS. `#7F` is also the WD1793 data port in `rtl/z80/zports.v`
(`VGDAT`), decoded there only when `dos || open_vg`. WC runs with DOS off.
My call: the wave ports are live only when `dos || open_vg` is false, and
the floppy controller keeps `#7F` otherwise.

### Wave engine and memory

- The engine writes and reads wave memory through its qword port; a new
  DDR3 master maps it onto `DDRAM_*`. Wave ROM is the first 2 MB, wave RAM
  the next 1 MB (1 MB used of a 2 MB window as in PicoSpeccy's map).
- The ROM is written into DDR3 by the HPS download (`ioctl_index` `0x80`),
  through the same master, while the engine is held in reset.
- DDR3 region: use a region that the MiSTer framework does not use for the
  scaler/frame buffers; PicoSpeccy's `ddr_map.h` is the precedent. The
  builder picks and records the base address.
- Z80 uploads to wave RAM go through register 6 with auto-increment and
  land in DDR3 through the engine's write path.

### Z80 read-back (new)

Add what the engine lacks: the status byte (including the LD busy bit and
the BUSY bit), register readback for registers the chip returns, and the
register 6 memory window reads (RAM and ROM). Behaviour reference: the
alfishe doc and openMSX; where they disagree trust openMSX (the doc
contradicts itself on ports and memory size). Reads are served from DDR3, so
the LD busy bit must cover the DDR3 latency.

### Mixing

Add the wave engine's stereo output (44.1 kHz) to `rtl/sound/mixer.v` next
to the OPL3, with a level and an OSD option for it if needed. The two
sample rates (OPL3 49.7 kHz, OPL4 wave 44.1 kHz) need no resampling beyond
what the mixer already does.

### OSD

- `F2,ROM,Load MoonSound ROM` style entry (name chosen by the builder),
  plus automatic `boot2.rom`.
- `MoonSound: On/Off` option (default off, my call, so existing users see
  no change). With On and no ROM loaded, the wave ports read as
  not-present.

## Verification

- Simulation: reuse the PicoSpeccy vectors for the wave engine against the
  trimmed memory port, plus a new testbench for the read-back and the port
  decode.
- Quartus build fits and meets timing, with the existing regression checks
  untouched.
- On the board (owner's rules apply): load `yrw801`, play OPL4 VGMs through
  the WC plugin, once with ROM instruments only and once with a VGM that
  uploads samples. The owner checks the sound by ear.

## Left to the builder

Exact DDR3 base address and window; the number and ordering of arbiter
clients; the read-back details; the OSD wording and mixer level; the
how the BUSY/LD timing is modelled; simulation tooling.

## Clarifications after the builder check

- **Chip clock:** `ps_snd_cen` is a 32-bit phase accumulator, so the chip
  clock needs no integer relation to `clk_sys`. The increment is
  `round(33,868,800 * 2^32 / clk_sys_hz)`, passed as engine config 0 (24-bit,
  shifted left 8). One adder; no extra PLL output.
- **DDR3 clock domain:** `DDRAM_CLK` is chosen by the core (`TSConf.sv`
  assigns it to `clk_sys`), so the engine and the DDR3 master share one
  clock and need no crossing. DDR3 availability on this board is proven by
  PicoSpeccy, which uses the same `DDRAM_*` port and the same framework.
- **Bandwidth and latency:** the engine reads single qwords through a
  per-channel qword cache, so traffic is far below the DDR3 port's capacity.
  How late data may arrive before the sound glitches is unmeasured; the
  builder measures it in simulation with a DDR3 latency model and sets the
  arbiter accordingly.
- **ROM reload:** allowed at any time from the OSD; the engine is held in
  reset and muted during a download. The ROM is not assumed to survive a
  core load; `boot2.rom` is reloaded each time (my call).
- **Wave RAM start state:** zeroed by the loader on core start and when
  MoonSound is switched on (my call), so stale DDR3 data from another core
  is never played.
- **"Not present":** with the MoonSound OSD option off, the wave ports are
  not decoded at all, so reads fall through to whatever else owns the port,
  and `#C4` reads return the plain OPL3 status. With it on, the wave ports
  work even without a yrw801 (the plugin can load everything into wave RAM);
  reads of the ROM half return `#FF`, as on a card with an empty socket
  (my call, changed after reading the plugin).
- **OPL4 FM semantics:** the OPL4's mode bit, FM/wave mix control and output
  levels live in the wave-side registers (the `#F8`/`#F9` mix registers).
  The builder's first engine task is to check what `ps_opl4_pcm` already does
  with them and what the existing OPL3 needs for FM bank 1 and the NEW bit.
- **Regression:** the repo has no automated sim or regression scripts for the
  existing sound. "Untouched" means: the MoonSound-off build fits and meets
  timing, the fit summary numbers are compared with the 20261123 build, and
  the owner's board smoke test (boot, FM/TurboSound, GS, MT32-pi, both SD
  slots) passes.

## Calls I made (to check)

1. Chip engine from PicoSpeccy, not MSXimus; existing OPL3 for FM.
2. Default off, wave ports silent when no ROM.
3. `#7F` gating through the TR-DOS gate.
4. 1 MB wave RAM in a 2 MB DDR3 window.
5. This is one project with no split, but it will likely be built in phases
   (engine in the build with the ROM load, then read-back, then VGM test).
