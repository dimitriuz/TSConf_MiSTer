# MoonSound (OPL4) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a YMF278B (OPL4) wave engine, wave memory in DDR3 and the MoonSound register interface to the TSConf core, so OPL4 VGMs play through the Wild Commander VGMPlay plugin.

**Architecture:** Reuse PicoSpeccy's `ps_opl4_pcm` wave engine (already Quartus-ready, GPL) for the wavetable half and keep the existing OPL3 (`rtl/sound/opl3`) for FM. A new Z80-side bus wrapper decodes `#7E`/`#7F`, composes the OPL4 status on `#C4`, gates the wave section on NEW2 and handles read-back. A small DDR3 master carries the engine's qword port, an `ioctl` ROM loader and a RAM clearer onto `DDRAM_*`.

**Tech Stack:** SystemVerilog/Verilog, Quartus 17.0 (`tools/qbuild.sh . TSConf`), Verilator (simulation), MiSTer `sys` framework (`ioctl_*`, `DDRAM_*`).

**Spec:** `docs/superpowers/specs/2026-11-25-moonsound-design.md`

## Global Constraints

- Quartus 17.0 via `tools/qbuild.sh . TSConf`, 12-15 minutes a build, one build at a time, run detached and polled; revert any `LAST_QUARTUS_VERSION` change in `TSConf.qsf` after each build.
- Chip clock: 33,868,800 Hz divided by 768 = 44.1 kHz, produced by `ps_snd_cen` (32-bit phase accumulator, `inc = round(33868800 * 2^32 / clk_hz)`, passed as engine config 0, 24-bit, i.e. `inc[31:8]`).
- Ports: FM `#C4`/`#C5`, `#C6`/`#C7` (existing OPL3); wave register `#7E`, wave data `#7F`; only the low address byte is decoded. Wave ports are live only when `dos || open_vg` is false and the OSD option is on.
- Memory map (chip addresses): 0 to 2 MB is the yrw801 ROM; the 1 MB SRAM starts at `0x200000`. Wave RAM sits in a 2 MB DDR3 window.
- Plugin requirements: reading `#C4` returns the OPL4 status with BUSY in bit 0 and LD in bit 1; the plugin polls bit 0 before every write to `#7E` and `#7F`. FM bank 1 register `#05` bit 1 is NEW2, and the wave section ignores everything until it is set. Wave regs `#03`/`#04`/`#05` (high, mid, low), `#02 = 0x11`, then bytes to `#06` with auto-increment.
- BUSY windows (measured on hardware, in 33.8688 MHz master clocks): 56 after an FM write, 88 after a wave register write, 28 after a memory write, 38 after a memory read. Reads of the ROM half with no ROM loaded return `#FF`.
- ROM loading: OSD file entry plus automatic `boot2.rom` at `ioctl_index` `0x80`; the engine is held in reset and muted during a download; the ROM is reloaded on every core load.
- Wave RAM is zeroed when the core starts and when MoonSound is switched on.
- MoonSound OSD option default is Off; with Off the core must behave as the 20261123 build and `#C4` reads return the plain OPL3 status.
- No change to SDRAM timing, video fetch or CPU priorities; no regression to OPL3/TurboSound, GS, MT32-pi, dual SD or tsshare.
- Imported code keeps its GPL headers; record provenance and source commit in `rtl/sound/opl4/UPSTREAM.md` (pattern: `rtl/sound/opl3/UPSTREAM.md`).
- Process (from `CLAUDE.md`): ledger in `.superpowers/sdd/`, local commits as `area: what`, no push, at most 2 agents or omp runs at once, every dispatch says to run long jobs in the foreground and never end before committing. Board rules: idle check `/tmp/CORENAME` = `MENU`, no writes under `/media/fat/games/TSConf/`, restore `/media/fat/menu.rbf`. The owner checks the sound by ear.

## Review Focus

