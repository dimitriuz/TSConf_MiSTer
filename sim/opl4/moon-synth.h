// Plan 6 Task 9: the YMF278B reference model's synthetic world.
//
// One ROM image + case list shared by tools/moonpcm-vectors.cpp (the MoonPcm
// golden run) and fpga/sim/tb_opl4_pcm.cpp (the RTL bench), so both see the
// exact same 2 MB sample ROM and the same write traces.
//
// The map is MoonPcm.cpp verbatim: wave number register 0x08+ch (bit 8 from
// 0x20+ch bit 0), header = 12 bytes at 12*wave (bank >= 1: 512K*bank +
// 12*(wave-384), reached only for wave >= 384), sample memory at
// {b0[5:0], b1, b2}, looppos = (b3, b4) << 16, endpos = (-(b5, b6)) << 16,
// bytes 7..11 cached into regs 0x80/0x98/0xB0/0xC8/0xE0+ch by loadWave, and
// the key on/off bit living in the pan register write 0x68+ch bit 7.
#ifndef MOON_SYNTH_H
#define MOON_SYNTH_H
#include <stdint.h>
#include <string.h>

#include <vector>

namespace moon {

inline constexpr uint32_t kRomSize = 2u * 1024 * 1024;

struct Write {
    uint32_t sample;
    uint8_t reg;
    uint8_t val;
};

struct Case {
    const char* name;
    std::vector<Write> writes;
    uint32_t samples;
};

inline void wr(std::vector<Write>& w, uint32_t s, uint8_t r, uint8_t v) {
    w.push_back({s, r, v});
}

// Builds the synthetic 2 MB wave ROM. header(num, fmt, start, len, loop,
// cache7..11) writes the 12-byte wave header exactly where MoonPcm::loadWave
// reads it (bank 0: 12 * num). fmt: 0 = 8-bit, 1/3 = 12-bit pair-packed,
// 2 = 16-bit big-endian.
inline void header(uint8_t* rom, uint32_t num, uint32_t fmt, uint32_t start,
                   uint32_t len, uint32_t loop, uint8_t c7, uint8_t c8,
                   uint8_t c9, uint8_t c10, uint8_t c11) {
    uint8_t* h = rom + 12 * num;
    h[0] = static_cast<uint8_t>((fmt << 6) | ((start >> 16) & 0x3F));
    h[1] = static_cast<uint8_t>(start >> 8);
    h[2] = static_cast<uint8_t>(start);
    h[3] = static_cast<uint8_t>(loop >> 8);
    h[4] = static_cast<uint8_t>(loop);
    const uint16_t negLen = static_cast<uint16_t>(0u - len);
    h[5] = static_cast<uint8_t>(negLen >> 8);
    h[6] = static_cast<uint8_t>(negLen);
    h[7] = c7;    // reg 0x80+ch: LFO step (5:3) / PM depth (2:0)
    h[8] = c8;    // reg 0x98+ch: rate A (7:4) / D (3:0)
    h[9] = c9;    // reg 0xB0+ch: sustain level (7:4) / rate S (3:0)
    h[10] = c10;  // reg 0xC8+ch: KS (7:4) / rate R (3:0)
    h[11] = c11;  // reg 0xE0+ch: AM depth (2:0)
}

inline void build_rom(uint8_t* rom) {
    memset(rom, 0, kRomSize);
    // wave 0: 8-bit rising saw, 100 samples, wraps at 0. Attack 12, decay 6,
    // sustain level A rate 4, release 4, no LFO.
    header(rom, 0, 0, 0x1000, 100, 0, 0x00, 0xC6, 0xA4, 0x04, 0x00);
    for (uint32_t i = 0; i < 100; i++)
        rom[0x1000 + i] = static_cast<uint8_t>(28 + (i * 5) ^ 0x7B);
    // wave 1: 12-bit pair-packed, 40 samples, loop 5, LFO step 19 + PM 3 +
    // AM 2 running.
    header(rom, 1, 1, 0x2005, 40, 5, 0x12, 0xA7, 0xB3, 0x05, 0x02);
    for (uint32_t i = 0; i < 40; i += 2) {  // 12-bit pairs, 3 bytes per pair
        const uint32_t a = (i * 257u) & 0xFFF, b = (4095u - i * 101u) & 0xFFF;
        rom[0x2005 + i / 2 * 3 + 0] = static_cast<uint8_t>(a >> 4);
        rom[0x2005 + i / 2 * 3 + 1] =
            static_cast<uint8_t>(((a & 0xF) << 4) | (b >> 8));
        rom[0x2005 + i / 2 * 3 + 2] = static_cast<uint8_t>(b);
    }
    // wave 2: 16-bit big-endian, 64 samples, loop 10.
    header(rom, 2, 2, 0x3000, 64, 10, 0x00, 0xD5, 0xF6, 0x0F, 0x00);
    for (uint32_t i = 0; i < 64; i++) {
        const uint16_t v =
            static_cast<uint16_t>(1200 * i - 38000 + ((i & 8) ? 4000 : 0));
        rom[0x3000 + i * 2 + 0] = static_cast<uint8_t>(v >> 8);
        rom[0x3000 + i * 2 + 1] = static_cast<uint8_t>(v);
    }
}

// One note on channel ch: fnum/oct/TL, then the wave load (which re-caches
// the LFO/rate registers from the header), then the direct TL write, then the
// key-on stroke 0x68+ch bit 7 (pan 0, r68 extra bits OR-ed in).
inline void note(std::vector<Write>& w, uint32_t at, int ch, uint32_t wave,
                 int fnum, int oct, int tl, uint8_t r68 = 0) {
    wr(w, at, static_cast<uint8_t>(0x20 + ch),
       static_cast<uint8_t>(((fnum & 0x7F) << 1) | ((wave >> 8) & 1)));
    wr(w, at, static_cast<uint8_t>(0x38 + ch),
       static_cast<uint8_t>(((oct & 0xF) << 4) | ((fnum >> 7) & 7)));
    wr(w, at, static_cast<uint8_t>(0x50 + ch),
       static_cast<uint8_t>((tl << 1) & 0xFE));
    wr(w, at, static_cast<uint8_t>(0x08 + ch),
       static_cast<uint8_t>(wave & 0xFF));
    wr(w, at, static_cast<uint8_t>(0x50 + ch),
       static_cast<uint8_t>(((tl << 1) & 0xFE) | 1));  // level direct
    wr(w, at, static_cast<uint8_t>(0x68 + ch), static_cast<uint8_t>(0x80 | r68));
}

// case one_note_8bit: channel 0 plays the 8-bit wave from a cold start - the
// loadWave header read, the 8-bit fetch lane, the attack through decay into
// the sustain hold, and the 100-sample wrap-around.
inline Case case_one_note_8bit() {
    Case c;
    c.name = "one_note_8bit";
    note(c.writes, 0, 0, 0, 0x120, 2, 0x30);
    c.samples = 900;
    return c;
}

// case loop_16bit: a wave RAM sample uploaded through the memory-access
// registers. reg 2 = 0x11: header bank 4 (the RAM at 0x200000) + the memory
// write enable; the pointer regs 3/4/5 start at 0x200000 and reg 6 pushes
// 12 header bytes + 64 big-endian sample bytes. Channel 1 (wave 384 = 0x80 |
// bit 8 from reg 0x21) loops it 10 samples deep.
inline Case case_loop_16bit() {
    Case c;
    c.name = "loop_16bit";
    wr(c.writes, 0, 0x02, 0x11);  // bank 4 + memory write
    wr(c.writes, 0, 0x03, 0x20);  // pointer 0x200000
    wr(c.writes, 0, 0x04, 0x00);
    wr(c.writes, 0, 0x05, 0x00);
    static const uint8_t hdr[12] = {0xA0, 0x00, 0x10, 0x00, 0x0A,
                                    0xFF, 0xC0, 0x00, 0xD4, 0xF5, 0x05, 0x00};
    for (uint8_t b : hdr) wr(c.writes, 0, 0x06, b);
    for (uint32_t i = 0; i < 64; i++) {  // 64 big-endian samples
        const uint16_t v =
            static_cast<uint16_t>(1400 * i - 42000 + ((i & 16) ? 9000 : 0));
        wr(c.writes, 0, 0x06, static_cast<uint8_t>(v >> 8));
        wr(c.writes, 0, 0x06, static_cast<uint8_t>(v & 0xFF));
    }
    wr(c.writes, 0, 0x02, 0x10);         // memory write off, bank 4 held
    // wave 384: number 0x80 + bit 8 through reg 0x21 bit 0 (note() does the
    // extended bit), header lands at 0x200000 + (384-384)*12.
    note(c.writes, 0, 1, 384, 0x0C8, 1, 0x2A);
    c.samples = 1500;
    return c;
}

// case envelope_release: channel 2, 16-bit wave 2 in its loop, key-off after
// the attack has peaked: the release ramp, the EG_QUIET cutoff and the
// channel falling out of the active mask are the test.
inline Case case_envelope_release() {
    Case c;
    c.name = "envelope_release";
    note(c.writes, 0, 2, 2, 0x0C0, 3, 0x28);
    wr(c.writes, 300, 0x6A, 0x00);  // key off (pan 0) -> RELEASE
    c.samples = 820;
    return c;
}

// case one_note_12bit: channel 3, the 12-bit pair-packed wave 1 with the LFO
// running (step 19, PM 3, AM 2): the odd/even 12-bit lanes plus both
// modulation cones in one note.
inline Case case_one_note_12bit() {
    Case c;
    c.name = "one_note_12bit";
    note(c.writes, 0, 3, 1, 0x150, 1, 0x26, 0x20);  // r68 bit5: LFO reset
    c.samples = 900;
    return c;
}

// case multi_out1_pan: three channels summed at once in ctz order - channel 4
// normal, channel 5 panned full right (panL = 0x3FF: silent left), channel 6
// on OUT1 (bit 4: excluded from the DO2 sum but still scanned and released),
// and channel 5 re-keyed mid-song.
inline Case case_multi_out1_pan() {
    Case c;
    c.name = "multi_out1_pan";
    note(c.writes, 0, 4, 2, 0x111, 2, 0x2C);
    note(c.writes, 0, 5, 0, 0x240, 1, 0x1F, 0x07);  // pan 7 -> right only
    note(c.writes, 0, 6, 2, 0x080, 4, 0x30, 0x10);  // OUT1: silent
    wr(c.writes, 450, 0x6D, 0x07);                  // key off ch5
    wr(c.writes, 600, 0x6D, 0x87);                  // and re-key it
    c.samples = 1000;
    return c;
}

// case neg_oct_am: channel 7, wave 2 at octave -2 (nibble 14) with the
// header's RC 0, so the rate correction (oct + RC) * 2 is negative - a
// zero-extended octave makes every envelope rate 32 steps too fast. At 300
// the note, already sounding, gets an LFO step (0x87) and then an AM depth
// (0xE7): the 0xE0 bank must recache channel 7 itself, at that write.
inline Case case_neg_oct_am() {
    Case c;
    c.name = "neg_oct_am";
    note(c.writes, 0, 7, 2, 0x1A0, -2, 0x10);
    wr(c.writes, 300, 0x87, 0x30);   // LFO step index 6, PM 0
    wr(c.writes, 300, 0xE7, 0x07);   // AM depth 7 (0x80)
    c.samples = 1200;
    return c;
}

inline std::vector<Case> all_cases() {
    std::vector<Case> v;
    v.push_back(case_one_note_8bit());
    v.push_back(case_loop_16bit());
    v.push_back(case_envelope_release());
    v.push_back(case_one_note_12bit());
    v.push_back(case_multi_out1_pan());
    v.push_back(case_neg_oct_am());
    return v;
}

}  // namespace moon
#endif
