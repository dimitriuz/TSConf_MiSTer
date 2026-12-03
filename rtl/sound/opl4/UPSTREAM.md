# OPL4 wave engine upstream

Imported from the owner's PicoSpeccy for MiSTer repository
(`MiSTer_pico-speccy`, `fpga/rtl`) at commit
`be41f3ccb0cd5069998fe0c4dd31184c1d7dd649`, including the OPL4 wave fixes of
2026-11-27 (`a3e5e59`). GPL, headers kept.

Files: `ps_opl4_pcm.sv`, `ps_opl4_rom.svh`, `ps_snd_cen.sv`.
`sim/opl4/tb_opl4_pcm.cpp`, `moon-synth.h` and `vectors/opl4.vec` (reference
output of the C++ MoonPcm model) come from the same commit.

Edits for TSConf:
- `ps_opl4_pcm.sv` includes `opl4_map.svh` instead of PicoSpeccy's DDR map.
- `ps_opl4_pcm.sv`: `S_IDLE` also waits for `!m_issue`. Upstream loses every
  second back-to-back reg-6 wave-RAM write when memory has any latency (its
  own bench shows it with `DDR_LAT=10`).
- `tb_opl4_pcm.cpp`: include path, the two DDR window addresses, and the clock
  is `CLK_HZ` (default 84 MHz, TSConf's `clk_sys`).

To update: copy the files again, re-apply the edits, run
`tools/vsim.sh make -C sim/opl4 test`.
