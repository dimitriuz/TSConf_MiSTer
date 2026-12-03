//============================================================================
//
//  PicoSpeccy for MiSTer - YMF278B (MoonSound) PCM wave slot (Plan 6, Task 9).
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
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//
//============================================================================
//
//  ps_opl4_pcm: the YMF278B wave half of the MoonSound (OPL4) on clk_sys.
//
//  A port of upstream's MoonPcm.cpp (write/recache/loadWave/keyOnOff/
//  clockEnv/fetch/chipStep, new2 mode) to a 24-channel scan engine: one
//  MoonPcm chipStep per output sample. The chip clock is cfg 0, the YMF278B
//  clock (33,868,800 Hz through ps_snd_cen) divided by 768 = 44.1 kHz - the
//  exact grid of the reference vectors (MoonPcm::setRate(44100) keeps m_acc
//  at zero: ticks = 1 per sample, clockEnv's counter = (m_envCounter + 1) >> 1,
//  stepOut = step, and the active channels run in ascending order - the
//  model's ctz walk of m_active.
//
//  The write port carries the chip registers as the fabric's slot strokes:
//  bus port 0/2 latches the register address, bus port 1/3 performs the
//  write (the binder emits the MoonPcm::write hook pairs exactly this way).
//  Port-data strokes queue; the engine pops the queue whenever it is idle,
//  so every write that arrived between two strobes lands BEFORE the next
//  chipStep - the vectors' "w s ..." convention. A full queue drops and sets
//  the sticky f_of; sample enables arriving during a scan or action are
//  banked in pend (the scan defers, the order never changes); a pend
//  overflow would silently lose a chip sample, so it sets f_of too.
//
//  Chip memory (22-bit byte address): below 2 MB is the YRW801 ROM at
//  PS_MOON_ROM, at or above it the 1 MB sample RAM mirror at
//  PS_Q_MOON_RAM + a[19:3] - MoonPcm::memRead's region test and RAM mirror
//  verbatim, including the 22-bit wrap of base + offset and of the wave
//  header address. Reads are single qwords (arbiter client 7) through a
//  per-channel qword cache (19-bit tag) plus one shared "next qword"
//  register: a 16-bit sample straddles a qword only at byte 7, a 12-bit
//  pair only at 6 or 7. The reg-6 byte uploads write the RAM mirror through
//  the same port and invalidate every cache line with that qword's tag (or
//  its 0x100000 mirror); reg-6 writes into the ROM half only feed the
//  model's AM29F016 command decoder, which has no audio-visible state, so
//  the RTL just advances the auto-increment pointer there.
//
//  Bit-exactness notes (each checked against the model line by line):
//   * base = {b0[5:0], b1, b2}, looppos = (b3, b4) << 16, endpos =
//     (uint32)(-(int32)(b5, b6)) << 16 (the 32-bit wrap IS the truncation);
//     header bank: only wave numbers >= 384 read regs[2] bits 4:2, and with
//     a zero bank even those stay in the flat 12 * wave table;
//   * env is ATTENUATION (0 = full level, 0x3FF = off). The two state
//     transitions at the head of clockEnv run every chipStep; the rate
//     clock and the pseudo-reverb jump fire only on an unmasked counter
//     tick; DECAY -> SUSTAIN compares the pre-update env with the 16-bit
//     sustain; the reverb test uses the CLAMPED e in the NON-attack branch
//     and any eg below REVERB (also OFF and SUSTAIN);
//   * the ATTACK update is the model's int identity env -= ceil((env+1)*inc
//     / 16), floored at 0; every other state adds inc and clamps at 0x3FF;
//   * the tl ramp has no eg gate (only the active-channel gate), compares
//     unsigned and adds 19 / subtracts 38 exactly like the uint32 model;
//   * AM takes its level from the unadjusted lfo (gated on amDepth only),
//     PM from (lfo + 0x10000) with the bit-17 inversion; only bits [17:10]
//     are ever read, so lfo is a plain 18-bit wrap; the vibrato step adds
//     ((lv - 64) * pmDepth) >> 7 (arithmetic) with 32-bit wrap;
//   * the sum gate is env <= EG_QUIET && !out1 with the POST-envelope env,
//     post-ramp tl and incremented lfo, exactly chipStep's order; the le/re
//     clamps commute with the pan add because both saturate at 0x3FF;
//   * deactivation eg >= RELEASE && env >= EG_QUIET uses the post-clockEnv
//     state; an inactive channel keeps every register but is not clocked -
//     the model's m_active mask does exactly that;
//   * the pos wrap runs over %= len only when over >= len (a rare long
//     jump, shift-subtract modulo in S_MOD), and endpos == looppos parks pos
//     AT looppos like the model's else branch.
//
//============================================================================

`default_nettype none

`ifndef OPL4_DBG_CH
`define OPL4_DBG_CH 0   // OPL4_SIMDBG: the channel the per-channel traces follow
`endif
module ps_opl4_pcm (
    input  wire         clk,             // clk_sys
    input  wire         reset,

    input  wire         rst,             // slot reset (fabric op 2)

    // chip port strokes (the fabric's registered slot write port): bus port
    // 0/2 latches the register address, bus port 1/3 performs the write
    input  wire         wr,
    input  wire [2:0]   port,
    input  wire [7:0]   addr,            // unused: the stroke pair carries it
    input  wire [7:0]   data,

    input  wire         cfg,
    input  wire [2:0]   cfg_idx,
    input  wire [23:0]  cfg_val,

    // wave memory: single-qword reads, single-byte writes (arbiter client 7)
    output reg          mem_req,
    output reg          mem_we,
    output reg  [28:0]  mem_addr,        // qword address
    output reg  [63:0]  mem_wdata,
    output reg  [7:0]   mem_ben,
    input  wire         mem_grant,
    input  wire         mem_rvalid,
    input  wire [63:0]  mem_rdata,
    input  wire         mem_wready,
    input  wire         mem_done,

    output reg  signed [15:0] smp_l,
    output reg  signed [15:0] smp_r,
    output reg          smp_stb,
    output reg          f_of             // sticky: a queue entry was dropped
);

`include "opl4_map.svh"

localparam int QD = 8;                                    // 256-entry queue

// ---------------------------------------------------------------------------
// chip clock: cfg 0 through ps_snd_cen, divided by 768. 33,868,800 / 768 =
// 44,100 exactly, the grid the reference vectors run on.
// ---------------------------------------------------------------------------
reg [31:0] clk_inc;
// cfg 1: the chip's ROM size in bytes (MoonPcm::setRomPages). Addresses below it
// read the ROM at PS_MOON_ROM; at or above it, the 1 MB RAM mirror. 2 MB is the
// factory yrw801 layout; a file's own 4 MB ROM leaves no RAM (the 22-bit address
// never reaches it, MoonPcm::memRead).
reg [22:0] rom_size = 23'h200000;   // 23 bits: a 4 MB size is bit 22
wire cen;
ps_snd_cen #(.W(32)) u_cen (
    .inc(clk_inc), .clk(clk), .cen(cen));

reg [9:0]  div768;
reg        sample_en;
always @(posedge clk) begin
    if (reset) begin
        div768    <= 10'd0;
        sample_en <= 1'b0;
    end else begin
        sample_en <= 1'b0;
        if (cen) begin
            if (div768 == 10'd767) begin
                div768    <= 10'd0;
                sample_en <= 1'b1;
            end else div768 <= div768 + 10'd1;
        end
    end
end

// ---------------------------------------------------------------------------
// constant tables (tools/gen_opl4_tables.py from MoonPcm.cpp)
// ---------------------------------------------------------------------------
`include "ps_opl4_rom.svh"

// ---------------------------------------------------------------------------
// engine declarations
// ---------------------------------------------------------------------------
localparam [4:0] S_IDLE  = 5'd0,  S_POP  = 5'd1,  S_PTR  = 5'd2,
                 S_HDR0  = 5'd3,  S_HDR0W= 5'd4,  S_HDR1 = 5'd5,
                 S_HDR1W = 5'd6,  S_HDR2 = 5'd7,  S_REC  = 5'd8,
                 S_REC2  = 5'd9,  S_KEY  = 5'd10, S_WB   = 5'd11,
                 S_SCAN  = 5'd12, S_ENV1 = 5'd13, S_ENV2 = 5'd14,
                 S_VOL   = 5'd15, S_FCHW = 5'd16, S_FEX  = 5'd17,
                 S_FEXW  = 5'd18, S_ACC  = 5'd19, S_MOD  = 5'd20,
                 S_WBD   = 5'd21, S_OUT  = 5'd22, S_SMP  = 5'd23,
                 S_ENV0  = 5'd24, S_ENV1B = 5'd25, S_HDRA = 5'd26,
                 S_ENV2B = 5'd27, S_LD0  = 5'd28, S_LD1 = 5'd29,
                 S_RECA  = 5'd30;

