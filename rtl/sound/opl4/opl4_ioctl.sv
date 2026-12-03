// MoonSound's share of the HPS downloads: which index is the wave ROM, and
// which downloads hold the machine in reset.
//
// The wave ROM is boot2.rom (index #80) or the OSD file entry F2 (index 2,
// with the extension number in bits 15:6).
//
// GPL-2.0-or-later.
`default_nettype none

module opl4_ioctl (
    input  wire        ioctl_download,
    input  wire        ioctl_wr,
    input  wire [15:0] ioctl_index,
    input  wire [26:0] ioctl_addr,

    output wire        ld_act,         // a wave ROM download is running
    output wire        ld_wr,          // byte strobe, inside the 4 MB window
    output wire        core_dl         // a download that resets the machine
);

wire rom_idx = (ioctl_index == 16'h0080) || (ioctl_index[5:0] == 6'd2);

assign ld_act  = ioctl_download && rom_idx;
assign ld_wr   = ld_act && ioctl_wr && (ioctl_addr[26:22] == 5'd0);
assign core_dl = ioctl_download && !rom_idx;

endmodule

`default_nettype wire
