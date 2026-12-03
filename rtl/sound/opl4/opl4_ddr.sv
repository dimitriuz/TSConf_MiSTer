// OPL4 wave memory on the HPS DDR3 (DDRAM_*, Avalon-MM).
// Clients: the wave engine's qword port, the Z80 read-back (one byte) and the
// wave ROM loader / SRAM clearer. One single-beat transaction at a time,
// priority engine > read-back > loader/clearer.
//
// Reset clears the clients' state only. A transaction already on the bus runs
// to its end and its result is dropped, so a late read beat can never be taken
// for the next request.
//
// GPL-2.0-or-later.
`default_nettype none

module opl4_ddr (
    input  wire        clk,
    input  wire        reset,
    input  wire        rom_loaded,   // 0: ROM-window reads return all ones

    // engine client (ps_opl4_pcm mem_*): e_req is held until e_done
    input  wire        e_req,
    input  wire        e_we,
    input  wire [28:0] e_addr,       // qword address, base included
    input  wire [63:0] e_wdata,
    input  wire [7:0]  e_ben,
    output wire        e_grant,
    output reg         e_rvalid,
    output reg  [63:0] e_rdata,
    output wire        e_wready,
    output reg         e_done,

    // loader: single byte writes into the ROM window
    input  wire        ld_wr,        // pulse, only while !ld_busy
    input  wire [21:0] ld_addr,
    input  wire [7:0]  ld_data,
    output reg         ld_busy,

    // clear the 1 MB SRAM
    input  wire        clr_start,    // pulse
    output reg         clr_busy,

    // Z80 read-back: rb_req is held until rb_done
    input  wire        rb_req,
    input  wire [21:0] rb_addr,      // chip byte address
    output reg  [7:0]  rb_data,
    output reg         rb_done,

    output reg  [28:0] DDRAM_ADDR,
    output wire [7:0]  DDRAM_BURSTCNT,
    input  wire        DDRAM_BUSY,
    input  wire [63:0] DDRAM_DOUT,
    input  wire        DDRAM_DOUT_READY,
    output reg         DDRAM_RD,
    output reg  [63:0] DDRAM_DIN,
    output reg  [7:0]  DDRAM_BE,
    output reg         DDRAM_WE
);

`include "opl4_map.svh"

localparam [28:0] ROM_QWORDS = 29'h80000;     // 4 MB window
localparam [16:0] CLR_LAST   = 17'h1FFFF;     // 1 MB / 8 - 1

assign DDRAM_BURSTCNT = 8'd1;

localparam [1:0] C_ENG = 2'd0, C_RB = 2'd1, C_LD = 2'd2, C_CLR = 2'd3;
localparam [1:0] S_IDLE = 2'd0, S_CMD = 2'd1, S_DATA = 2'd2, S_GAP = 2'd3;

reg [1:0]  state = S_IDLE;
reg [1:0]  owner = C_ENG;
reg        drop  = 1'b0;                      // reset hit this transaction
reg [2:0]  lane;
reg [21:0] ld_a;
reg [7:0]  ld_d;
reg [16:0] clr_i;

assign e_grant  = (state != S_IDLE) && (owner == C_ENG);
assign e_wready = 1'b0;                       // single beat: e_done says it all