reg [4:0]  est;
reg [4:0]  chan;                           // scan channel
reg [6:0]  pend;                           // chip windows banked (saturating)
reg        q_ovf;                          // pend overflow (sticky to f_of)
reg [14:0] envC0;                          // model m_envCounter (low 15 bits)
// Free-running, one count per chip sample, as ymfm's pcm_engine and the chip
// clock it. (MoonPcm::genPcm skips chipStep while no channel is active, so the
// software's counter stops in silence - a host shortcut, not chip behaviour.)
reg signed [21:0] accL, accR;              // 24-channel sums (|sum| < 2^18)
reg        key_act;                        // this write triggers keyOnOff
reg [7:0]  w_addr, w_val;                  // popped queue entry
reg        do_pop;
wire       q_pop;
assign q_pop = do_pop;

// ---------------------------------------------------------------------------
// port stroke queue: an address stroke (bus port 0/2) latches the register,
// a data stroke (port 1/3) queues {register, value}.
// ---------------------------------------------------------------------------
reg  [7:0]  reg_addr;
reg  [15:0] q_mem [0:(1 << QD) - 1];
reg  [QD:0] q_wptr, q_rptr;
wire        is_data = port[0];
wire        q_full  = (q_wptr == {~q_rptr[QD], q_rptr[QD-1:0]});
wire        q_empty = (q_wptr == q_rptr);
wire        q_push  = wr && is_data && !reset;

