//============================================================================
//
//  PicoSpeccy for MiSTer - sound-chip clock enable (Plan 6, Task 4).
//  Copyright (C) 2026 PicoSpeccy contributors
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================
//
//  One clk pulse every ceil(2^32 / inc) clk cycles: a W-bit phase
//  accumulator, inc added per cycle, the carry out is the enable. inc is the
//  chip's native clock as a 32-bit fraction of clk:
//
//      inc = round(chip_clk_hz * 2^32 / clk_hz)
//
//  The ARM sends the chip clock through config index 0 (Tasks 5-9) as a
//  24-bit value already shifted left by 8, i.e. inc[31:8]; inc[7:0] then
//  adds a fine trim. Chips take this as their cen/clk_en input, so several
//  divide ratios from one clk_sys cost one adder each.
//
//  Not reset: an accumulator initialised to 0 is correct out of a core load
//  (every register in the core powers up 0), and a cen width of one clk
//  cycle is all the jt/ao486 cores need.
//
//============================================================================

module ps_snd_cen #(
    parameter W = 32
) (
    input  wire [W-1:0] inc,
    input  wire         clk,
    output reg          cen
);

reg [W-1:0] acc = {W{1'b0}};
wire [W:0]  sum = {1'b0, acc} + {1'b0, inc};

initial cen = 1'b0;

always @(posedge clk) begin
    acc <= sum[W-1:0];
    cen <= sum[W];
end

endmodule