1. Loading a new ROM (or toggling MoonSound off) while a VGM is playing: engine goes quiet, nothing hangs, the Z80 sees BUSY clear afterwards. (Task 5)
2. `#C4` read with MoonSound off or with `dos`/`open_vg` set returns exactly the OPL3 status, and `#7F` still reaches the floppy controller. (Task 3, Task 6)
3. Wave RAM read-back beyond the 1 MB SRAM, and any ROM read with no ROM loaded, return `#FF` without a DDR3 access that could stall the Z80. (Task 4)
4. DDR3 latency spikes (BUSY held high by the DDR3 model for hundreds of clocks): engine output stays glitch-free or drops quietly, `f_of` is visible, no wrong samples. (Task 2)
5. A VGM that writes wave registers before NEW2 is set: writes are ignored and nothing is corrupted. (Task 3)

---

## File Structure

- Create `rtl/sound/opl4/ps_opl4_pcm.sv`, `ps_opl4_rom.svh`, `ps_snd_cen.sv` (imported from PicoSpeccy, minimal edits), `opl4_map.svh` (replaces PicoSpeccy's ddr map header), `UPSTREAM.md`, `opl4.qip`.
- Create `rtl/sound/opl4/opl4_ddr.sv`: DDR3 master with three clients (engine, loader/clearer, read-back).
- Create `rtl/sound/opl4/opl4_bus.sv`: Z80-side decode, status, NEW2 gating, stroke adapter, read-back control.
- Create `rtl/sound/opl4/opl4.sv`: top that ties bus, engine and DDR together.
- Create `sim/opl4/` (Makefile, testbenches, `ddr_model.h`) and `tools/vsim.sh` (runs Verilator in a container).
- Modify `rtl/tsconf.v`, `rtl/sound/mixer.v`, `TSConf.sv`, `files.qip`, `README.md`.

---

### Task 1: Import the engine and a runnable simulation harness

**Files:**
- Create: `rtl/sound/opl4/{ps_opl4_pcm.sv,ps_opl4_rom.svh,ps_snd_cen.sv,opl4_map.svh,UPSTREAM.md,opl4.qip}`, `sim/opl4/Makefile`, `sim/opl4/tb_opl4_pcm.cpp`, `sim/opl4/ddr_model.h`, `tools/vsim.sh`
- Source: `~/repo/MiSTer_pico-speccy/fpga/rtl/` and `fpga/sim/` (record the commit hash in `UPSTREAM.md`)

**Interfaces:**
- Produces: `ps_opl4_pcm` with the PicoSpeccy port list unchanged (`clk, reset, rst, wr, port[2:0], addr[7:0], data[7:0], cfg, cfg_idx[2:0], cfg_val[23:0], mem_req, mem_we, mem_addr[28:0], mem_wdata[63:0], mem_ben[7:0], mem_grant, mem_rvalid, mem_rdata[63:0], mem_wready, mem_done, smp_l, smp_r, smp_stb, f_of`); `opl4_map.svh` defining `PS_MOON_ROM`, `PS_Q_MOON_ROM`, `PS_MOON_ROM_BYTES`, `PS_MOON_RAM`, `PS_Q_MOON_RAM`, `PS_MOON_RAM_BYTES` as the engine expects, with the base set by one `OPL4_DDR_BASE_Q` parameter (qword address, chosen in Task 2).
- Produces: `tools/vsim.sh <make-target...>` which runs the Verilator targets in `sim/opl4/`.

- [ ] **Step 1:** Copy the files above, keep GPL headers, and make `ps_opl4_pcm.sv` include `opl4_map.svh` instead of `ps_ddr_map_local.svh`. Add `UPSTREAM.md` (source repo, commit, list of edits). Add `opl4.qip` listing the three `.sv`/`.svh` files; add it to `files.qip`.
- [ ] **Step 2:** Write `tools/vsim.sh`, patterned on `~/repo/MiSTer_pico-speccy/tools/dbuild.sh`: build (once) a small image with Verilator and g++, mount the repo at `/work`, run the given command. Local `verilator` is not installed.
- [ ] **Step 3:** Bring over `tb_opl4_pcm.cpp` and its reference data generator (`tools/moon-synth.h` and the vector file generator from PicoSpeccy); fix include paths. Add make target `tb_opl4_pcm`.
- [ ] **Step 4:** Run `tools/vsim.sh make -C sim/opl4 tb_opl4_pcm` and then the binary against the vectors. Expected: the same pass result PicoSpeccy reports for its vectors (record the output in the ledger).
- [ ] **Step 5:** Run a standalone `quartus_map`-level syntax check of the imported files if cheap (the full fit comes in Task 6). Commit: `opl4: import the YMF278B wave engine and sim harness`.

### Task 2: DDR3 master

**Files:**
- Create: `rtl/sound/opl4/opl4_ddr.sv`, `sim/opl4/tb_opl4_ddr.cpp` (reuse `ddr_model.h`, extended with a configurable BUSY/latency model)

**Interfaces:**
- Produces:
  ```
  module opl4_ddr #(parameter [28:0] BASE_Q = 29'h0) (
    input clk, input reset,
    // engine client (same names/meaning as ps_opl4_pcm mem_*)
    input e_req, input e_we, input [28:0] e_addr, input [63:0] e_wdata, input [7:0] e_ben,
    output e_grant, output e_rvalid, output [63:0] e_rdata, output e_wready, output e_done,
    // loader/clearer client: byte writes into the ROM region, and a RAM clear
    input ld_wr, input [21:0] ld_addr, input [7:0] ld_data, output reg ld_busy,
    input clr_start, output reg clr_busy,
    // read-back client: one byte at a chip address
    input rb_req, input [21:0] rb_addr, output reg [7:0] rb_data, output reg rb_done,
    // MiSTer DDRAM port
    output [28:0] DDRAM_ADDR, output [7:0] DDRAM_BURSTCNT, input DDRAM_BUSY,
    input [63:0] DDRAM_DOUT, input DDRAM_DOUT_READY, output DDRAM_RD,
    output [63:0] DDRAM_DIN, output [7:0] DDRAM_BE, output DDRAM_WE);
  ```
  `e_addr` is the engine's qword address (already includes the base the engine adds from `opl4_map.svh`); `ld_addr` and `rb_addr` are chip byte addresses (`0`-`0x2FFFFF`) and the module adds the base. One whole transaction at a time; priority engine > read-back > loader/clearer.
- Consumes: `ps_opl4_pcm` memory protocol (Task 1): `e_req` stays high until `e_done`; reads give one `e_rvalid` pulse.

- [ ] **Step 1: Write `tb_opl4_ddr.cpp`** with these checks: (a) a loader byte write to chip address `0x123457` appears as a single-beat `DDRAM_WE` with `BE = 8'h80 >> ... ` correct for byte lane `7` of the right qword; (b) `clr_start` zeroes exactly the 1 MB SRAM range `0x200000`-`0x2FFFFF` (every qword written with `BE=FF`, nothing outside), then `clr_busy` falls; (c) an engine read returns the qword the model holds; (d) with the DDR model holding `DDRAM_BUSY` high for 500 clocks, the engine read still completes with correct data and the engine request is not dropped; (e) `rb_req` for `0x2ABCDE` returns the right byte; for an address `>= 0x300000` it returns `8'hFF` with no `DDRAM_*` activity.
- [ ] **Step 2:** Run the testbench; expected FAIL (module missing).
- [ ] **Step 3: Implement `opl4_ddr`** per the interface. Loader writes are single-beat, single-byte (byte enable from `ld_addr[2:0]`), which is enough for HPS download rates. Choose and document the DDR3 base (`BASE_Q`): pick a region not used by the framework; PicoSpeccy's `fpga/rtl/ps_ddr_map.svh` is the precedent. Record the choice in `opl4_map.svh` and the ledger.
- [ ] **Step 4:** Run the testbench; expected: all checks pass. Run the Task 1 vector test again (unchanged).
- [ ] **Step 5:** Commit: `opl4: DDR3 master for wave memory`.

### Task 3: Z80 bus wrapper: decode, status, NEW2, write path

**Files:**
- Create: `rtl/sound/opl4/opl4_bus.sv`, `sim/opl4/tb_opl4_bus.cpp`

**Interfaces:**
- Produces:
  ```
  module opl4_bus (
    input clk, input reset, input en,                 // en = OSD MoonSound option
    input iorq, input rd_n, input wr_n, input [7:0] a, input [7:0] din,
    input dos_gate,                                    // dos || open_vg
    input [7:0] opl3_status,                           // what the OPL3 returns on #C4 read
    input opl3_wr, input [1:0] opl3_a, input [7:0] opl3_d,   // snoop of OPL3 writes
    input cen_master,                                  // 33.8688 MHz enable from ps_snd_cen
    output [7:0] dout, output dout_en,                 // Z80 read data and drive-enable
    output wave_en,                                    // #7E/#7F claimed (so floppy and others stay out)
    output reg eng_wr, output reg [2:0] eng_port, output reg [7:0] eng_data,  // ps_opl4_pcm write strokes
    output new2);                                      // read-back ports are added in Task 4
  ```
  `wave_en = en && !dos_gate && iorq && (a == 8'h7E || a == 8'h7F)`. `dout_en` is true for `#C4` reads when `en` and `!dos_gate` (status = `opl3_status | {6'b0, ld, busy}` with bits 1:0 replaced) and for wave reads served by Task 4.
- Consumes: `ps_opl4_pcm` write stroke protocol (Task 1: ports 0/2 latch the register, 1/3 write; the tb from PicoSpeccy shows which port numbers carry wave registers, and the wrapper must use those).

- [ ] **Step 1: Write `tb_opl4_bus.cpp`** with: (a) with `en=0` a `#C4` read gives `dout_en=0` and `wave_en=0` for `#7E`/`#7F` (Review Focus 2); with `en=1` and `dos_gate=1` the same (`#7F` stays with the floppy controller); (b) with `en=1`, a wave write to `#7E` then `#7F` before NEW2 produces no `eng_wr` strokes (Review Focus 5); (c) writing `3` to FM bank 1 reg `#05` (`opl3_wr` with `opl3_a=2'b10` then `2'b11`, data `5` then `3`) sets `new2`; afterwards `#7E`=`reg`, `#7F`=`val` produce exactly one latch stroke and one write stroke; (d) after a wave register write `#C4` reads with bit 0 set for 88 `cen_master` ticks then clear; after a memory-data write (`#06`) 28 ticks; an FM bank write (`#C5`/`#C7`) 56 ticks; (e) the OPL3 timer bits in `opl3_status` still appear in bits 7:2 of the `#C4` read.
- [ ] **Step 2:** Run it; expected FAIL.
- [ ] **Step 3: Implement `opl4_bus`**. The BUSY counter loads on the events in Global Constraints and counts `cen_master`; LD is set by memory reads/writes and clears on the memory windows (38/28). Snoop FM writes to detect bank 1 `#05`. Writes to `#7E`/`#7F` are never blocked by BUSY (the chip applies writes during LD, per spec).
- [ ] **Step 4:** Run the tb; all pass. Commit: `opl4: Z80 bus wrapper (decode, status, NEW2, wave writes)`.

### Task 4: Read-back (register 2, memory window, ROM/RAM)

**Files:**
- Modify: `rtl/sound/opl4/opl4_bus.sv`, `sim/opl4/tb_opl4_bus.cpp`

**Interfaces:**
- Consumes: `opl4_ddr` read-back client (`rb_req`, `rb_addr[21:0]`, `rb_data`, `rb_done`).
- Produces: new ports on `opl4_bus`: `output rb_req, output [21:0] rb_addr, input [7:0] rb_data, input rb_done`, plus `input rom_loaded`. Behaviour per the alfishe doc cross-checked with openMSX (trust openMSX): register `#02` reads back `(v & #1F) | #20`; registers `#03`/`#04` mask to 6 bits; register `#06` is the memory window, gated by memory-access mode, auto-incrementing, returning `#FF` when not in memory-access mode; all other wave registers read `#FF`. Reads of the ROM half with `rom_loaded=0`, and any address `>= 0x300000`, return `#FF` with no DDR3 request.

- [ ] **Step 1: Extend the tb**: (a) set `#02=0x11`, address `0x200010`, write bytes `A1 A2 A3` to `#06`, set address back, read three bytes from `#06` and get `A1 A2 A3` (use the `ddr_model.h` backing store through a stub of `opl4_ddr`'s read-back port); (b) `#02` reads back `0x31` after writing `0x11`; (c) address `0x400000` returns `FF`; ROM address with `rom_loaded=0` returns `FF` and `rb_req` never pulses (Review Focus 3); (d) the read holds `dout_en` until `rb_done`, never longer than 64 `clk` after a DDR model latency of 40 clocks (the Z80 must not stall).
- [ ] **Step 2:** Run; expected FAIL.
- [ ] **Step 3:** Implement the read path: on a `#7F` read with the register index at `#06` in memory-access mode, issue `rb_req`, assert the Z80 wait only if the existing core's `wait` mechanism allows it; otherwise return the previous byte and prefetch the next (document the choice in the ledger; VGM players do not read back, so a prefetch with correct auto-increment is acceptable).
- [ ] **Step 4:** Run the tb; all pass. Commit: `opl4: read-back for register 2 and the memory window`.

### Task 5: `opl4` top: engine, DDR, loader, clearing, end-to-end plugin sequence

**Files:**
- Create: `rtl/sound/opl4/opl4.sv`, `sim/opl4/tb_opl4_e2e.cpp`

**Interfaces:**
- Produces:
  ```
  module opl4 #(parameter [31:0] CLK_HZ = 32'd28000000) (   // confirm in Task 6
    input clk, input reset, input en,
    input iorq, input rd_n, input wr_n, input [7:0] a, input [7:0] d_in,
    input dos_gate, input [7:0] opl3_status,
    input opl3_wr, input [1:0] opl3_a, input [7:0] opl3_d,
    output [7:0] dout, output dout_en, output wave_en,
    input ld_act, input ld_wr, input [21:0] ld_addr, input [7:0] ld_data,   // HPS download of the yrw801 (index 0x80)
    output signed [15:0] smp_l, output signed [15:0] smp_r, output smp_stb,
    DDRAM_* ports as in opl4_ddr);
  ```
  Instantiates `ps_snd_cen` (config 0 sent at reset), `ps_opl4_pcm`, `opl4_bus`, `opl4_ddr`. `rom_loaded` is set when a download of index `0x80` completes. While `ld_act` is high, or `en` is low, the engine is held in reset (`rst`) and its output muted. When `en` rises, or at reset, it triggers `clr_start`.

- [ ] **Step 1: Write `tb_opl4_e2e.cpp`** that replays what the plugin does, with the DDR model behind it: set NEW2, upload 4 KB of a synthetic sample through `#03/#04/#05`, `#02=0x11`, `#06` stream (with `#C4` polling before every write as the plugin does), set up one voice from the uploaded data (use the same register sequence as `tb_opl4_pcm`), key it on, and check `smp_stb` pulses at 44.1 kHz ±0.5% and non-zero samples; then raise `ld_act`, download a 2 KB fake ROM at index `0x80` addresses, and check (Review Focus 1) that output goes to zero during the download, `#C4` BUSY is clear afterwards, and the uploaded RAM is still intact; finally toggle `en` low then high and check RAM reads back zero.
- [ ] **Step 2:** Run; expected FAIL.
- [ ] **Step 3:** Implement `opl4`. Mute means force `smp_l/smp_r` to 0 and hold `rst`; the clearer runs after reset deassertion; the engine and the Z80 write path wait for `clr_busy` to fall.
- [ ] **Step 4:** Run tb_e2e plus the earlier tbs; all pass. Commit: `opl4: top module with ROM load, RAM clear and plugin-sequence test`.

### Task 6: Integrate into the core, mixer, OSD, Quartus build

**Files:**
- Modify: `rtl/tsconf.v` (instance near the OPL3 block, `di` mux, new ports), `rtl/sound/mixer.v` (new `OPL4_L/OPL4_R`), `TSConf.sv` (CONF_STR entries, ioctl index decode, `DDRAM_*`, option bit), `files.qip`
- Test: Quartus fit

**Interfaces:**
- Consumes: `opl4` (Task 5). New `tsconf` ports: `loader_cs_rom_moon` (`ioctl_index == 16'h0080`), the `DDRAM_*` set, `cfg_moonsound` (OSD bit).
- `di` priority: `opl_enable && ~rd_n` stays as today; when `opl4.dout_en`, `opl4.dout` replaces the OPL3 status on `#C4` and answers wave reads. `#7F` write/read decode for the floppy controller must be unchanged when `wave_en` is low.

- [ ] **Step 1:** Wire it: instance in `rtl/tsconf.v`; set `CLK_HZ` to the real `fclk` frequency (read it from `pll`/`TSConf.sv` and record it); add `OPL4_L/OPL4_R` to `mixer.v` with the same width handling as `OPL_L/OPL_R` and a level the builder sets so OPL3 and OPL4 balance (record the chosen gain); tie `DDRAM_*` to the `opl4` ports with `DDRAM_CLK = clk_sys` as now; add the OSD entries (a file entry for the wave ROM, following how `loader_cs_rom_gs` and its OSD/`boot1.rom` path are done, and a `MoonSound: Off,On` option, default Off); keep SDRAM2 and other tie-offs unchanged.
- [ ] **Step 2:** Run a MoonSound-off sanity: all earlier tbs pass, then `tools/qbuild.sh . TSConf` detached; poll until done. Expected: build completes, timing met, summary shows ALMs within +4,500 of the 20261123 build's 17,085 and DSP within +10 of 40; compare the fit numbers and record them in the ledger. Revert any `LAST_QUARTUS_VERSION` change.
- [ ] **Step 3:** If timing fails, fix inside the new module first (pipeline stages); do not touch the existing core's timing. Re-run.
- [ ] **Step 4:** Commit: `opl4: integrate MoonSound (ports, DDR3, OSD, mixer)`.

### Task 7: Board verification and docs

**Files:**
- Modify: `README.md` (MoonSound section: OSD options, `boot2.rom`, plugin use, that the ROM is not shipped), `docs/` release note if the repo has one for builds; `~/repo/MiSTer_docs/` (what was learned on the board)

- [ ] **Step 1:** Idle check (`/tmp/CORENAME` is `MENU`), copy the `.rbf` only where the owner agrees (never into `/media/fat/games/TSConf/`), run with a `timeout`, restore `/media/fat/menu.rbf` afterwards. Stop at once if the owner says busy.
- [ ] **Step 2:** Smoke test with MoonSound Off: boot, FM/TurboSound, GS, MT32-pi, both SD slots. Expected: as the 20261123 build.
- [ ] **Step 3:** With MoonSound On and a `yrw801` loaded: play (a) a VGM that uploads its own samples (`0x84`/`0x87` blocks) and (b) a VGM that uses ROM instruments, through the WC VGMPlay plugin. Without the ROM loaded, play (a). The owner judges the sound by ear; capture notes on any wrong instruments, clicks or hangs.
- [ ] **Step 4:** Update the README section and `MiSTer_docs` notes; commit: `docs: MoonSound`.

---

## Self-review notes

- Spec coverage: goals 1-5 map to Tasks 5-6 (ROM load, RAM, DDR3, OSD option), Tasks 3-4 (plugin requirements, read-back), Task 2 (DDR3). Non-goals and anti-goals are covered by the Task 6 build gate and Task 7 smoke test.
- Names used across tasks: `opl4_ddr` client names (`e_*`, `ld_*`, `clr_*`, `rb_*`), `opl4_bus` ports, `opl4` top ports, `rom_loaded`, `wave_en`, `new2` are consistent.
- Left to the builder (as the spec says): DDR3 base address and window, arbiter priorities, read-back wait versus prefetch, OSD wording, mixer level, how BUSY is clocked.