wire e_in_rom  = (e_addr >= PS_Q_MOON_ROM) && (e_addr < PS_Q_MOON_ROM + ROM_QWORDS);
wire rb_beyond = (rb_addr >= 22'h300000);
wire rb_rom    = (rb_addr < 22'h200000);
wire [28:0] rb_q = rb_rom ? (PS_Q_MOON_ROM + {11'd0, rb_addr[20:3]})
                          : (PS_Q_MOON_RAM + {12'd0, rb_addr[19:3]});

initial begin
    DDRAM_RD = 1'b0;
    DDRAM_WE = 1'b0;
end

always @(posedge clk) begin
    e_rvalid <= 1'b0;
    e_done   <= 1'b0;
    rb_done  <= 1'b0;

    if (ld_wr) begin
        ld_busy <= 1'b1;
        ld_a    <= ld_addr;
        ld_d    <= ld_data;
    end
    if (clr_start) begin
        clr_busy <= 1'b1;
        clr_i    <= 17'd0;
    end

    case (state)
    S_IDLE: begin
        drop <= 1'b0;
        if (reset) begin
            // nothing new starts
        end else if (e_req) begin
            owner <= C_ENG;
            if (!e_we && e_in_rom && !rom_loaded) begin
                e_rdata  <= {64{1'b1}};
                e_rvalid <= 1'b1;
                e_done   <= 1'b1;
                state    <= S_GAP;
            end else begin
                DDRAM_ADDR <= e_addr;
                DDRAM_DIN  <= e_wdata;
                DDRAM_BE   <= e_we ? e_ben : 8'hFF;
                DDRAM_WE   <= e_we;
                DDRAM_RD   <= !e_we;
                state      <= S_CMD;
            end
        end else if (rb_req) begin
            owner <= C_RB;
            lane  <= rb_addr[2:0];
            if (rb_beyond || (rb_rom && !rom_loaded)) begin
                rb_data <= 8'hFF;
                rb_done <= 1'b1;
                state   <= S_GAP;
            end else begin
                DDRAM_ADDR <= rb_q;
                DDRAM_BE   <= 8'hFF;
                DDRAM_RD   <= 1'b1;
                state      <= S_CMD;
            end
        end else if (ld_busy) begin
            owner      <= C_LD;
            DDRAM_ADDR <= PS_Q_MOON_ROM + {10'd0, ld_a[21:3]};
            DDRAM_DIN  <= {8{ld_d}};
            DDRAM_BE   <= 8'd1 << ld_a[2:0];
            DDRAM_WE   <= 1'b1;
            state      <= S_CMD;
        end else if (clr_busy && !clr_start) begin
            owner      <= C_CLR;
            DDRAM_ADDR <= PS_Q_MOON_RAM + {12'd0, clr_i};
            DDRAM_DIN  <= 64'd0;
            DDRAM_BE   <= 8'hFF;
            DDRAM_WE   <= 1'b1;
            state      <= S_CMD;
        end
    end

    S_CMD: if (!DDRAM_BUSY) begin             // accepted on this edge
        DDRAM_RD <= 1'b0;
        DDRAM_WE <= 1'b0;
        if (DDRAM_RD) state <= S_DATA;
        else begin
            state <= (drop || reset) ? S_IDLE : S_GAP;
            case (owner)
            C_ENG: e_done <= !drop && !reset;
            C_LD:  ld_busy <= 1'b0;
            C_CLR: if (!clr_start) begin
                clr_i <= clr_i + 17'd1;
                if (clr_i == CLR_LAST) clr_busy <= 1'b0;
            end
            default: ;
            endcase
        end
    end

    S_DATA: if (DDRAM_DOUT_READY) begin
        // a dropped read answers nobody: a request raised meanwhile is new
        state <= (drop || reset) ? S_IDLE : S_GAP;
        if (!drop && !reset) begin
            if (owner == C_ENG) begin
                e_rdata  <= DDRAM_DOUT;
                e_rvalid <= 1'b1;
                e_done   <= 1'b1;
            end else begin
                rb_data <= DDRAM_DOUT[{lane, 3'd0} +: 8];
                rb_done <= 1'b1;
            end
        end
    end

    // one dead cycle after each transaction, plus the wait for the client to
    // drop its level request
    S_GAP:
        if (!((owner == C_ENG && e_req) || (owner == C_RB && rb_req)))
            state <= S_IDLE;
    endcase

    if (reset) begin
        drop     <= 1'b1;
        ld_busy  <= 1'b0;
        clr_busy <= 1'b0;
    end
end

endmodule

`default_nettype wire
