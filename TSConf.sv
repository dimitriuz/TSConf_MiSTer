//============================================================================
//  TSConf for MiSTer
//
//  Port to MiSTer
//  Copyright (C) 2017-2019 Sorgelig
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
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

assign ADC_BUS     = 'Z;
assign VGA_F1      = 0;
assign UART_RTS    = 0;
assign UART_DTR    = 0;
assign LED_POWER   = 0;
assign BUTTONS     = 0;
assign VGA_SCALER  = 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

`ifdef MISTER_FB
assign FB_EN          = 0;
assign FB_FORMAT      = 0;
assign FB_WIDTH       = 0;
assign FB_HEIGHT      = 0;
assign FB_BASE        = 0;
assign FB_STRIDE      = 0;
assign FB_FORCE_BLANK = 0;
`ifdef MISTER_FB_PALETTE
assign FB_PAL_CLK  = 0;
assign FB_PAL_ADDR = 0;
assign FB_PAL_DOUT = 0;
assign FB_PAL_WR   = 0;
`endif
`endif

`ifdef MISTER_DUAL_SDRAM
assign SDRAM2_CLK  = 1'b0;
assign SDRAM2_A    = 'Z;
assign SDRAM2_BA   = 'Z;
assign SDRAM2_DQ   = 'Z;
assign SDRAM2_nCS  = 1'b1;
assign SDRAM2_nCAS = 1'b1;
assign SDRAM2_nRAS = 1'b1;
assign SDRAM2_nWE  = 1'b1;
`endif

`include "build_id.v"
localparam CONF_STR = {
	"TSConf;",
	"UART115200,MIDI;",
	"SC0,VHD,Mount SD image;",
	"SC1,VHD,Mount SD2 image;",
	"-;",
	"OFH,Joystick 1,Kempston,Sinclair 1,Sinclair 2,Cursor,QAOPM;",
	"OIK,Joystick 2,Kempston,Sinclair 1,Sinclair 2,Cursor,QAOPM;",
	"OB,Swap mouse buttons,OFF,ON;",
	"-;",
	"P2,Video;",
	"P2o01,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"P2O12,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%;",
	"d0P2o2,Vertical Crop,Disabled,270p(5x);",
	"P2o34,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"P2-;",
	"P2OC,Vsync,48.8 Hz,60 Hz;",
	"P2OD,VDAC1,ON,OFF;",
	"O34,Stereo mix,None,25%,50%,100%;",
	"O5,PSG panning,ABC,ACB;",
	"O6,Audio Boost,On,Off;",
	"O[81],MoonSound,Off,On;",
	"F2,ROMBIN,Load MoonSound ROM;",
	"-;",
	"P3,MT32-pi;",
	"P3O[64],Use MT32-pi,Yes,No;",
	"P3O[66:65],Show Info,No,Yes,LCD-On,LCD-Auto;",
	"P3O[68:67],LCD Type,Auto,SSD1306,SH1106,HD44780;",
	"P3O[70:69],HD44780 Size,20x4,16x2,20x2,16x4;",
	"P3-;",
	"P3-,Default Config:;",
	"P3O[73:71],Synth,Munt,FluidSynth,EmuSC,Nuked SC-55,MU50;",
	"P3O[75:74],Munt ROM,MT-32 v1,MT-32 v2,CM-32L;",
	"P3O[79:76],SoundFont,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15;",
	"P3-;",
	"P3T[80],Reset Hanging Notes;",
	"-;",
	"OE,CPU Type,CMOS,NMOS;",
	"P1,NVRAM;",
	"P1o56,CPU Speed (MHz),3.5,7,14;",
	"P1o7,CPU Cache,ON,OFF;",
	"P1o89,#7FFD span,128K,128K Auto,1024K,512K;",
	"P1oAC,Reset to,BD boot.$C,BD sys.rom,ROM #00,ROM #04,RAM #F8;",
	"P1oDE,Reset bank,TR-DOS,Basic 48,Basic 128,SYS;",
	"P1oFH,CS Reset to,BD boot.$C,BD sys.rom,ROM #00,ROM #04,RAM #F8;",
	"P1oIJ,CS Reset bank,TR-DOS,Basic 48,Basic 128,SYS;",
	"P1oKM,Boot Device,SD Z-controller,IDE Nemo Master,IDE Nemo Slave,RS-232,IDE Smuc Master,IDE Smuc Slave,SD2 Z-controller;",
	"P1oNP,ZX Palette,Default,B.black,Light,Pale,Dark,Grayscale,Custom;",
	"P1oQ,NGS Reset,OFF,ON;",
	"P1oR,FT8xx Reset,OFF,ON;",
	"P1oSU,INT Offset,1,2,3,4,5,6,7,0;",
	"P1-;",
	"P1T7,Apply;",
	"-;",
	"R0,Reset;",
	"I,",
	"MT32-pi: SoundFont #0,",
	"MT32-pi: SoundFont #1,",
	"MT32-pi: SoundFont #2,",
	"MT32-pi: SoundFont #3,",
	"MT32-pi: SoundFont #4,",
	"MT32-pi: SoundFont #5,",
	"MT32-pi: SoundFont #6,",
	"MT32-pi: SoundFont #7,",
	"MT32-pi: SoundFont #8,",
	"MT32-pi: SoundFont #9,",
	"MT32-pi: SoundFont #10,",
	"MT32-pi: SoundFont #11,",
	"MT32-pi: SoundFont #12,",
	"MT32-pi: SoundFont #13,",
	"MT32-pi: SoundFont #14,",
	"MT32-pi: SoundFont #15,",
	"MT32-pi: MT-32 v1,",
	"MT32-pi: MT-32 v2,",
	"MT32-pi: CM-32L,",
	"MT32-pi: Unknown mode,",
	"MT32-pi: EmuSC,",
	"MT32-pi: Nuked SC-55,",
	"MT32-pi: MU50;",
	"J,Fire 1,Fire 2,Fire 3,Fire 4;",
	"jn,A,B,X,Y;",
	"jp,B,A,Y,X;",
	"v,2;",
	"V,v",`BUILD_DATE
};

