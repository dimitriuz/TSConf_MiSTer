// MoonSound (YMF278B) wave half for TSConf: the Z80 bus wrapper, PicoSpeccy's
// wave engine and the DDR3 wave memory. The FM half is the core's OPL3.
//
// The engine is held in reset while the core is in reset, the card is switched
// off, a wave ROM is downloading, or the wave RAM is being cleared. The RAM is
// cleared after every reset and every switch-on. The loaded ROM survives a core
// reset (it sits in DDR3; only a core load forgets it).
//
// GPL-2.0-or-later.
`default_nettype none

module opl4 #(parameter [31:0] CLK_HZ = 32'd84000000) (
    input  wire        clk,
    input  wire        reset,
    input  wire        en,             // OSD MoonSound option

    // Z80
    input  wire        iorq,
    input  wire        rd_n,
    input  wire        wr_n,
    input  wire [7:0]  a,
    input  wire [7:0]  d_in,
    input  wire        dos_gate,       // dos || open_vg
    input  wire [7:0]  opl3_status,
    input  wire        opl3_wr,
    input  wire [1:0]  opl3_a,
    input  wire [7:0]  opl3_d,
    output wire [7:0]  dout,
    output wire        dout_en,
    output wire        wave_en,

    // HPS download of the yrw801
    input  wire        ld_act,
    input  wire        ld_wr,
    input  wire [21:0] ld_addr,
    input  wire [7:0]  ld_data,
    output wire        ld_wait,

    output wire signed [15:0] smp_l,
    output wire signed [15:0] smp_r,
    output wire        smp_stb,
    output wire        ovf,            // a write or chip sample was dropped

    output wire [28:0] DDRAM_ADDR,
    output wire [7:0]  DDRAM_BURSTCNT,
    input  wire        DDRAM_BUSY,
    input  wire [63:0] DDRAM_DOUT,
    input  wire        DDRAM_DOUT_READY,
    output wire        DDRAM_RD,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0]  DDRAM_BE,
    output wire        DDRAM_WE
);

// 33.8688 MHz as a 32-bit phase increment of clk
localparam [63:0] CHIP_INC64 = ({32'd0, 32'd33868800} << 32) / {32'd0, CLK_HZ};
localparam [31:0] CHIP_INC   = CHIP_INC64[31:0];

wire cen_master;
ps_snd_cen #(.W(32)) u_cen (.inc(CHIP_INC), .clk(clk), .cen(cen_master));

// ---------------------------------------------------------------------------
// wave ROM presence: set when a download that wrote something ends
// ---------------------------------------------------------------------------
reg rom_loaded = 1'b0;
reg ld_act_d   = 1'b0;
reg ld_wrote   = 1'b0;
always @(posedge clk) begin
    ld_act_d <= ld_act;
    if (ld_act && !ld_act_d) begin
        rom_loaded <= 1'b0;
        ld_wrote   <= 1'b0;
    end
    if (ld_act && ld_wr) ld_wrote <= 1'b1;
    if (!ld_act && ld_act_d) rom_loaded <= ld_wrote;
end

// ---------------------------------------------------------------------------
// RAM clear after reset and after switch-on
// ---------------------------------------------------------------------------
// the machine reset comes from an fclk register and fans out widely here:
// register it first, and again after the logic below (timing)
reg  reset_q = 1'b1;
always @(posedge clk) reset_q <= reset;

wire run = en && !reset_q;
reg  run_d = 1'b0;
reg  clr_start = 1'b0;
wire clr_busy;
always @(posedge clk) begin
    run_d     <= run;
    clr_start <= run && !run_d;
end
wire clearing = (run && !run_d) || clr_start || clr_busy;

// ---------------------------------------------------------------------------
// engine reset: stretched so an outstanding DDR3 read has long returned before
// the engine can ask again; its clock config is sent when it comes out
// ---------------------------------------------------------------------------
wire hold = !run || ld_act || clearing;
reg [10:0] hold_cnt = 11'h7FF;
always @(posedge clk)
    if (hold) hold_cnt <= 11'h7FF;
    else if (hold_cnt != 11'd0) hold_cnt <= hold_cnt - 11'd1;
reg  eng_reset = 1'b1;
always @(posedge clk) eng_reset <= hold || (hold_cnt != 11'd0);

reg eng_reset_d = 1'b1;
always @(posedge clk) eng_reset_d <= eng_reset;
wire eng_cfg = eng_reset_d && !eng_reset;

// ---------------------------------------------------------------------------
wire        eng_wr;
wire [2:0]  eng_port;
wire [7:0]  eng_data;
wire        rb_req, rb_done;
wire [21:0] rb_addr;
wire [7:0]  rb_data;
wire        new2;

opl4_bus u_bus (
    .clk(clk), .reset(reset_q || ld_act), .en(en),
    .hold(eng_reset && en),
    .iorq(iorq), .rd_n(rd_n), .wr_n(wr_n), .a(a), .din(d_in),
    .dos_gate(dos_gate),
    .opl3_status(opl3_status), .opl3_wr(opl3_wr), .opl3_a(opl3_a), .opl3_d(opl3_d),
    .cen_master(cen_master),
    .dout(dout), .dout_en(dout_en), .wave_en(wave_en),
    .rom_loaded(rom_loaded),
    .rb_req(rb_req), .rb_addr(rb_addr), .rb_data(rb_data), .rb_done(rb_done),
    .eng_wr(eng_wr), .eng_port(eng_port), .eng_data(eng_data),
    .new2(new2)
);

wire        e_req, e_we, e_grant, e_rvalid, e_wready, e_done;
wire [28:0] e_addr;
wire [63:0] e_wdata, e_rdata;
wire [7:0]  e_ben;
wire signed [15:0] eng_l, eng_r;
wire        eng_stb, f_of;

ps_opl4_pcm u_pcm (
    .clk(clk), .reset(eng_reset), .rst(1'b0),
    .wr(eng_wr), .port(eng_port), .addr(8'd0), .data(eng_data),
    .cfg(eng_cfg), .cfg_idx(3'd0), .cfg_val(CHIP_INC[31:8]),
    .mem_req(e_req), .mem_we(e_we), .mem_addr(e_addr), .mem_wdata(e_wdata),
    .mem_ben(e_ben), .mem_grant(e_grant), .mem_rvalid(e_rvalid),
    .mem_rdata(e_rdata), .mem_wready(e_wready), .mem_done(e_done),
    .smp_l(eng_l), .smp_r(eng_r), .smp_stb(eng_stb), .f_of(f_of)
);

// reset is not passed on: ROM downloads and the clear must work while the core
// is held in reset, and the engine's own stretched reset covers late beats
opl4_ddr u_ddr (
    .clk(clk), .reset(1'b0), .rom_loaded(rom_loaded),
    .e_req(e_req && !eng_reset), .e_we(e_we), .e_addr(e_addr), .e_wdata(e_wdata),
    .e_ben(e_ben), .e_grant(e_grant), .e_rvalid(e_rvalid), .e_rdata(e_rdata),
    .e_wready(e_wready), .e_done(e_done),
    .ld_wr(ld_act && ld_wr), .ld_addr(ld_addr), .ld_data(ld_data), .ld_busy(ld_wait),
    .clr_start(clr_start), .clr_busy(clr_busy),
    .rb_req(rb_req), .rb_addr(rb_addr), .rb_data(rb_data), .rb_done(rb_done),
    .DDRAM_ADDR(DDRAM_ADDR), .DDRAM_BURSTCNT(DDRAM_BURSTCNT), .DDRAM_BUSY(DDRAM_BUSY),
    .DDRAM_DOUT(DDRAM_DOUT), .DDRAM_DOUT_READY(DDRAM_DOUT_READY), .DDRAM_RD(DDRAM_RD),
    .DDRAM_DIN(DDRAM_DIN), .DDRAM_BE(DDRAM_BE), .DDRAM_WE(DDRAM_WE)
);

assign smp_l   = eng_reset ? 16'sd0 : eng_l;
assign smp_r   = eng_reset ? 16'sd0 : eng_r;
assign smp_stb = eng_stb;
// a register of clk: it leaves the core for the 50 MHz LED logic
reg ovf_q = 1'b0;
always @(posedge clk) ovf_q <= f_of && !eng_reset;
assign ovf     = ovf_q;

endmodule

`default_nettype wire