always @(posedge clk) begin
    if (reset) begin
        q_wptr   <= {(QD+1){1'b0}};
        q_rptr   <= {(QD+1){1'b0}};
        reg_addr <= 8'd0;
        f_of     <= 1'b0;
    end else begin
        if (wr && !is_data) reg_addr <= data;
        if (q_push && !q_full) q_wptr <= q_wptr + 1'b1;
        if (q_pop)             q_rptr <= q_rptr + 1'b1;
        if ((q_push && q_full) || q_ovf) f_of <= 1'b1;
    end
end
always @(posedge clk)
    if (q_push && !q_full) q_mem[q_wptr[QD-1:0]] <= {reg_addr, data};

// ---------------------------------------------------------------------------
// state arrays (register files; the engine reads them through the a_c
// index and stores the b_* shadow row back at action/scan end)
// ---------------------------------------------------------------------------
reg [2047:0] regs;              // chip register file, byte i = i*8 +: 8
                                // (packed: Verilator rejects NBA array
                                // writes in loops, and reset needs one)

function automatic [7:0] rr(input [7:0] i);
    rr = regs[{i, 3'd0} +: 8];
endfunction
task automatic rw(input [7:0] i, input [7:0] v);
    regs[{i, 3'd0} +: 8] <= v;
endtask

reg [21:0] s_base [0:23];
reg [31:0] s_loop [0:23], s_end [0:23], s_pos [0:23], s_step [0:23];
reg [17:0] s_lfo  [0:23];
reg [16:0] s_tl [0:23], s_tlt [0:23];
reg [2:0]  s_eg   [0:23];
reg [9:0]  s_env  [0:23];
reg [5:0]  s_rate0 [0:23], s_rate1 [0:23], s_rate2 [0:23],
           s_rate3 [0:23], s_rate4 [0:23], s_rate5 [0:23];
reg [15:0] s_sust [0:23];
reg        s_act [0:23], s_keyon [0:23], s_out1 [0:23];
reg [1:0]  s_fmt [0:23];
reg [7:0]  s_lstep [0:23];
reg [7:0]  s_amD [0:23], s_pmD [0:23];
reg [9:0]  s_panL [0:23], s_panR [0:23];

// qword caches: one line per channel + one shared "next qword" register
reg [23:0]   c_valid;
reg [18:0] c_tag [0:23];
reg [63:0] c_data [0:23];
reg        x_valid;
reg [18:0] x_tag;
reg [63:0] x_data;

// scan/action shadow row
reg [4:0]  a_c;
reg [21:0] b_base;
reg [31:0] b_loop, b_end, b_pos, b_step;
reg [17:0] b_lfo;
reg [16:0] b_tl, b_tlt;
reg [2:0]  b_eg;
reg [9:0]  b_env;
reg [5:0]  b_rate [0:5];
reg [15:0] b_sust;
reg        b_act, b_keyon, b_out1;
reg [1:0]  b_fmt;
reg [7:0]  b_lstep, b_amD, b_pmD;
reg [9:0]  b_panL, b_panR;

// staged shadow-load row (S_LD0 catches the 24:1 mux, S_LD1 fans it out)
reg [21:0] g_base;
reg [31:0] g_loop, g_end, g_pos, g_step;
reg [17:0] g_lfo;
reg [16:0] g_tl, g_tlt;
reg [2:0]  g_eg;
reg [9:0]  g_env;
reg [5:0]  g_rate [0:5];
reg [15:0] g_sust;
reg        g_act, g_keyon, g_out1;
reg [1:0]  g_fmt;
reg [7:0]  g_lstep, g_amD, g_pmD;
reg [9:0]  g_panL, g_panR;
reg [4:0]  l_sel;                    // staged load source channel
reg [4:0]  l_ret;                    // staged load return state

// staged key-on register view (S_RECA catches the 24:1 rr() mux)
reg [7:0] q_c20, q_c38, q_c50, q_c68, q_c80, q_c98, q_cB0, q_cC8, q_cE0;
reg [63:0] q_hdr0, q_hdr1;              // staged header qwords (HDR1 cut)
reg [32:0] q_np, q_ov;                  // staged pos+step and overflow
reg [14:0] p_mixL, p_mixR;              // staged reg-F9 mix factors (SMP)

// ENV1 -> ENV2 -> VOL -> ACC pipeline registers
reg [2:0]  p_t2;
reg        p_gate;
reg [3:0]  p_inc;                    // ENV1: clockEnv increment
reg [2:0]  q_t2;                     // ENV0: transitioned eg state
reg [5:0]  q_rate;                   // ENV0: rate selector of q_t2
reg [13:0] p_atk;                    // ENV1B: rounded attack product
reg [9:0]  p_oth;                    // ENV1B: clamped other-state sum
reg [21:0] p_foff;                   // ENV2: fetch offset (addr stage 1)
reg [21:0] p_a0;                     // ENV2B: fetch byte address
reg        p_need1;                  // ENV2B: sample straddles the qword
reg [21:0] p_nh;                     // HDRA: loadWave header address
reg [17:0] p_lfo;
reg [16:0] p_tl;
reg [9:0]  e_envA;                          // env after the clockEnv update
reg [2:0]  e_egA;
reg [9:0]  p_le, p_re;                      // clamped attenuations, ENV2
reg        p_sum;                           // sum gate, ENV2
reg [31:0] p_step;                          // vibrato-adjusted step, ENV2
reg signed [17:0] p_pm;                   // vibrato product, ENV2 (cut)
reg [12:0] v_volL, v_volR;                  // VOL

// rare position-wrap modulo (over >= len)
reg [33:0] m_r;                            // shift-subtract remainder
reg [32:0] m_d;                            // len (endpos - looppos)
reg [32:0] m_s;                            // over, shifted in one bit/cycle
reg [5:0]  m_n;                            // bits consumed, 0..32
wire [33:0] m_x  = {m_r[32:0], m_s[32]};   // remainder < len -> < 2*len,
wire [33:0] m_mx = (m_x >= {1'b0, m_d}) ? (m_x - {1'b0, m_d}) : m_x;

// memory mini-FSM (one single-qword transaction, req until done)
reg        mst;                            // 0 idle, 1 hold
reg        m_tgt;                          // 0 -> c_data[a_c], 1 -> x_data
reg [18:0] m_tag;
reg        m_issue;
reg        m_fin;                           // done pulse from the last txn
reg [21:0] iss_a;                          // issue payload, captured at the
reg        iss_we, iss_tgt;                // issuing cycle: the FSM reads it
reg [7:0]  iss_ben, iss_wd;                // one cycle later, when est has
reg [18:0] iss_tag;                        // already moved on

// ---------------------------------------------------------------------------
// popped-write dispatch (MoonPcm::write)
// ---------------------------------------------------------------------------
function automatic [4:0] ch_of(input [7:0] r);
    reg [8:0] x;
    begin
        x = {1'b0, r} - 9'd8;
        if (!x[8]) begin
            // ten banks of 24 from 0x08; the last (0xE0-0xF7, AM depth) is
            // at offset 216 - without it those writes named channels 24-47
            // and never recached the channel they belong to.
            if      (x >= 9'd216) x = x - 9'd216;
            else if (x >= 9'd192) x = x - 9'd192;
            else if (x >= 9'd168) x = x - 9'd168;
            else if (x >= 9'd144) x = x - 9'd144;
            else if (x >= 9'd120) x = x - 9'd120;
            else if (x >= 9'd96)  x = x - 9'd96;
            else if (x >= 9'd72)  x = x - 9'd72;
            else if (x >= 9'd48)  x = x - 9'd48;
            else if (x >= 9'd24)  x = x - 9'd24;
        end
        ch_of = x[4:0];
    end
endfunction

wire [7:0]  r02 = rr(8'h02);
wire        is_memw = (w_addr == 8'h06) && r02[0];
wire        do_load = (w_addr >= 8'h08) && (w_addr < 8'h20);
wire        do_key  = (w_addr >= 8'h68) && (w_addr < 8'h80);

// reg 3/4/5 auto-increment pointer (memAutoInc)
wire [7:0]  r03 = rr(8'h03), r04 = rr(8'h04), r05 = rr(8'h05);
wire [21:0] ptr_a = {r03[5:0], r04, r05};
wire [21:0] ptr_n = ptr_a + 22'd1;

// reg-6 RAM write: invalidate every cached qword with that byte's tag
function automatic [23:0] ptr_inv_mask(input [18:0] t);
    reg [23:0] msk;
    integer    k;
    begin
        msk = 24'd0;
        for (k = 0; k < 24; k = k + 1)
            if (c_valid[k] && c_tag[k] == t) msk[k] = 1'b1;
        ptr_inv_mask = msk;
    end
endfunction

// ---------------------------------------------------------------------------
// live register view for channel a_c
// ---------------------------------------------------------------------------
wire [7:0] c08 = rr({3'd0, a_c} + 8'd8);
wire [7:0] c20 = rr({3'd0, a_c} + 8'd32);
wire [7:0] c38 = rr({3'd0, a_c} + 8'd56);
wire [7:0] c50 = rr({3'd0, a_c} + 8'd80);
wire [7:0] c68 = rr({3'd0, a_c} + 8'd104);
wire [7:0] c80 = rr({3'd0, a_c} + 8'd128);
wire [7:0] c98 = rr({3'd0, a_c} + 8'd152);
wire [7:0] cB0 = rr({3'd0, a_c} + 8'd176);
wire [7:0] cC8 = rr({3'd0, a_c} + 8'd200);
wire [7:0] cE0 = rr({3'd0, a_c} + 8'd224);

// ---------------------------------------------------------------------------
// loadWave cone: wave number, header address, parsed header
// ---------------------------------------------------------------------------
wire [8:0]  n_wav  = {c20[0], c08};
wire [2:0]  n_bank = (n_wav >= 9'd384) ? r02[4:2] : 3'd0;
wire [21:0] n_hdr  = (n_wav >= 9'd384 && n_bank != 3'd0)
                     ? ((22'(n_bank) << 19) +
                        22'({13'd0, (n_wav - 9'd384)} * 22'd12))
                     : 22'({13'd0, n_wav} * 22'd12);
// The 105 MHz cut registers n_hdr into p_nh in S_HDRA (inserted between
// POP and HDR0) so the rr() channel mux and the *12/bank adders stop at a
// flop before the HDR0 compare and the issue select that reach iss_a.
// Regs 08/20/02 are final from POP on (the POP write lands on the same
// edge, HDR2's rw comes later), so p_nh equals n_hdr at every consumer.
wire [3:0]  n_off  = {1'b0, p_nh[2], 2'd0};    // header lane: 0 or 4

// the twelve header bytes ride in qwords {c_data[a_c] (q0), x_data (q1)}
wire [63:0] hdr_q0 = q_hdr0;
wire [63:0] hdr_q1 = q_hdr1;
function automatic [7:0] hb_of(input [3:0] jx);
    reg [4:0] k;
    begin
        k = {1'b0, n_off} + {1'b0, jx};
        hb_of = k[3] ? hdr_q1[{k[2:0], 3'd0} +: 8]
                     : hdr_q0[{k[2:0], 3'd0} +: 8];
    end
endfunction
wire [7:0] hbb0 = hb_of(4'd0), hbb1 = hb_of(4'd1), hbb2 = hb_of(4'd2);
wire [7:0] hbb3 = hb_of(4'd3), hbb4 = hb_of(4'd4), hbb5 = hb_of(4'd5);
wire [7:0] hbb6 = hb_of(4'd6), hb7  = hb_of(4'd7), hb8  = hb_of(4'd8);
wire [7:0] hb9  = hb_of(4'd9), hb10 = hb_of(4'd10), hb11 = hb_of(4'd11);
wire [1:0]  n_fmt  = hbb0[7:6];
wire [21:0] n_base = {hbb0[5:0], hbb1, hbb2};
wire [31:0] n_loop = {hbb3, hbb4, 16'd0};
wire [31:0] n_end  = (32'd0 - {16'd0, hbb5, hbb6}) << 16;

// ---------------------------------------------------------------------------
// recache cone (k_* from the S_RECA-staged q_* bytes; damp override at
// REC2). The 105 MHz cut terminates the rr() 24:1 read in S_RECA, so the
// rate-correction/step adders below start at q_* flops, not at the mux.
// ---------------------------------------------------------------------------
// The octave is a signed nibble (-8..7): MoonPcm::recache's
// (int8_t)(r38 & 0xF0) >> 4. Zero-extending it made every negative octave
// +16 in the rate correction (corr = (oct + RC) * 2 + fnum9), so those
// notes decayed and released far too fast.
wire signed [8:0] k_oct  = $signed({{5{q_c38[7]}}, q_c38[7:4]});
wire [9:0]        k_fnum = {q_c38[2:0], q_c20[7:1]};
wire [16:0]       k_tlt  = {q_c50[7:1], 10'd0};

wire [4:0]  k_sl0  = {1'b0, q_cB0[7:4]};
wire [4:0]  k_sl1  = k_sl0 | ((k_sl0 + 5'd1) & 5'd16);
wire [15:0] k_sust = {11'd0, k_sl1} << 5;

wire signed [8:0] k_corr = (q_cC8[7:4] == 4'd15) ? 9'sd0
                           : ((k_oct + $signed({5'd0, q_cC8[7:4]})) <<< 1) +
                             $signed({8'd0, k_fnum[9]});

function automatic [5:0] eff_f(input [3:0] r, input signed [8:0] corr);
    reg signed [9:0] v;
    begin
        if      (r == 4'd0)  eff_f = 6'd0;
        else if (r == 4'd15) eff_f = 6'd63;
        else begin
            v = ($signed({6'd0, r}) <<< 2) + corr;
            eff_f = (v > 10'sd63) ? 6'd63 : ((v < 0) ? 6'd0 : v[5:0]);
        end
    end
endfunction

// step = ((0x400 | fnum) << (oct + 7)) >> 2, or ((v >> 1) >> 2) at oct < 0
wire [10:0] k_v0  = 11'h400 | {1'b0, k_fnum};
wire [3:0]  k_sh  = {q_c38[7:4]} + 4'd7;             // (oct + 7) mod 16
wire [31:0] k_v1  = (k_oct < -9'sd7) ? {21'd0, (k_v0 >> 1)}
                                : {21'd0, k_v0} << k_sh;
wire [31:0] k_step = k_v1 >> 2;

wire [3:0]  k_pan  = q_c68[3:0];
wire [9:0]  k_panL = !k_pan[3] ? ((k_pan[2:0] == 3'd7) ? 10'h3FF :
                                  {2'd0, k_pan[2:0], 5'd0})
                 : (k_pan[2:0] == 3'd0) ? 10'h3FF : 10'd0;
wire [9:0]  k_panR = !k_pan[3] ? 10'd0
                 : (k_pan[2:0] == 3'd0) ? 10'h3FF
                 : (k_pan[2:0] == 3'd1) ? 10'h3FF :
                   {1'd0, (4'd8 - {1'b0, k_pan[2:0]}), 5'd0};

wire [5:0] k_fA = eff_f(q_c98[7:4], k_corr);
wire [5:0] k_fD = eff_f(q_c98[3:0],  k_corr);
wire [5:0] k_fS = eff_f(q_cB0[3:0],  k_corr);
wire [5:0] k_fR = eff_f(q_cC8[3:0],  k_corr);

// REC stage registers (the damp override then applies from these)
reg [31:0] k_r_step;
reg [16:0] k_r_tlt;
reg        k_r_direct;
reg [9:0]  k_r_panL, k_r_panR;
reg        k_r_out1;
reg [7:0]  k_r_lstep, k_r_amD, k_r_pmD;
reg [15:0] k_r_sust;
reg [5:0]  k_r_fA, k_r_fD, k_r_fS, k_r_fR;
reg        k_r_damp;

// ---------------------------------------------------------------------------
// scan envelope cones. The 105 MHz closure cut sits at the rate selector:
// the clockEnv transitions and the 6:1 b_rate mux run in S_ENV0 and land in
// q_t2/q_rate (b_eg/b_env/b_sust/b_rate and envC0 are stable for the whole
// ENV0..ENV2 sequence, so only latency moves, never a value), ENV1 derives
// the shift and table word from the registered rate and latches p_t2/
// p_gate/p_inc, and ENV2's attack add is the only consumer of p_inc.
// ---------------------------------------------------------------------------
// the two unconditional transitions at the head of clockEnv run first in
// the model, and everything below reads the TRANSITIONED state (ENV0 cycle)
wire [2:0] eg_t1 = (b_eg == 3'd1 && b_env == 10'd0) ? 3'd2 : b_eg;
wire       eg_ds = (eg_t1 == 3'd2) && ({6'd0, b_env} >= b_sust);
wire [2:0] eg_t2 = eg_ds ? 3'd3 : eg_t1;
wire [5:0] eg_rate0 = b_rate[eg_t2];

// ENV1 cycle: rate-clock shift and increment table from the registered rate
wire [3:0]  eg_rs   = q_rate[5:2];
wire [14:0] eg_cnt  = (envC0 + 15'd1) >> 1;

wire [3:0]  eg_rsc  = (eg_rs > 4'd11) ? 4'd11 : eg_rs;
wire [11:0] eg_msk  = (12'd1 << (12'd11 - {8'd0, eg_rsc})) - 12'd1;
wire        eg_gate = (eg_cnt[10:0] & eg_msk[10:0]) == 11'd0;
wire [3:0]  eg_ish  = eg_rs > 4'd11 ? 4'd0 : (4'd11 - eg_rs);
wire [14:0] eg_sr   = eg_cnt >> eg_ish;
wire [2:0]  eg_idx  = eg_sr[2:0];
wire [31:0] eg_inw  = inc_tab(q_rate);
wire [3:0]  eg_inc  = eg_inw[{eg_idx, 2'd0} +: 4];

// attack/other-state envelope values. The 105 MHz cut registers the rounded
// attack product and the clamped other-state sum in S_ENV1B, so ENV2's
// compare chain (atk_e/env_upd/rev_go/e_envA_nx) starts at a flop rather
// than at the DSP multiply. atk_a/oth_s are S_ENV1B cones off p_inc.
wire [13:0] atk_a = ({4'd0, b_env} + 14'd1) * {10'd0, p_inc};
wire [10:0] oth_s = {1'b0, b_env} + {7'd0, p_inc};
wire [14:0] atk_c = {1'b0, p_atk};
wire [9:0]  atk_e = ({5'd0, b_env} >= atk_c) ? b_env - p_atk[9:0] : 10'd0;
wire [9:0]  oth_c = p_oth;

// tl ramp (ENV1; unsigned like the model's uint32, no eg gate)
wire [17:0] tr_up = {1'b0, b_tl} + 18'd19;
wire [17:0] tr_dn = {1'b0, b_tlt} + 18'd38;
wire [16:0] tl_ramp = (b_tl < b_tlt)
                      ? ((tr_up > {1'b0, b_tlt}) ? b_tlt : tr_up[16:0])
                      : (({1'b0, b_tl} > tr_dn) ? (b_tl - 17'd38) : b_tlt);

// ---------------------------------------------------------------------------
// ENV2 cones (from the ENV1 registers p_*): envelope apply + reverb, the
// AM/TL/pan levels, vibrato, and the position wrap arithmetic
// ---------------------------------------------------------------------------
wire [9:0]  env_upd = (p_t2 == 3'd1) ? atk_e : oth_c;
wire        rev_go  = (env_upd >= 10'hC0) && (p_t2 != 3'd5) &&
                      (p_t2 != 3'd1) && c38[3];
wire [9:0]  e_envA_nx = p_gate ? env_upd : b_env;
wire [2:0]  e_egA_nx  = (p_gate && rev_go) ? 3'd5 : p_t2;

wire        amd_on = (b_amD != 8'd0);
wire [6:0]  lv_am  = p_lfo[17] ? ~p_lfo[16:10] : p_lfo[16:10];
wire [16:0] am_m   = ({1'd0, lv_am} * {1'b0, b_amD}) >> 7;
wire [10:0] am_ad  = amd_on ? {4'd0, am_m[6:0]} : 11'd0;
wire [11:0] eff_l  = {1'b0, e_envA_nx} + am_ad + {2'd0, p_tl[16:8]};
wire [10:0] eff_q  = (eff_l > 12'd1023) ? 11'h3FF : eff_l[10:0];
wire [11:0] le_l   = {1'b0, eff_q[9:0]} + {2'd0, b_panL};
wire [11:0] re_l   = {1'b0, eff_q[9:0]} + {2'd0, b_panR};
wire [9:0]  le_q   = (le_l > 12'd1023) ? 10'h3FF : le_l[9:0];
wire [9:0]  re_q   = (re_l > 12'd1023) ? 10'h3FF : re_l[9:0];
wire        sum_q  = (e_envA_nx <= 10'h200) && !b_out1;

wire [17:0] pm_ls  = p_lfo + 18'h10000;
wire [6:0]  lv_pm  = pm_ls[17] ? ~pm_ls[16:10] : pm_ls[16:10];
wire signed [17:0] pm_dl = (($signed({10'd0, lv_pm}) - 18'sd64) *
                            $signed({10'd0, b_pmD})) >>> 7;

// pos wrap arithmetic (PRE-update b_pos, the registered vibrato step).
// 105 MHz cut: S_ENV2B registers the position sum (one adder) and S_SMP
// the loop overshoot (one subtract off q_np); the ACC wrap branch reads
// the staged values - b_pos/p_step/b_end are stable ENV2B..ACC, so they
// equal the combinational ones the old ACC cone computed in three adds.
wire [32:0] np_c   = {1'b0, b_pos} + {1'b0, p_step};   // staged in ENV2B
wire        np_ge  = (q_np >= {1'b0, b_end});
wire [32:0] over_c = q_ov;
wire [32:0] len_c  = {1'b0, b_end} - {1'b0, b_loop};
wire        ovr_ge = (over_c >= len_c);
wire        wrap_c = np_ge && (b_end > b_loop);
wire        mod_c  = wrap_c && ovr_ge;
wire [31:0] pos_c  = !np_ge ? q_np[31:0]
                   : wrap_c ? (b_loop + over_c[31:0])
                            : b_loop;

// fetch geometry from the PRE-update b_pos. Two-stage 105 MHz cut:
// S_ENV2 registers the format offset p_foff (cone: the *3 adder only),
// S_ENV2B the byte address p_a0 (cone: one base add) and p_need1 (a
// 3-bit wrap add off p_foff); the cache-hit compares read p_a0 in the
// VOL/FEX cycles, where only the +1 tag add precedes the branch.
// b_pos/b_base/a_c and the cache rows are stable ENV2..FEX, so every
// registered value equals the combinational one at its consumer.
wire [15:0] p16    = b_pos[31:16];
wire        pk12   = (b_fmt == 2'd1) || (b_fmt == 2'd3);
wire        p_odd  = pk12 && p16[0];
wire [21:0] f_off  = (b_fmt == 2'd0) ? {6'd0, p16}
                   : (b_fmt == 2'd2) ? {5'd0, p16, 1'b0}
                   : {7'd0, p16[15:1]} * 22'd3;
wire [21:0] f_a0   = b_base + p_foff;
wire [18:0] f_t0   = p_a0[21:3];
wire [18:0] f_t1   = f_t0 + 19'd1;
wire [1:0]  f_last = (b_fmt == 2'd0) ? 2'd0
                   : p_odd           ? 2'd2 : 2'd1;
wire [3:0]  fn3    = {1'b0, b_base[2:0]} + p_foff[2:0];
wire [4:0]  fn5    = {2'd0, fn3[2:0]} + {3'd0, f_last};
wire [3:0]  f_i1   = f_i0 + 4'd1;
wire [3:0]  f_i2   = f_i0 + 4'd2;

wire        f_qhit = c_valid[a_c] && (c_tag[a_c] == f_t0);
wire        f_xhit = x_valid && (x_tag == f_t1);
// Lane base is always byte a itself: the odd-12-bit formula indexes the
// shared triplet via f_b1/f_b2 (MoonPcm uses s[1], s[2] from the same base).
wire [3:0]  f_i0   = {1'b0, p_a0[2:0]};
wire [63:0] f_q    = c_data[a_c];
wire [7:0]  f_b0 = f_i0[3] ? x_data[{f_i0[2:0], 3'd0} +: 8]
                           : f_q   [{f_i0[2:0], 3'd0} +: 8];
wire [7:0]  f_b1 = f_i1[3] ? x_data[{f_i1[2:0], 3'd0} +: 8]
                           : f_q   [{f_i1[2:0], 3'd0} +: 8];
wire [7:0]  f_b2 = f_i2[3] ? x_data[{f_i2[2:0], 3'd0} +: 8]
                           : f_q   [{f_i2[2:0], 3'd0} +: 8];

// int16 sample per format (MoonPcm::fetch verbatim)
wire [15:0] f_v16 = (b_fmt == 2'd0) ? {f_b0, 8'd0}
                  : (b_fmt == 2'd2) ? {f_b0, f_b1}
                  : p_odd           ? {f_b2, f_b1[7:4], 4'd0}
                                    : {f_b0, f_b1[3:0], 4'd0};
wire signed [16:0] f_smp = {f_v16[15], f_v16};
// vol x sample products, widened by the wire declaration (a bare vol*smp
// inside the shift truncates to 17 bits).
// Pipeline register: the fetched sample is captured one cycle before it is
// summed (S_SMP), so the 24:1 cache read + f_v16 assembly do not feed the
// vol x sample multiplier and its accumulator add in the same 105 MHz
// cycle. Values are unchanged: a_c, b_pos and the cache row are stable from
// fetch-done to accumulate. prodL/prodR now multiply the registered sample.
reg signed [16:0] r_smp;
wire signed [33:0] prodL = $signed({4'd0, v_volL}) * r_smp;
wire signed [33:0] prodR = $signed({4'd0, v_volR}) * r_smp;
wire signed [33:0] conL34 = prodL >>> 15;
wire signed [33:0] conR34 = prodR >>> 15;
wire signed [21:0] conL  = conL34[21:0];
wire signed [21:0] conR  = conR34[21:0];

// ---------------------------------------------------------------------------
// volume: attToVol(le << 2) = kPow[{le[5:0],2}] >> (le >> 6)
// ---------------------------------------------------------------------------
function automatic [12:0] vol_for(input [9:0] le);
    reg [15:0] vp;
    begin
        vp = pow_tab({le[5:0], 2'd0}) >> le[9:6];
        vol_for = vp[12:0];
    end
endfunction

// ---------------------------------------------------------------------------
// mix / output stage (S_OUT): clamp16((sl * pcmFL) >> 12), the model's int32
// multiply truncating to 32 bits before the shift
// ---------------------------------------------------------------------------
wire [7:0]  rf9 = rr(8'hF9);
wire [14:0] pcmFL = p_mixL;             // staged in S_SMP (105 MHz cut)
wire [14:0] pcmFR = p_mixR;
wire signed [36:0] mxL = $signed({{15{accL[21]}}, accL}) *
                         $signed({20'd0, pcmFL});
wire signed [36:0] mxR = $signed({{15{accR[21]}}, accR}) *
                         $signed({20'd0, pcmFR});
wire signed [31:0] shL = $signed(mxL[31:0]) >>> 12;
wire signed [31:0] shR = $signed(mxR[31:0]) >>> 12;
wire signed [15:0] outL = (shL > 32'sd32767)  ? 16'sd32767 :
                          (shL < -32'sd32768) ? -16'sd32768 : shL[15:0];
wire signed [15:0] outR = (shR > 32'sd32767)  ? 16'sd32767 :
                          (shR < -32'sd32768) ? -16'sd32768 : shR[15:0];

// ---------------------------------------------------------------------------
// memory request composition (qword address; the RAM mirror drops bit 20)
// ---------------------------------------------------------------------------
function automatic [28:0] ddr_of(input [21:0] a, input [22:0] rs);
    begin
        ddr_of = ({1'b0, a} >= rs) ? (29'(PS_Q_MOON_RAM) + {12'd0, a[19:3]})
                           : (29'(PS_Q_MOON_ROM) + {10'd0, a[21:3]});
    end
endfunction


// ---------------------------------------------------------------------------
// row initialisation (reset / op-2): the model's reset() state as fixed up
// by the zero-register recache() pass: eg RELEASE, env 0x3FF, tl 0x7F<<10
// with tlTarget 0, step 0x8000, lfoStep kLfoSteps[0] = 1, rate[REVERB] = 5.
// ---------------------------------------------------------------------------
integer j;

task automatic init_rows;
    begin
        c_valid  <= 24'd0;
        for (j = 0; j < 24; j = j + 1) begin
            c_tag[j]   <= 19'd0;
            c_data[j]  <= 64'd0;
            s_eg[j]    <= 3'd4;
            s_env[j]   <= 10'h3FF;
            s_tl[j]    <= 17'h1FC00;
            s_tlt[j]   <= 17'd0;
            s_base[j]  <= 22'd0;
            s_loop[j]  <= 32'd0;
            s_end[j]   <= 32'd0;
            s_pos[j]   <= 32'd0;
            s_step[j]  <= 32'h8000;
            s_lfo[j]   <= 18'd0;
            s_sust[j]  <= 16'd0;
            s_act[j]   <= 1'b0;
            s_keyon[j] <= 1'b0;
            s_out1[j]  <= 1'b0;
            s_fmt[j]   <= 2'd0;
            s_lstep[j] <= 8'd1;
            s_amD[j]   <= 8'd0;
            s_pmD[j]   <= 8'd0;
            s_panL[j]  <= 10'd0;
            s_panR[j]  <= 10'd0;
            s_rate0[j] <= 6'd0;
            s_rate1[j] <= 6'd0;
            s_rate2[j] <= 6'd0;
            s_rate3[j] <= 6'd0;
            s_rate4[j] <= 6'd0;
            s_rate5[j] <= 6'd5;
        end
    end
endtask

task automatic grab_row(input [4:0] c);    // S_LD0: 24:1 mux -> g_*
    begin
        g_base   <= s_base[c];
        g_loop   <= s_loop[c];
        g_end    <= s_end[c];
        g_pos    <= s_pos[c];
        g_step   <= s_step[c];
        g_lfo    <= s_lfo[c];
        g_tl     <= s_tl[c];
        g_tlt    <= s_tlt[c];
        g_eg     <= s_eg[c];
        g_env    <= s_env[c];
        g_sust   <= s_sust[c];
        g_act    <= s_act[c];
        g_keyon  <= s_keyon[c];
        g_out1   <= s_out1[c];
        g_fmt    <= s_fmt[c];
        g_lstep  <= s_lstep[c];
        g_amD    <= s_amD[c];
        g_pmD    <= s_pmD[c];
        g_panL   <= s_panL[c];
        g_panR   <= s_panR[c];
        g_rate[0]<= s_rate0[c];
        g_rate[1]<= s_rate1[c];
        g_rate[2]<= s_rate2[c];
        g_rate[3]<= s_rate3[c];
        g_rate[4]<= s_rate4[c];
        g_rate[5]<= s_rate5[c];
    end
endtask

task automatic load_row;                  // S_LD1: g_* -> b_*, one level
    begin
        b_base   <= g_base;
        b_loop   <= g_loop;
        b_end    <= g_end;
        b_pos    <= g_pos;
        b_step   <= g_step;
        b_lfo    <= g_lfo;
        b_tl     <= g_tl;
        b_tlt    <= g_tlt;
        b_eg     <= g_eg;
        b_env    <= g_env;
        b_sust   <= g_sust;
        b_act    <= g_act;
        b_keyon  <= g_keyon;
        b_out1   <= g_out1;
        b_fmt    <= g_fmt;
        b_lstep  <= g_lstep;
        b_amD    <= g_amD;
        b_pmD    <= g_pmD;
        b_panL   <= g_panL;
        b_panR   <= g_panR;
        b_rate[0]<= g_rate[0];
        b_rate[1]<= g_rate[1];
        b_rate[2]<= g_rate[2];
        b_rate[3]<= g_rate[3];
        b_rate[4]<= g_rate[4];
        b_rate[5]<= g_rate[5];
    end
endtask

// issue one single-qword transaction; payload registered so the issuing
// state can move on before the arbiter sees the request
task automatic issue_mem(input [21:0] a, input we, input tgt,
                         input [18:0] tag, input [7:0] ben);
    begin
        iss_a   <= a;
        iss_we  <= we;
        iss_tgt <= tgt;
        iss_tag <= tag;
        iss_ben <= ben;
        iss_wd  <= w_val;
        m_issue <= 1'b1;
        m_fin   <= 1'b0;
    end
endtask

// ---------------------------------------------------------------------------
// main process
// ---------------------------------------------------------------------------
always @(posedge clk) begin
    if (reset) begin
        est     <= S_IDLE;
        mst     <= 1'b0;
        m_fin   <= 1'b0;
        chan    <= 5'd0;
        pend    <= 7'd0;
        q_ovf   <= 1'b0;
        envC0   <= 15'd0;
        a_c     <= 5'd0;
        accL    <= 22'sd0;
        accR    <= 22'sd0;
        x_valid <= 1'b0;
        x_tag   <= 19'd0;
        x_data  <= 64'd0;
        mem_req <= 1'b0;
        mem_we  <= 1'b0;
        mem_addr<= 29'd0;
        mem_wdata <= 64'd0;
        mem_ben <= 8'd0;
        smp_l   <= 16'sd0;
        smp_r   <= 16'sd0;
        p_mixL  <= pcm_mix_tab(3'd0);   // regs power up with reg F9 = 0
        p_mixR  <= pcm_mix_tab(3'd0);
        smp_stb <= 1'b0;
        do_pop  <= 1'b0;
        key_act <= 1'b0;
        m_issue <= 1'b0;
        m_tgt   <= 1'b0;
        m_tag   <= 19'd0;
        e_envA  <= 10'd0;
        e_egA   <= 3'd0;
        p_gate  <= 1'b0;
        p_t2    <= 3'd0;
        p_inc     <= 4'd0;
        q_t2      <= 3'd0;
        q_rate    <= 6'd0;
        p_atk   <= 14'd0;
        p_oth   <= 10'd0;
        p_foff  <= 22'd0;
        p_a0    <= 22'd0;
        p_need1 <= 1'b0;
        p_nh    <= 22'd0;
        p_lfo   <= 18'd0;
        p_tl    <= 17'd0;
        p_le    <= 10'd0;
        p_re    <= 10'd0;
        p_sum   <= 1'b0;
        p_step  <= 32'd0;
        p_pm    <= 18'sd0;
        v_volL  <= 13'd0;
        v_volR  <= 13'd0;
        r_smp     <= 17'sd0;
        k_r_step<= 32'd0;
        k_r_direct <= 1'b0;
        w_addr  <= 8'd0;
        w_val   <= 8'd0;
        b_rate[0] <= 6'd0;
        b_rate[1] <= 6'd0;
        b_rate[2] <= 6'd0;
        b_rate[3] <= 6'd0;
        b_rate[4] <= 6'd0;
        b_rate[5] <= 6'd5;
        regs <= { {7{8'h00}}, 8'h1B, {248{8'h00}} };
        init_rows;
    end else if (rst) begin
        // model reset(): the register file, the channels and the counters.
        // The write queue and the memory FSM survive (op 2 never overtakes
        // its own ring order, and the binder resets before any new write).
        regs <= { {7{8'h00}}, 8'h1B, {248{8'h00}} };
        init_rows;
        x_valid <= 1'b0;
        pend    <= 7'd0;
        envC0   <= 15'd0;
        accL    <= 22'sd0;
        accR    <= 22'sd0;
        est     <= S_IDLE;
        m_issue <= 1'b0;
        m_fin   <= 1'b0;
    end else begin
        do_pop  <= 1'b0;
        m_issue <= 1'b0;
        smp_stb <= 1'b0;

        // cfg 0: the chip clock increment, {value, 8'd0} as in ps_snd_sn
        if (cfg && cfg_idx == 3'd0) clk_inc <= {cfg_val, 8'd0};
        if (cfg && cfg_idx == 3'd1) rom_size <= cfg_val[22:0];

        // bank chip-sample enables; the scan catches up in order
        if (sample_en) begin
            if (pend == 7'd0)        pend <= 7'd1;
            else if (pend == 7'd127) q_ovf <= 1'b1;
            else                     pend <= pend + 7'd1;
        end

        // ------------------------------------------------------------------
        // memory mini-FSM: req until done, rvalid captures the one beat
        // ------------------------------------------------------------------
        if (!mst) begin
            if (m_issue) begin
                mem_req   <= 1'b1;
                mem_we    <= iss_we;
                mem_addr  <= ddr_of(iss_a, rom_size);
                mem_wdata <= {8{iss_wd}};
                mem_ben   <= iss_we ? iss_ben : 8'hFF;
                m_tgt     <= iss_tgt;
                m_tag     <= iss_tag;
                mst       <= 1'b1;
                m_fin     <= 1'b0;
            end
        end else begin
            if (mem_rvalid && !mem_we) begin
                if (!m_tgt) begin
                    c_data[a_c]  <= mem_rdata;
                    c_tag[a_c]   <= m_tag;
                    c_valid[a_c] <= 1'b1;
                end else begin
                    x_data  <= mem_rdata;
                    x_tag   <= m_tag;
                    x_valid <= 1'b1;
                end
            end
            if (mem_done) begin
                mem_req <= 1'b0;
                mst     <= 1'b0;
                m_fin   <= 1'b1;
            end
        end

        // ------------------------------------------------------------------
        case (est)
        // ------------------------------------------------------------------
        S_IDLE: begin
            // m_issue: a write issued by S_PTR reaches the memory mini-FSM in
            // this cycle, so mst is still 0. Popping now would let the next
            // reg-6 byte issue over it and be dropped.
            if (!q_empty && !mst && !m_issue) begin
                {w_addr, w_val} <= q_mem[q_rptr[QD-1:0]];
                a_c     <= ch_of(q_mem[q_rptr[QD-1:0]][15:8]);
                do_pop  <= 1'b1;
                est     <= S_POP;
            end else if (pend != 7'd0 && !mst && !m_issue && q_empty) begin
                pend  <= pend - 7'd1;
                chan  <= 5'd0;
                accL  <= 22'sd0;
                accR  <= 22'sd0;
                est   <= S_SCAN;
            end
        end

        // --------------------------------------------------------------
        S_POP: begin
`ifdef OPL4_SIMDBG
            $display("POP reg=%02x val=%02x ch=%0d memw=%b load=%b key=%b",
                     w_addr, w_val, a_c, is_memw, do_load, do_key);
`endif
            // one MoonPcm::write, dispatched the cycle it pops
            if (is_memw) begin
                est <= S_PTR;
            end else begin
                rw(w_addr, w_val);
                key_act <= do_key;
                if (w_addr < 8'h08 || w_addr >= 8'hF8)
                    est <= S_IDLE;
                else begin
                    l_sel <= a_c;
                    l_ret <= do_load ? S_HDRA : S_RECA;
                    est   <= S_LD0;
                end
            end
        end

        // --------------------------------------------------------------
        S_PTR: begin
            // memAutoInc + the RAM-half byte write; the ROM half is dropped
            rw(8'd5, ptr_n[7:0]);
            rw(8'd4, ptr_n[15:8]);
            rw(8'd3, {2'd0, ptr_n[21:16]});
            if ({1'b0, ptr_a} >= rom_size) begin
                issue_mem(ptr_a, 1'b1, 1'b0, ptr_a[21:3],
                          8'd1 << ptr_a[2:0]);
                c_valid <= c_valid & ~ptr_inv_mask(ptr_a[21:3]);
                if (x_valid && x_tag == ptr_a[21:3]) x_valid <= 1'b0;
            end
            est <= S_IDLE;
        end

        // --------------------------------------------------------------
        S_HDRA: begin
            // timing cut (105 MHz): latch the wave header address here.
            p_nh <= n_hdr;
            est  <= S_HDR0;
        end
        // --------------------------------------------------------------
        S_HDR0: begin
            if (c_valid[a_c] && c_tag[a_c] == p_nh[21:3]) est <= S_HDR1;
            else begin
                issue_mem(p_nh, 1'b0, 1'b0, p_nh[21:3], 8'hFF);
                est     <= S_HDR0W;
            end
        end
        S_HDR0W: if (m_fin) est <= S_HDR1;

        S_HDR1: begin
`ifdef OPL4_SIMDBG
            $display("HDR1 xvalid=%b xtag=%0h want=%0h noff=%0d q=%016x x=%016x",
                     x_valid, x_tag, p_nh[21:3] + 19'd1, n_off,
                     c_data[a_c], x_data);
`endif
            // timing cut: terminate the c_data[a_c] 24:1 read here; HDR2
            // parses the staged qwords. On the ext miss the fresh x_data
            // is re-staged at S_HDR1W's m_fin (write-back lands before it).
            q_hdr0 <= c_data[a_c];
            q_hdr1 <= x_data;
            if (x_valid && x_tag == p_nh[21:3] + 19'd1) est <= S_HDR2;
            else begin
                issue_mem({p_nh[21:3], 3'd0} + 22'd8, 1'b0, 1'b1,
                          p_nh[21:3] + 19'd1, 8'hFF);
                est     <= S_HDR1W;
            end
        end
        S_HDR1W: if (m_fin) begin
            q_hdr1 <= x_data;
            est    <= S_HDR2;
        end

        S_HDR2: begin
            // loadWave: the parsed header lands in regs and in the row
            rw({3'd0, a_c} + 8'd128, hb7);
            rw({3'd0, a_c} + 8'd152, hb8);
            rw({3'd0, a_c} + 8'd176, hb9);
            rw({3'd0, a_c} + 8'd200, hb10);
`ifdef OPL4_SIMDBG
            $display("HDR2 a_c=%0d hdr=%0h fmt=%b base=%0h loop=%0h end=%0h b=%02x%02x c=%02x",
                     a_c, n_hdr, n_fmt, n_base, n_loop, n_end, hb7, hb8, hb9);
            $display("HDR2R a_c=%0d hdr=%0h q0=%016x x=%016x noff=%0d", a_c,
                     n_hdr, c_data[a_c], x_data, n_off);
`endif
            rw({3'd0, a_c} + 8'd224, hb11);
            b_fmt  <= n_fmt;
            b_base <= n_base;
            b_loop <= n_loop;
            b_end  <= n_end;
            b_env  <= 10'h3FF;
            est    <= S_RECA;
        end

        S_RECA: begin
            // timing cut: terminate the a_c-indexed rr() reads here; the
            // recache decode below is pure flop logic. Nothing writes the
            // register file between S_RECA and S_REC, so the values equal
            // the live reads the old S_REC made.
            q_c20 <= c20;  q_c38 <= c38;  q_c50 <= c50;
            q_c68 <= c68;  q_c80 <= c80;  q_c98 <= c98;
            q_cB0 <= cB0;  q_cC8 <= cC8;  q_cE0 <= cE0;
            est   <= S_REC;
        end
        // --------------------------------------------------------------
        S_REC: begin
            // recache half 1: decode from the staged q_* bytes (regs now
            // hold w_val)
            k_r_step   <= k_step;
            k_r_tlt    <= k_tlt;
            k_r_direct <= q_c50[0];
            k_r_panL   <= k_panL;
            k_r_panR   <= k_panR;
            k_r_out1   <= q_c68[4];
            k_r_lstep  <= lfo_step_tab(q_c80[5:3]);
            k_r_pmD    <= pm_depth_tab(q_c80[2:0]);
            k_r_amD    <= am_depth_tab(q_cE0[2:0]);
            k_r_sust   <= k_sust;
            k_r_fA     <= k_fA;
            k_r_fD     <= k_fD;
            k_r_fS     <= k_fS;
            k_r_fR     <= k_fR;
            k_r_damp   <= q_c68[6];
            est        <= S_REC2;
        end

        S_REC2: begin
            // damp override per recache(): D=48, S/R=63, sustain=0x80
            b_step <= k_r_step;
            b_tlt  <= k_r_tlt;
            if (k_r_direct) b_tl <= k_r_tlt;
            b_panL <= k_r_panL;
            b_panR <= k_r_panR;
            b_out1 <= k_r_out1;
            b_lstep<= k_r_lstep;
            b_pmD  <= k_r_pmD;
            b_amD  <= k_r_amD;
            b_sust <= k_r_damp ? 16'h0080 : k_r_sust;
            b_rate[1] <= k_r_fA;
`ifdef OPL4_SIMDBG
            if (a_c == 5'(`OPL4_DBG_CH))
                $display("REC2 c0 fA=%0d fD=%0d damp=%b step=%0h panL=%0h panR=%0h",
                         k_r_fA, k_r_fD, k_r_damp, k_r_step, k_r_panL, k_r_panR);
`endif
            b_rate[2] <= k_r_damp ? 6'd48 : k_r_fD;
            b_rate[3] <= k_r_damp ? 6'd63 : k_r_fS;
            b_rate[4] <= k_r_damp ? 6'd63 : k_r_fR;
            b_rate[5] <= 6'd5;
            est <= key_act ? S_KEY : S_WB;
        end

        // --------------------------------------------------------------
        S_KEY: begin
            // keyOnOff(ch, v & 0x80): the key state lives in the row
            if (w_val[7] != b_keyon) begin
                b_keyon <= w_val[7];
                if (w_val[7]) begin
                    if (b_eg != 3'd1) begin
                        b_eg  <= 3'd1;
                        if (c68[5]) b_lfo <= 18'd0;      // LFO reset
                        if (b_rate[1] == 6'd63) b_env <= 10'd0;
                        b_pos <= 32'd0;
                        b_act <= 1'b1;
                    end
                end else if (b_eg < 3'd4) b_eg <= 3'd4;
            end
            est <= S_WB;
        end

        S_WB: begin
`ifdef OPL4_SIMDBG
            $display("WB ac=%0d eg=%0d act=%b", a_c, b_eg, b_act);
`endif
            s_base[a_c]  <= b_base;
            s_loop[a_c]  <= b_loop;
            s_end[a_c]   <= b_end;
            s_pos[a_c]   <= b_pos;
            s_step[a_c]  <= b_step;
            s_lfo[a_c]   <= b_lfo;
            s_tl[a_c]    <= b_tl;
            s_tlt[a_c]   <= b_tlt;
            s_eg[a_c]    <= b_eg;
            s_env[a_c]   <= b_env;
            s_sust[a_c]  <= b_sust;
            s_act[a_c]   <= b_act;
            s_keyon[a_c] <= b_keyon;
            s_out1[a_c]  <= b_out1;
            s_fmt[a_c]   <= b_fmt;
            s_lstep[a_c] <= b_lstep;
            s_amD[a_c]   <= b_amD;
            s_pmD[a_c]   <= b_pmD;
            s_panL[a_c]  <= b_panL;
            s_panR[a_c]  <= b_panR;
            s_rate0[a_c] <= b_rate[0];
            s_rate1[a_c] <= b_rate[1];
            s_rate2[a_c] <= b_rate[2];
            s_rate3[a_c] <= b_rate[3];
            s_rate4[a_c] <= b_rate[4];
            s_rate5[a_c] <= b_rate[5];
            est <= S_IDLE;
        end

        // --------------------------------------------------------------
        S_SCAN: begin
            if (chan == 5'd24) est <= S_OUT;
            else if (!s_act[chan]) chan <= chan + 5'd1;
            else begin
                a_c <= chan;
`ifdef OPL4_SIMDBG
                $display("SCAN c=%0d eg=%0d env=%0h pos=%0h", chan, s_eg[chan],
                         s_env[chan], s_pos[chan]);
`endif
                l_sel <= chan;
                l_ret <= S_ENV0;
                est   <= S_LD0;
            end
        end

        // --------------------------------------------------------------
        S_LD0: begin
            // timing cut: the 24:1 row mux terminates at g_* ...
            grab_row(l_sel);
            est <= S_LD1;
        end

        // --------------------------------------------------------------
        S_LD1: begin
            // ... and fans out to the b_* shadows through one level.
            load_row;
            est <= l_ret;
        end

        // --------------------------------------------------------------
        S_ENV0: begin
            // timing cut (105 MHz): latch the transitioned eg state and its
            // rate selector here; ENV1's shift/table cone reads only these
            // registers. b_* and envC0 are stable ENV0..ENV2, so p_t2/
            // p_gate/p_inc land with identical values one cycle later.
            q_t2   <= eg_t2;
            q_rate <= eg_rate0;
            est    <= S_ENV1;
        end

        // --------------------------------------------------------------
        S_ENV1: begin
`ifdef OPL4_SIMDBG
            if (a_c == 5'(`OPL4_DBG_CH))
                $display("ENV1 c0 eg=%0d env=%0h t2=%0d gate=%b inc=%0d r6=%0d c0=%0d",
                         b_eg, b_env, eg_t2, eg_gate, eg_inc, q_rate, eg_cnt);
`endif
            // clockEnv's unconditional transitions, the rate clock decision,
            // the LFO step and the tl ramp: four independent small cones.
            p_t2   <= q_t2;
            p_gate <= eg_gate;
            p_inc  <= eg_inc;
            p_lfo  <= b_lfo + {10'd0, b_lstep};
            p_tl   <= (b_tl != b_tlt) ? tl_ramp : b_tl;
            est    <= S_ENV1B;
        end

        // --------------------------------------------------------------
        S_ENV1B: begin
            // timing cut (105 MHz): round the attack DSP product and clamp
            // the other-state sum here (cone: p_inc -> Mult0 -> +15>>4, or
            // the 11-bit add -> clamp). ENV2's compare/mux chain then
            // starts at these flops, not at the multiplier output.
            p_atk <= ((atk_a + 14'd15) >> 4);
            p_oth <= (oth_s >= 11'h400) ? 10'h3FF : oth_s[9:0];
            est   <= S_ENV2;
        end

        // --------------------------------------------------------------
        S_ENV2: begin
            // apply the envelope clock (from the ENV1 cones), then the
            // pseudo-reverb jump; the level cone uses the UPDATED env.
            e_envA <= e_envA_nx;
            e_egA  <= e_egA_nx;
            p_le   <= le_q;
            p_re   <= re_q;
            p_sum  <= sum_q;
            p_pm   <= pm_dl;              // cut: step add moves to ENV2B
            // timing cut (105 MHz) stage 1: latch the format offset.
            p_foff <= f_off;
            est    <= S_ENV2B;
        end
        // --------------------------------------------------------------
        S_ENV2B: begin
            // timing cut stage 2: the byte address (one base add off
            // p_foff) and the straddle flag (small wrap add).
            p_a0    <= f_a0;
            p_step  <= b_step + 32'($signed(p_pm));
            p_need1 <= (fn5 > 5'd7);
            // (q_np staged in VOL: p_step lands on this very edge)
            est     <= S_VOL;
        end

        // --------------------------------------------------------------
        S_VOL: begin
            v_volL <= vol_for(p_le);
            v_volR <= vol_for(p_re);
            q_np <= np_c;
            if (!p_sum)                                  est <= S_SMP;
            else if (f_qhit && (!p_need1 || f_xhit))     est <= S_SMP;
            else if (!f_qhit) begin
                issue_mem(p_a0, 1'b0, 1'b0, p_a0[21:3], 8'hFF);
                est     <= S_FCHW;
            end else     est <= S_FEX;                    // ext issued there
        end

        S_FCHW: if (m_fin) est <= S_FEX;
        S_FEX: begin
            // reached with the qword in hand; the extension only straddles
            if (p_need1 && !f_xhit) begin
                issue_mem({p_a0[21:3], 3'd0} + 22'd8, 1'b0, 1'b1,
                          p_a0[21:3] + 19'd1, 8'hFF);
                est     <= S_FEXW;
            end else est <= S_SMP;                    // ext cache valid now
        end
        S_FEXW: if (m_fin) est <= S_SMP;                // ext cache valid now
        // --------------------------------------------------------------
        S_SMP: begin
            // the fetch has completed: latch the sample (and its product) so
            // the accumulate cycle is a single reg -> mult -> add cone.
            r_smp <= f_smp;
            q_ov  <= q_np - {1'b0, b_end};
            p_mixL <= pcm_mix_tab(rf9[2:0]);
            p_mixR <= pcm_mix_tab(rf9[5:3]);
            est   <= S_ACC;
        end

        // --------------------------------------------------------------
        S_ACC: begin
            // sum (model: sl += (attToVol * s) >> 15, int32 arithmetic)
`ifdef OPL4_SIMDBG
            if (a_c == 5'(`OPL4_DBG_CH))
                $display("ACC sum=%b smp=%0d volL=%0d prod=%0d sh=%0d pos=%0h",
                         p_sum, f_smp, v_volL, prodL, prodL >>> 15, b_pos);
`endif
            if (p_sum) begin
                // NOTE: a bare (vol * f_smp >>> 15) truncates: * is sized to
                // max(operand widths) = 17 bits. prodL/prodR widen it.
                accL <= accL + conL;
                accR <= accR + conR;
            end
            b_env <= e_envA;
            b_eg  <= e_egA;
            b_lfo <= p_lfo;
            b_tl  <= p_tl;
            b_act <= !((e_egA >= 3'd4) && (e_envA >= 10'h200));
            b_pos <= pos_c;
            if (mod_c) begin
                m_r <= 34'd0;
                m_d <= len_c;
                m_s <= over_c[32:0];
                m_n <= 6'd0;
                est <= S_MOD;
            end else est <= S_WBD;
        end

        // --------------------------------------------------------------
        S_MOD: begin
            // rare: over >= len -> the model's over %= len; one dividend
            // bit per cycle (33 for the full 32-bit range)
            if (m_n == 6'd32) begin
                b_pos <= b_loop + m_mx[31:0];
                est   <= S_WBD;
            end else begin
                m_r <= m_mx;
                m_s <= {m_s[31:0], 1'b0};
                m_n <= m_n + 6'd1;
            end
        end

        S_WBD: begin
            s_pos[a_c]  <= b_pos;
`ifdef OPL4_SIMDBG
            $display("WBD ac=%0d eg=%0d env=%0h act=%b bpos=%0h", a_c, b_eg, b_env,
                     b_act, b_pos);
`endif
            s_lfo[a_c]  <= b_lfo;
            s_tl[a_c]   <= b_tl;
            s_eg[a_c]   <= b_eg;
            s_env[a_c]  <= b_env;
            s_act[a_c]  <= b_act;
            chan <= chan + 5'd1;
            est  <= S_SCAN;
        end

        // --------------------------------------------------------------
        S_OUT: begin
`ifdef OPL4_SIMDBG
            $display("OUT n=%0d accL=%0d a0=%b", envC0, accL, s_act[0]);
`endif
            smp_l   <= outL;
            smp_r   <= outR;
            smp_stb <= 1'b1;
            envC0   <= envC0 + 15'd1;
            est     <= S_IDLE;
        end

        default: est <= S_IDLE;
        endcase
    end
end

wire _unused = &{1'b0, mem_grant, mem_wready, addr, 1'b0};

endmodule

`default_nettype wire