wire [127:0] status;
wire [1:0] scale = status[2:1];
wire [2:0] cfg_joystick1 = status[17:15];
wire [2:0] cfg_joystick2 = status[20:18];
wire cfg_mouse_swap = status[11];
wire cfg_60hz = ~status[12];
wire cfg_vdac = ~status[13];
wire cfg_out0 = ~status[14];
wire cfg_turbosound_acb = status[5];
wire cfg_audio_boost = ~status[6];

wire [1:0] ar = status[33:32];
wire vcrop_en = status[34];
reg en270p;
always @(posedge CLK_VIDEO) begin
	en270p <= ((HDMI_WIDTH == 1920) && (HDMI_HEIGHT == 1080) && !forced_scandoubler && !scale);
end

wire vga_de;
wire [7:0] vm_r, vm_g, vm_b;
wire vm_vs;
wire mt32_lcd_pix;
video_freak video_freak
(
	.*,
	.VGA_DE_IN(vga_de),
	.ARX((!ar) ? 12'd4 : (ar - 1'd1)),
	.ARY((!ar) ? 12'd3 : 12'd0),
	.CROP_SIZE((en270p & vcrop_en) ? 10'd270 : 10'd0),
	.CROP_OFF(0),
	.SCALE(status[36:35])
);

////////////////////   CLOCKS   ///////////////////
wire clk_sys;
pll pll
(
	.refclk(CLK_50M),
	.rst(1'b0),
	.outclk_0(clk_sys),
	.outclk_1(CLK_VIDEO)
);

reg ce_28m;
always @(negedge clk_sys) begin
	reg [1:0] div = 2'd2;
	div <= div + 1'd1;
	if(div == 2) div <= 0;
	ce_28m <= !div;
end

// Platform-specific gated clock for the TSConf core. ce_28m is registered on
// the falling edge of clk_sys, so it is stable throughout each selected pulse.
wire fclk;
cyclonev_clkena fclk_clkena
(
	.inclk (clk_sys),
	.ena   (ce_28m),
	.enaout(),
	.outclk(fclk)
);
defparam
	fclk_clkena.clock_type = "Global Clock",
	fclk_clkena.ena_register_mode = "none",
	fclk_clkena.ena_register_power_up = "low";

//////////////////   HPS I/O   ///////////////////
wire [31:0] joy_0;
wire [31:0] joy_1;
wire [1:0] buttons;
wire [7:0] uart_mode;
wire [24:0] ps2_mouse;
wire [15:0] ps2_mouse_ext;
wire [10:0] ps2_key;
wire forced_scandoubler;
wire [21:0] gamma_bus;

wire [31:0] sd_lba0, sd_lba1;
wire [1:0] sd_rd;
wire [1:0] sd_wr;
wire [1:0] sd_ack;
wire [8:0] sd_buff_addr;
wire [7:0] sd_buff_dout;
wire [7:0] sd_buff_din0, sd_buff_din1;
wire sd_buff_wr;
wire [1:0] img_mounted;
wire img_readonly;
wire [63:0] img_size;
wire [64:0] RTC;

wire        mt32_info_req;        // OSD info message: the MT32-pi mode changed (below)
wire  [7:0] mt32_info_val;

wire ioctl_wr;
wire [26:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire ioctl_download;
wire [15:0] ioctl_index;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(2)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),

	.joystick_0(joy_0),
	.joystick_1(joy_1),
	.buttons(buttons),
	.status(status),
	.uart_mode(uart_mode),
	.status_menumask({15'd0,en270p}),
	.info_req(mt32_info_req),
	.info(mt32_info_val),
	.forced_scandoubler(forced_scandoubler),
	.gamma_bus(gamma_bus),

	.RTC(RTC),
	.ps2_mouse(ps2_mouse),
	.ps2_mouse_ext(ps2_mouse_ext),
	.ps2_key(ps2_key),

	.sd_lba('{sd_lba0, sd_lba1}),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din('{sd_buff_din0, sd_buff_din1}),
	.sd_buff_wr(sd_buff_wr),
	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(img_size),

	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wait(moon_ld_wait)
);

// MoonSound wave ROM (yrw801, 2 MB): boot2.rom, or the OSD file entry F2.
// Loading it leaves the machine running (core_dl leaves it out of RESET).
wire moon_ld_act, moon_ld_wr, moon_ld_wait, core_dl, moon_ovf;
opl4_ioctl opl4_ioctl
(
	.ioctl_download(ioctl_download),
	.ioctl_wr(ioctl_wr),
	.ioctl_index(ioctl_index),
	.ioctl_addr(ioctl_addr),
	.ld_act(moon_ld_act),
	.ld_wr(moon_ld_wr),
	.core_dl(core_dl)
);

wire mouse_b0 = cfg_mouse_swap ? ps2_mouse[1] : ps2_mouse[0];
wire mouse_b1 = cfg_mouse_swap ? ps2_mouse[0] : ps2_mouse[1];
wire [28:0] core_mouse = {
	ps2_mouse[24], ps2_mouse_ext[3:0], ps2_mouse[23:8],
	ps2_mouse[7:2], mouse_b1, mouse_b0
};

//////////////////    NVRAM    ///////////////////
// NVRAM settings mirror the BIOS table at CMOS addresses B1-BC. The options
// whose BIOS defaults aren't zero are reordered in the OSD and converted back
// to the values expected by ts-bios.asm.
wire [25:0] nvram_cfg = status[62:37];

function automatic [2:0] nvram_boot_target;
	input [2:0] option;
	begin
		case(option)
			3'd0: nvram_boot_target = 3'd3; // BD boot.$C
			3'd1: nvram_boot_target = 3'd4; // BD sys.rom
			3'd2: nvram_boot_target = 3'd0; // ROM #00
			3'd3: nvram_boot_target = 3'd1; // ROM #04
			default: nvram_boot_target = 3'd2; // RAM #F8
		endcase
	end
endfunction

function automatic [7:0] nvram_cfg_value;
	input [7:0] address;
	input [25:0] cfg;
	begin
		case(address)
			8'hB1: nvram_cfg_value = {6'd0, cfg[1:0]};
			8'hB2: nvram_cfg_value = {5'd0, cfg[17:15]};
			8'hB3: nvram_cfg_value = {7'd0, ~cfg[2]};
			8'hB4: nvram_cfg_value = {5'd0, nvram_boot_target(cfg[7:5])};
			8'hB5: nvram_cfg_value = {6'd0, cfg[9:8]};
			8'hB6: nvram_cfg_value = {5'd0, nvram_boot_target(cfg[12:10])};
			8'hB7: nvram_cfg_value = {6'd0, cfg[14:13]};
			8'hB8: nvram_cfg_value = {6'd0, cfg[4:3] + 2'd1};
			8'hB9: nvram_cfg_value = {5'd0, cfg[20:18]};
			8'hBA: nvram_cfg_value = {7'd0, cfg[21]};
			8'hBB: nvram_cfg_value = {7'd0, cfg[22]};
			8'hBC: nvram_cfg_value = {5'd0, cfg[25:23] + 3'd1};
			default: nvram_cfg_value = 8'd0;
		endcase
	end
