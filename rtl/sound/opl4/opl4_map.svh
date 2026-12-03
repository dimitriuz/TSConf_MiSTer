// OPL4 wave memory in the HPS DDR3. Included inside module bodies.
// DDRAM_ADDR is a qword address (byte address >> 3). Byte base 0x30000000:
// above the Linux memory and clear of the framework's scaler buffers, the
// window MiSTer cores conventionally use for their own data.
// The engine's names (PS_*) are kept so ps_opl4_pcm.sv stays unmodified
// below its include line.
localparam [28:0] OPL4_DDR_BASE_Q   = 29'h06000000;            // byte 0x30000000
localparam [28:0] PS_Q_MOON_ROM     = OPL4_DDR_BASE_Q;         // 4 MB window, yrw801 uses 2 MB
localparam [28:0] PS_Q_MOON_RAM     = OPL4_DDR_BASE_Q + 29'h80000;  // byte +0x400000, 1 MB SRAM
