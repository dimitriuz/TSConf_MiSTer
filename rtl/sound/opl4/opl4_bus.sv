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
// memory write, 38 after a memory read. LD (bit 1) covers the memory windows.
// Wave writes are never refused while busy.
//
// Read-back: the CPU has no wait line here, so the byte behind register 6 is
// fetched ahead (when register 6 is selected, and after each read), and BUSY
// stays set until it has arrived. The engine only advances its pointer on
// writes, so after reads the pointer is written back to it before the next
// register 6 byte.
//
// GPL-2.0-or-later.
`default_nettype none

module opl4_bus (
    input  wire       clk,
    input  wire       reset,
    input  wire       en,            // OSD MoonSound option
    input  wire       hold,          // the card is initialising: show BUSY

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

    input  wire       rom_loaded,
    output reg        rb_req,        // opl4_ddr read-back, held until rb_done
    output reg [21:0] rb_addr,
    input  wire [7:0] rb_data,
    input  wire       rb_done,

    output reg        eng_wr,        // ps_opl4_pcm write strokes
    output reg  [2:0] eng_port,
    output reg  [7:0] eng_data,
    output reg        new2
);

localparam [6:0] T_FM = 7'd56, T_WAVE = 7'd88, T_MEM = 7'd28, T_MRD = 7'd38;
// clk cycles a fetch waits after a memory write: longer than the engine can
// sit in a sample scan before it takes the queued byte to memory
localparam [11:0] SETTLE = 12'd2400;

wire active  = en && !dos_gate;
assign wave_en = active && iorq && (a[7:1] == 7'b0111111);

wire rd_status = active && iorq && !rd_n && (a == 8'hC4);
wire rd_wave   = wave_en && !rd_n;

wire wave_wr = wave_en && !wr_n;
wire fm_wr   = en && opl3_wr;
reg  wave_wr_d, fm_wr_d, mem_rd_d;
wire wave_stb = wave_wr && !wave_wr_d;
wire fm_stb   = fm_wr && !fm_wr_d;

reg        fm_bank;                 // bank and register latched by the last
reg  [7:0] fm_reg;                  // FM address write (either data port writes it)
reg  [7:0] wave_reg;
reg  [4:0] r02_low;                 // wave register 2; bit 0 = memory access
reg [21:0] ptr;                     // registers 3-5, advanced like the chip's
reg        ptr_dirty;               // reads moved it past the engine's copy
reg  [6:0] busy_cnt, ld_cnt;

wire mem_mode = r02_low[0];

// read-ahead of the byte at ptr
reg        pf_pend;
reg  [7:0] pf_data;
reg [11:0] settle;
wire       ptr_empty = (ptr >= 22'h300000) || (ptr < 22'h200000 && !rom_loaded);

// resync strokes: latch 3, hi, latch 4, mid, latch 5, lo, latch 6, data
reg  [3:0] sync_i;                  // 0 = idle
reg [21:0] sync_ptr;
reg  [7:0] sync_data;

wire busy = (busy_cnt != 7'd0) || pf_pend || (sync_i != 4'd0) || hold;
wire ld   = (ld_cnt != 7'd0) || pf_pend;

wire [7:0] wave_do =
    (!new2 || !a[0])   ? 8'hFF :
    (wave_reg == 8'h02) ? {3'b001, r02_low} :
    (wave_reg == 8'h03) ? {2'b00, ptr[21:16]} :
    (wave_reg == 8'h04) ? {2'b00, ptr[13:8]} :
    (wave_reg == 8'h06 && mem_mode) ? pf_data : 8'hFF;

assign dout_en = rd_status || rd_wave;
assign dout    = rd_status ? {opl3_status[7:2], ld, busy} : wave_do;

// a read of the memory window, for its whole strobe
wire mem_rd = rd_wave && new2 && a[0] && wave_reg == 8'h06 && mem_mode;

always @(posedge clk) begin
    wave_wr_d <= wave_wr;
    fm_wr_d   <= fm_wr;
    mem_rd_d  <= mem_rd;
    eng_wr    <= 1'b0;
    if (settle != 12'd0) settle <= settle - 12'd1;

    if (cen_master) begin
        if (busy_cnt != 7'd0) busy_cnt <= busy_cnt - 7'd1;
        if (ld_cnt != 7'd0)   ld_cnt   <= ld_cnt - 7'd1;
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

    // ---- read-ahead ----
    if (rb_req) begin
        if (rb_done) begin
            rb_req  <= 1'b0;
            // a newer request (pf_pend set again) replaces this answer
            if (pf_pend && rb_addr == ptr && settle == 12'd0) begin
                pf_data <= rb_data;
                pf_pend <= 1'b0;
            end
        end
    end else if (pf_pend && settle == 12'd0 && !rb_done) begin
        if (ptr_empty) begin
            pf_data <= 8'hFF;
            pf_pend <= 1'b0;
        end else begin
            rb_req  <= 1'b1;
            rb_addr <= ptr;
        end
    end

    // the strobe ended: the chip's pointer moves on
    if (mem_rd_d && !mem_rd) begin
        ptr       <= ptr + 22'd1;
        ptr_dirty <= 1'b1;
        pf_pend   <= 1'b1;
        busy_cnt  <= T_MRD;
        ld_cnt    <= T_MRD;
    end

    // ---- pointer write-back to the engine ----
    if (sync_i != 4'd0) begin
        sync_i <= (sync_i == 4'd8) ? 4'd0 : sync_i + 4'd1;
        eng_wr <= 1'b1;
        case (sync_i)
        4'd1:    begin eng_port <= 3'd0; eng_data <= 8'h03; end
        4'd2:    begin eng_port <= 3'd1; eng_data <= {2'b00, sync_ptr[21:16]}; end
        4'd3:    begin eng_port <= 3'd0; eng_data <= 8'h04; end
        4'd4:    begin eng_port <= 3'd1; eng_data <= sync_ptr[15:8]; end
        4'd5:    begin eng_port <= 3'd0; eng_data <= 8'h05; end
        4'd6:    begin eng_port <= 3'd1; eng_data <= sync_ptr[7:0]; end
        4'd7:    begin eng_port <= 3'd0; eng_data <= 8'h06; end
        default: begin eng_port <= 3'd1; eng_data <= sync_data; end
        endcase
    end

    // ---- wave writes ----
    if (wave_stb && new2) begin
        if (a[0] && wave_reg == 8'h06 && mem_mode && ptr_dirty) begin
            sync_i    <= 4'd1;
            sync_ptr  <= ptr;
            sync_data <= din;
            ptr_dirty <= 1'b0;
        end else begin
            eng_wr   <= 1'b1;
            eng_port <= {2'b00, a[0]};
            eng_data <= din;
        end
        if (!a[0]) begin
            wave_reg <= din;
            if (din == 8'h06 && mem_mode) pf_pend <= 1'b1;
        end else begin
            busy_cnt <= T_WAVE;
            case (wave_reg)
            8'h02: r02_low <= din[4:0];
            8'h03: ptr[21:16] <= din[5:0];
            8'h04: ptr[15:8]  <= din;
            8'h05: ptr[7:0]   <= din;
            8'h06: if (mem_mode) begin
                ptr      <= ptr + 22'd1;
                pf_pend  <= 1'b0;
                settle   <= SETTLE;
                busy_cnt <= T_MEM;
                ld_cnt   <= T_MEM;
            end
            default: ;
            endcase
        end
    end

    // reset, or the card switched off ("pulled from the slot")
    if (reset || !en) begin
        new2     <= 1'b0;
        fm_bank  <= 1'b0;
        fm_reg   <= 8'd0;
        wave_reg <= 8'd0;
        r02_low  <= 5'd0;
        ptr      <= 22'd0;
        ptr_dirty <= 1'b0;
        pf_pend  <= 1'b0;
        pf_data  <= 8'hFF;
        rb_req   <= 1'b0;
        settle   <= 12'd0;
        sync_i   <= 4'd0;
        busy_cnt <= 7'd0;
        ld_cnt   <= 7'd0;
        eng_wr   <= 1'b0;
    end
end

endmodule

`default_nettype wire