endfunction

wire [7:0] nvram_data_out;

localparam [2:0] NVRAM_IDLE     = 3'd0;
localparam [2:0] NVRAM_ADDRESS  = 3'd1;
localparam [2:0] NVRAM_DATA     = 3'd2;
localparam [2:0] NVRAM_CRC_BITS = 3'd3;
localparam [2:0] NVRAM_CRC_LOW  = 3'd4;
localparam [2:0] NVRAM_CRC_HIGH = 3'd5;

reg [2:0] nvram_state = NVRAM_IDLE;
reg [7:0] nvram_address = 8'hB1;
reg [15:0] nvram_crc = 16'hFFFF;
reg [2:0] nvram_crc_bit;
reg [25:0] nvram_cfg_latched;
reg old_status_reset = 1'b0;
reg nvram_initial_load_pending = 1'b1;

wire nvram_initial_load_trigger = nvram_initial_load_pending && old_status_reset && !status[0];
wire nvram_load_trigger = nvram_initial_load_trigger || status[7];
wire nvram_update_active = nvram_initial_load_pending || (nvram_state != NVRAM_IDLE) || nvram_load_trigger;
wire nvram_address_is_cfg = (nvram_address >= 8'hB1) && (nvram_address <= 8'hBC);
wire [7:0] nvram_config_data = nvram_cfg_value(nvram_address, nvram_cfg_latched);
wire [7:0] nvram_crc_data = nvram_address_is_cfg ? nvram_config_data : nvram_data_out;
wire nvram_cmos_wr = ((nvram_state == NVRAM_DATA) && nvram_address_is_cfg) ||
	(nvram_state == NVRAM_CRC_LOW) || (nvram_state == NVRAM_CRC_HIGH);
