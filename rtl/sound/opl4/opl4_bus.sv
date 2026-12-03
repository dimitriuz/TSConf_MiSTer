// MoonSound's Z80 side: #7E/#7F wave register/data, the OPL4 status on #C4,
// NEW2 gating and the BUSY/LD timing. The FM registers themselves live in the
// core's OPL3; this module only snoops its writes.
//
// Runs on clk_sys. The Z80 strobes come from the fclk domain (clk_sys gated by
// a clock enable, so synchronous) and last many clk cycles: each write acts on
// its first clk edge.
//
// BUSY windows in 33.8688 MHz master clocks (measured on the chip):
// 56 after an FM data write, 88 after a wave register write, 28 after a wave
// memory write. LD (bit 1) covers the memory window. Wave writes are never
// refused while busy.
//
// GPL-2.0-or-later.
`default_nettype none

module opl4_bus (
    input  wire       clk,
    input  wire       reset,
    input  wire       en,            // OSD MoonSound option

    input  wire       iorq,
    input  wire       rd_n,
    input  wire       wr_n,
    input  wire [7:0] a,
    input  wire [7:0] din,
    input  wire       dos_gate,      // dos || open_vg: #7F is the floppy's

    input  wire [7:0] opl3_status,   // what the OPL3 returns on a #C4 read
    input  wire       opl3_wr,       // level: the OPL3 is being written
    input  wire [1:0] opl3_a,
    input  wire [7:0] opl3_d,

    input  wire       cen_master,    // 33.8688 MHz enable

    output wire [7:0] dout,
    output wire       dout_en,
    output wire       wave_en,       // #7E/#7F claimed

    output reg        eng_wr,        // ps_opl4_pcm write strokes
    output reg  [2:0] eng_port,
    output reg  [7:0] eng_data,
    output reg        new2
);

localparam [6:0] T_FM = 7'd56, T_WAVE = 7'd88, T_MEM = 7'd28;

wire active  = en && !dos_gate;
assign wave_en = active && iorq && (a[7:1] == 7'b0111111);

wire rd_status = active && iorq && !rd_n && (a == 8'hC4);

wire wave_wr = wave_en && !wr_n;
wire fm_wr   = en && opl3_wr;
reg  wave_wr_d, fm_wr_d;
wire wave_stb = wave_wr && !wave_wr_d;
wire fm_stb   = fm_wr && !fm_wr_d;

reg       fm_bank;                  // bank and register latched by the last
reg [7:0] fm_reg;                   // FM address write (either data port writes it)
reg [7:0] wave_reg;
reg       mem_mode;                 // wave register 2 bit 0
reg [6:0] busy_cnt, ld_cnt;

wire busy = (busy_cnt != 7'd0);
wire ld   = (ld_cnt != 7'd0);

assign dout_en = rd_status;
assign dout    = {opl3_status[7:2], ld, busy};

always @(posedge clk) begin
    wave_wr_d <= wave_wr;
    fm_wr_d   <= fm_wr;
    eng_wr    <= 1'b0;

    if (cen_master) begin
        if (busy) busy_cnt <= busy_cnt - 7'd1;
        if (ld)   ld_cnt   <= ld_cnt - 7'd1;
    end

    if (fm_stb) begin
        if (!opl3_a[0]) begin
            fm_bank <= opl3_a[1];
            fm_reg  <= opl3_d;
        end else begin
            busy_cnt <= T_FM;
            if (fm_bank && fm_reg == 8'h05) new2 <= opl3_d[1];
        end
    end

    if (wave_stb && new2) begin
        eng_wr   <= 1'b1;
        eng_port <= {2'b00, a[0]};
        eng_data <= din;
        if (!a[0]) wave_reg <= din;
        else begin
            if (wave_reg == 8'h02) mem_mode <= din[0];
            if (wave_reg == 8'h06 && mem_mode) begin
                busy_cnt <= T_MEM;
                ld_cnt   <= T_MEM;
            end else busy_cnt <= T_WAVE;
        end
    end

    // reset, or the card switched off ("pulled from the slot")
    if (reset || !en) begin
        new2     <= 1'b0;
        fm_bank  <= 1'b0;
        fm_reg   <= 8'd0;
        wave_reg <= 8'd0;
        mem_mode <= 1'b0;
        busy_cnt <= 7'd0;
        ld_cnt   <= 7'd0;
        eng_wr   <= 1'b0;
    end
end

endmodule

`default_nettype wire