wire [7:0] nvram_cmos_data =
	(nvram_state == NVRAM_CRC_LOW) ? nvram_crc[7:0] :
	(nvram_state == NVRAM_CRC_HIGH) ? nvram_crc[15:8] :
	nvram_config_data;

// BIOS calculates CRC over B1-E5 (B0/FDDVirt is intentionally excluded) and
// stores it little-endian at E6-E7. Keep the core in reset while updating so
// BIOS never observes a partially written configuration.
always @(posedge clk_sys) begin
	old_status_reset <= status[0];
	if(nvram_initial_load_trigger) nvram_initial_load_pending <= 1'b0;

	case(nvram_state)
		NVRAM_IDLE: begin
			if(nvram_load_trigger) begin
				nvram_cfg_latched <= nvram_cfg;
				nvram_address <= 8'hB1;
				nvram_crc <= 16'hFFFF;
				nvram_state <= NVRAM_ADDRESS;
			end
		end

		NVRAM_ADDRESS: nvram_state <= NVRAM_DATA;

		NVRAM_DATA: begin
			nvram_crc <= nvram_crc ^ {nvram_crc_data, 8'd0};
			nvram_crc_bit <= 3'd0;
			nvram_state <= NVRAM_CRC_BITS;
		end

		NVRAM_CRC_BITS: begin
			nvram_crc <= nvram_crc[15] ?
				({nvram_crc[14:0], 1'b0} ^ 16'h1021) : {nvram_crc[14:0], 1'b0};
			if(nvram_crc_bit == 3'd7) begin
				if(nvram_address == 8'hE5) begin
					nvram_address <= 8'hE6;
					nvram_state <= NVRAM_CRC_LOW;
				end
				else begin
					nvram_address <= nvram_address + 1'd1;
					nvram_state <= NVRAM_ADDRESS;
				end
			end
			else nvram_crc_bit <= nvram_crc_bit + 1'd1;
		end

		NVRAM_CRC_LOW: begin
			nvram_address <= 8'hE7;
			nvram_state <= NVRAM_CRC_HIGH;
		end

		NVRAM_CRC_HIGH: begin
			nvram_state <= NVRAM_IDLE;
		end

		default: nvram_state <= NVRAM_IDLE;
	endcase
end

////////////////////  MAIN  //////////////////////
wire [7:0] R,G,B;
wire HBlank,VBlank;
wire VS,HS;
wire ce_vid;
wire hires;
wire signed [15:0] sound_l,sound_r;
wire midi_out,uart_out;
wire reset_out;

tsconf tsconf
(
	.clk(clk_sys),
	.fclk(fclk),
	.ce(ce_28m),

	.SDRAM_DQ(SDRAM_DQ),
	.SDRAM_A(SDRAM_A),
	.SDRAM_BA(SDRAM_BA),
	.SDRAM_DQML(SDRAM_DQML),
	.SDRAM_DQMH(SDRAM_DQMH),
	.SDRAM_nWE(SDRAM_nWE),
	.SDRAM_nCAS(SDRAM_nCAS),
	.SDRAM_nRAS(SDRAM_nRAS),
	.SDRAM_CKE(SDRAM_CKE),
	.SDRAM_nCS(SDRAM_nCS),
	.SDRAM_CLK(SDRAM_CLK),

	.VRED(R),
	.VGRN(G),
	.VBLU(B),
	.VHSYNC(HS),
	.VVSYNC(VS),
	.VGA_HBLANK(HBlank),
	.VGA_VBLANK(VBlank),
	.VGA_CEPIX(ce_vid),
	.VGA_HIRES(hires),

	.SD_SO(sdmiso),
	.SD_SI(sdmosi),
	.SD_CLK(sdclk),
	.SD_CS_N(sdss),
	.SD_CS2_N(sdss2),

	.SOUND_L(sound_l),
	.SOUND_R(sound_r),

	.RESET(RESET | status[0] | buttons[1] | reset_img | core_dl | nvram_update_active),
	.RESET_OUT(reset_out),
	.RTC(RTC),
	.TAPE_IN(UART_RXD),
	.MIDI_OUT(midi_out),
	.UART_RX(UART_RXD),
	.UART_TX(uart_out),

	.CFG_OUT0(cfg_out0),
	.CFG_60HZ(cfg_60hz),
	.CFG_SCANDOUBLER(1'b0),
	.CFG_VDAC(cfg_vdac),
	.CFG_JOYSTICK1(cfg_joystick1),
	.CFG_JOYSTICK2(cfg_joystick2),
	.CFG_TURBOSOUND_ACB(cfg_turbosound_acb),
	.CFG_AUDIO_BOOST(cfg_audio_boost),

	.PS2_KEY(ps2_key),
	.PS2_MOUSE(core_mouse),
	.JOYSTICK1(joy_0[7:0]),
	.JOYSTICK2(joy_1[7:0]),

	.loader_act(ioctl_download),
	.loader_addr(ioctl_addr[15:0]),
	.loader_do(ioctl_dout),
	.loader_wr(ioctl_wr),
	.loader_cs_rom_main(ioctl_index == 16'h0000),
	.loader_cs_rom_gs(ioctl_index == 16'h0040),

	.CFG_MOONSOUND(status[81]),
	.moon_ld_act(moon_ld_act),
	.moon_ld_wr(moon_ld_wr),
	.moon_ld_addr(ioctl_addr[21:0]),
	.moon_ld_wait(moon_ld_wait),
	.moon_ovf(moon_ovf),
	.DDRAM_ADDR(DDRAM_ADDR),
	.DDRAM_BURSTCNT(DDRAM_BURSTCNT),
	.DDRAM_BUSY(DDRAM_BUSY),
	.DDRAM_DOUT(DDRAM_DOUT),
	.DDRAM_DOUT_READY(DDRAM_DOUT_READY),
	.DDRAM_RD(DDRAM_RD),
	.DDRAM_DIN(DDRAM_DIN),
	.DDRAM_BE(DDRAM_BE),
	.DDRAM_WE(DDRAM_WE),

	.cmos_addr(nvram_address),
	.cmos_do(nvram_cmos_data),
	.cmos_di(nvram_data_out),
	.cmos_wr(nvram_cmos_wr)
);

///////////////////   MT32-pi (USER port) and MidiLink   ///////////////////

// The machine's MIDI out goes two ways: the HPS UART for MidiLink (OSD UART mode = MIDI) and an
// mt32-pi on the USER port (sys/mt32pi.sv; its I2S audio is mixed into AUDIO_L/R by
// rtl/sound/mt32_mix.sv). "Use MT32-pi: No" silences the USER-port Pi only, never MidiLink.
wire [6:0]  mt32_user_out;
wire [15:0] mt32_i2s_l, mt32_i2s_r;
wire        mt32_available, midi_tx_to_pi, midi_line;
wire [7:0]  mt32_mode, mt32_rom, mt32_sf;
wire        mt32_newmode, mt32_lcd_en, mt32_lcd_update;
wire signed [15:0] mix_l, mix_r;

// "Reset Hanging Notes" (status[80], a button) resets the mt32pi link, which makes the Pi drop its notes
wire        mt32_rst = RESET | status[0] | status[80];
// OSD Synth item order (Munt first) -> the module's encoding: 0 FluidSynth, 1 Munt, 2 EmuSC,
// 3 Nuked SC-55, 4 MU50 (the last three need the ckeisc/mt32-pi firmware; a stock Pi plays FluidSynth)
wire  [2:0] mt32_synth_req = (status[73:71] == 3'd0) ? 3'd1 :
                             (status[73:71] == 3'd1) ? 3'd0 : status[73:71];

mt32pi u_mt32pi (
	.CLK_AUDIO(CLK_AUDIO),
	.CLK_VIDEO(CLK_VIDEO),
	.CE_PIXEL(CE_PIXEL),
	.VGA_VS(vm_vs),
	.VGA_DE(vga_de),
	.USER_IN(USER_IN),
	.USER_OUT(mt32_user_out),

	.reset(mt32_rst),
	.midi_tx(midi_tx_to_pi),
	.midi_rx(),

	.mt32_i2s_l(mt32_i2s_l),
	.mt32_i2s_r(mt32_i2s_r),
	.mt32_available(mt32_available),

	.mt32_synth_req(mt32_synth_req),
	.mt32_rom_req(status[75:74]),
	.mt32_sf_req({12'd0, status[79:76]}),
	.mt32_lcd_type(status[68:67]),
	.mt32_hd_size(status[70:69]),

	.mt32_mode(mt32_mode),
	.mt32_rom(mt32_rom),
	.mt32_sf(mt32_sf),
	.mt32_newmode(mt32_newmode),
	.mt32_lcd_en(mt32_lcd_en),
	.mt32_lcd_pix(mt32_lcd_pix),
	.mt32_lcd_update(mt32_lcd_update)
);

// OSD info message ("Show Info: Yes"): which SoundFont / Munt ROM / engine the Pi switched to; the
// index is the 1-based `I,` string of CONF_STR
reg       mt32_newmode_d = 1'b0;
reg       mt32_info_req_r = 1'b0;
reg [7:0] mt32_info_disp = 8'd0;
always @(posedge clk_sys) begin
	mt32_newmode_d <= mt32_newmode;
	mt32_info_req_r <= (mt32_newmode_d ^ mt32_newmode) && (status[66:65] == 2'd1);

	mt32_info_disp <= (mt32_mode == 8'hA2) ? (8'd1 + {4'd0, mt32_sf[3:0]}) :
	                  (mt32_mode == 8'hA1 && mt32_rom == 8'd0) ? 8'd17 :
	                  (mt32_mode == 8'hA1 && mt32_rom == 8'd1) ? 8'd18 :
	                  (mt32_mode == 8'hA1 && mt32_rom == 8'd2) ? 8'd19 :
	                  (mt32_mode == 8'hA3) ? 8'd21 :
	                  (mt32_mode == 8'hA4) ? 8'd22 :
	                  (mt32_mode == 8'hA5) ? 8'd23 : 8'd20;

	if (mt32_rst) begin
		mt32_newmode_d <= mt32_newmode;
		mt32_info_req_r <= 1'b0;
	end
end
assign mt32_info_req = mt32_info_req_r;
assign mt32_info_val = mt32_info_disp;

// The Pi's LCD over the video: "LCD-On" always, "LCD-Auto" for 2 s after each LCD update
reg [31:0] mt32_lcd_timeout = 32'd0;
reg        mt32_lcd_update_d = 1'b0;
reg        mt32_lcd_on = 1'b0;
always @(posedge clk_sys) begin
	mt32_lcd_update_d <= mt32_lcd_update;

	if (mt32_rst) begin
		mt32_lcd_timeout <= 32'd0;
		mt32_lcd_update_d <= mt32_lcd_update;
		mt32_lcd_on <= 1'b0;
	end
	else begin
		if (mt32_lcd_timeout != 0) mt32_lcd_timeout <= mt32_lcd_timeout - 1'd1;

		if (status[66:65] == 2'd2) mt32_lcd_on <= 1'b1;
		else if (status[66:65] != 2'd3) mt32_lcd_on <= 1'b0;
		else begin
			if (mt32_lcd_timeout == 0) mt32_lcd_on <= 1'b0;
			if (mt32_lcd_update_d ^ mt32_lcd_update) begin
				mt32_lcd_on <= 1'b1;
				mt32_lcd_timeout <= 32'd168_000_000;   // 2 s of clk_sys (84 MHz)
			end
		end
	end
end
assign mt32_lcd = mt32_lcd_on & mt32_lcd_en;

mt32_mix u_mt32_mix (
	.clk(CLK_AUDIO),
	.emu_l(sound_l),
	.emu_r(sound_r),
	.pi_l(mt32_i2s_l),
	.pi_r(mt32_i2s_r),
	.pi_available(mt32_available),
	.pi_disable(status[64]),
	.midi_tx(midi_out),
	.uart_mode(uart_mode),
	.audio_l(mix_l),
	.audio_r(mix_r),
	.midi_tx_to_pi(midi_tx_to_pi),
	.uart_txd(midi_line)
);

assign USER_OUT = mt32_user_out;
assign AUDIO_L = mix_l;
assign AUDIO_R = mix_r;
assign AUDIO_S = 1'b1;
assign AUDIO_MIX = status[4:3];

// UART mode MIDI = the MidiLink line (unmuted); the machine's serial port keeps modes 1 and 2
assign UART_TXD = (uart_mode == 3) ? midi_line :
	                  (uart_mode == 1 || uart_mode == 2) ? uart_out : 1'b1;

assign DDRAM_CLK      = clk_sys;   // the rest comes from tsconf's MoonSound

// steadily lit: MoonSound dropped a write or a chip sample (until reset)
assign LED_USER = sd_act_v | ioctl_download | moon_ovf;
assign LED_DISK = {1'b1, sd_act_p};

//////////////////   VIDEO   ///////////////////
reg [7:0] R_r,G_r,B_r;
reg HBlank_r,VBlank_r,HS_r,VS_r;
reg ce_vid_r;
always @(posedge CLK_VIDEO) begin
	R_r <= R;
	G_r <= G;
	B_r <= B;
	HBlank_r <= HBlank;
	VBlank_r <= VBlank;
	HS_r <= HS;
	VS_r <= VS;
	ce_vid_r <= ce_vid;
end

reg VSync,HSync;
always @(posedge CLK_VIDEO) begin
	HSync <= HS_r;
	if(~HSync & HS_r) VSync <= VS_r;
end

reg ce_pix_native = 0;
always @(posedge CLK_VIDEO) begin
	reg old_ce = 0;
	old_ce <= ce_vid_r;
	ce_pix_native <= ~old_ce & ce_vid_r;
end

reg ce_pix_fixed_14 = 0;
always @(posedge CLK_VIDEO) begin
	reg [1:0] ce_fixed_div = 3'd3;
	ce_fixed_div <= ce_fixed_div + 1'd1;
	ce_pix_fixed_14 <= !ce_fixed_div;
end

reg [1:0] hires_sync = 0;
reg seen_hires = 0;
reg ce_pix_force_14mhz = 0;
reg VSync_old = 0;

// scaler requires a constant pixel rate within a frame
always @(posedge CLK_VIDEO) begin
	hires_sync <= {hires_sync[0],hires};
	VSync_old <= VSync;

	if(~VSync_old & VSync) begin
		ce_pix_force_14mhz <= seen_hires;
		seen_hires <= hires_sync[1];
	end
	else if(hires_sync[1]) begin
		seen_hires <= 1;
	end
end

wire ce_pix = ce_pix_force_14mhz ? ce_pix_fixed_14 : ce_pix_native;

assign VGA_SL = {scale == 3,scale == 2};
video_mixer #(.GAMMA(1)) video_mixer
(
	.CLK_VIDEO(CLK_VIDEO),
	.CE_PIXEL(CE_PIXEL),
	.ce_pix(ce_pix),
	.scandoubler(scale || forced_scandoubler),
	.hq2x(scale == 1),
	.gamma_bus(gamma_bus),
	.R(R_r),
	.G(G_r),
	.B(B_r),
	.HSync(HSync),
	.VSync(VSync),
	.HBlank(HBlank_r),
	.VBlank(VBlank_r),
	.HDMI_FREEZE(HDMI_FREEZE),
	.freeze_sync(),
	.VGA_R(vm_r),
	.VGA_G(vm_g),
	.VGA_B(vm_b),
	.VGA_VS(vm_vs),
	.VGA_HS(VGA_HS),
	.VGA_DE(vga_de)
);

// the MT32-pi LCD picture over the video ("Show Info: LCD-On / LCD-Auto"), see below
assign VGA_VS = vm_vs;
wire mt32_lcd;
assign VGA_R = mt32_lcd ? {{2{mt32_lcd_pix}}, vm_r[7:2]} : vm_r;
assign VGA_G = mt32_lcd ? {{2{mt32_lcd_pix}}, vm_g[7:2]} : vm_g;
assign VGA_B = mt32_lcd ? {{2{mt32_lcd_pix}}, vm_b[7:2]} : vm_b;

//////////////////   SD   ///////////////////
wire sdclk;
wire sdmosi;
wire sdss, sdss2;

reg reset_img;
reg [1:0] vsd_sel = 0;
always @(posedge clk_sys) begin
	integer reset_timeout = 0;
	if(reset_timeout) reset_timeout <= reset_timeout - 1;
	else reset_img <= 0;

	if(img_mounted[0]) vsd_sel[0] <= |img_size;
	if(img_mounted[1]) vsd_sel[1] <= |img_size;
	if(|img_mounted) begin
		reset_img <= 1;
		reset_timeout <= 10000000;
	end
end

wire vsdmiso0, vsdmiso1;
wire sdmiso = (vsd_sel == 2'b00) ? SD_MISO :
	(vsd_sel[0] & !sdss)  ? vsdmiso0 :
	(vsd_sel[1] & !sdss2) ? vsdmiso1 :
	!SD_CS ? SD_MISO : 1'b1;

sd_card sd_card0
(
	.clk_sys(clk_sys),
	.reset(reset_out),
	.clk_spi(clk_sys),
	.sdhc(1'b1),
	.img_mounted(img_mounted[0]),
	.img_size(img_size),
	.sd_lba(sd_lba0),
	.sd_rd(sd_rd[0]),
	.sd_wr(sd_wr[0]),
	.sd_ack(sd_ack[0]),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din0),
	.sd_buff_wr(sd_buff_wr),
	.sck(sdclk),
	.ss(~vsd_sel[0] | sdss),
	.mosi(sdmosi),
	.miso(vsdmiso0)
);

sd_card sd_card1
(
	.clk_sys(clk_sys),
	.reset(reset_out),
	.clk_spi(clk_sys),
	.sdhc(1'b1),
	.img_mounted(img_mounted[1]),
	.img_size(img_size),
	.sd_lba(sd_lba1),
	.sd_rd(sd_rd[1]),
	.sd_wr(sd_wr[1]),
	.sd_ack(sd_ack[1]),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din1),
	.sd_buff_wr(sd_buff_wr),
	.sck(sdclk),
	.ss(~vsd_sel[1] | sdss2),
	.mosi(sdmosi),
	.miso(vsdmiso1)
);

assign SD_CS = (vsd_sel == 2'b00) ? sdss :
	(vsd_sel == 2'b01) ? sdss2 :
	(vsd_sel == 2'b10) ? sdss : 1'b1;
assign SD_SCK = sdclk & ~SD_CS;
assign SD_MOSI = sdmosi & ~SD_CS;

wire virt_sel = (vsd_sel[0] & !sdss) | (vsd_sel[1] & !sdss2);
wire phys_sel = !SD_CS;

reg sd_act_v, sd_act_p;
always @(posedge clk_sys) begin
	reg old_mosi,old_miso;
	integer activity_timeout_v = 0;
	integer activity_timeout_p = 0;
	old_mosi <= sdmosi;
	old_miso <= sdmiso;

	sd_act_v <= 0;
	if(activity_timeout_v < 1000000) begin
		activity_timeout_v <= activity_timeout_v + 1;
		sd_act_v <= 1;
	end

	sd_act_p <= 0;
	if(activity_timeout_p < 1000000) begin
		activity_timeout_p <= activity_timeout_p + 1;
		sd_act_p <= 1;
	end

	if((old_mosi ^ sdmosi) || (old_miso ^ sdmiso)) begin
		if(virt_sel) activity_timeout_v <= 0;
		if(phys_sel) activity_timeout_p <= 0;
	end
end

endmodule
