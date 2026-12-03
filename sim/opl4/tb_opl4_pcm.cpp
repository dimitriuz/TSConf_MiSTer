// tb_opl4_pcm.cpp - ps_opl4_pcm against the MoonPcm reference vectors
// (Plan 6 Task 9).
//
// Reads the stream tools/moonpcm-vectors.cpp printed:
//
//   moonpcm-vectors 1
//   rom-crc32 <hex>          checksum of the ROM image the model ran on
//   case <name>
//   w <sample> <reg> <val>   a MoonPcm::write(reg, val) BEFORE sample <sample>
//   s <L> <R>                the model's genPcm output sample
//
// The bench rebuilds the same synthetic ROM (tools/moon-synth.h - the very
// header the vector tool used) and refuses a checksum mismatch, then replays
// every case through ps_opl4_pcm: cfg 0 gets the clock increment the binder
// would write (clock_increment(33868800) >> 8), every vector write becomes
// the slot's registered stroke pair (port[0] = 0 latches the register,
// port[0] = 1 writes - the MoonSound bus halves the fabric carries in
// port[2:0]), and the wave port terminates in a fixed-latency model of the
// arbiter client over the ROM image plus a 1 MB RAM mirror that persists
// across cases exactly like the model's shared ram buffer.
//
// Each write batch for sample s is pushed right after the DUT's smp_stb of
// s-1; the engine only starts a chip window with an empty queue, so the
// writes land before that window's chipStep - the vector's ordering. The
// sample grid itself comes from ps_snd_cen inside the DUT (33.8688 MHz / 768
// = 44.1 kHz out of the 105 MHz bench clock), so every smp_stb is one
// chipStep, matching the model's setRate(44100) ratio of exactly 1<<16.
//
// PASS: every |RTL - model| <= --max-mae (default 0: the port claims
// bit-exactness; the task gate allows 2 LSB), f_of never fires, and the wave
// port never leaves the two moon windows.
#include <verilated.h>
#include "Vps_opl4_pcm.h"

#include "moon-synth.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace {

// opl4_map.svh, qword addresses
constexpr uint32_t kRamQ = (1u << 20) / 8;   // MoonPcm::RAM_SIZE mirror
constexpr uint32_t kQMoonRom = 0x06000000u;
constexpr uint32_t kQMoonRam = 0x06080000u;

struct Ev {
    uint32_t sample;
    uint8_t reg, val;
};
struct Ref {
    std::string name;
    std::vector<Ev> ev;
    std::vector<std::pair<int16_t, int16_t>> smp;
};

uint32_t crc32_of(const uint8_t* p, size_t n) {
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) {
        crc ^= p[i];
        for (int k = 0; k < 8; k++) crc = (crc >> 1) ^ (0xEDB88320u & (~(crc & 1) + 1));
    }
    return ~crc;
}

std::vector<Ref> parse(const char* path, uint32_t* rom_crc) {
    std::vector<Ref> out;
    FILE* f = std::fopen(path, "r");
    if (!f) {
        std::fprintf(stderr, "tb_opl4_pcm: cannot open %s\n", path);
        std::exit(2);
    }
    char line[256];
    bool hdr = false;
    while (std::fgets(line, sizeof line, f)) {
        unsigned c;
        int l, r;
        unsigned s, rg, v;
        char name[128];
        if (std::strncmp(line, "moonpcm-vectors 1", 17) == 0) hdr = true;
        else if (std::sscanf(line, "rom-crc32 %x", &c) == 1) *rom_crc = c;
        else if (std::sscanf(line, "case %127s", name) == 1) {
            out.emplace_back();
            out.back().name = name;
        } else if (std::sscanf(line, "w %u %u %u", &s, &rg, &v) == 3 && !out.empty())
            out.back().ev.push_back({s, (uint8_t)rg, (uint8_t)v});
        else if (std::sscanf(line, "s %d %d", &l, &r) == 2 && !out.empty())
            out.back().smp.push_back({(int16_t)l, (int16_t)r});
    }
    std::fclose(f);
    if (!hdr || out.empty()) {
        std::fprintf(stderr, "tb_opl4_pcm: %s is not a vector file\n", path);
        std::exit(2);
    }
    return out;
}

}  // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string vec = "opl4.vec";
    std::string rom_file;   // --rom: a real ROM image (2 or 4 MB) instead of moon-synth.h's
    long long max_mae = 0;
    long long first_n = 0;  // --first N: print the first N mismatching samples
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--vec") && i + 1 < argc) vec = argv[++i];
        else if (!strcmp(argv[i], "--max-mae") && i + 1 < argc)
            max_mae = atoll(argv[++i]);
        else if (!strcmp(argv[i], "--rom") && i + 1 < argc) rom_file = argv[++i];
        else if (!strcmp(argv[i], "--first") && i + 1 < argc) first_n = atoll(argv[++i]);
    }

    uint32_t rom_crc = 0;
    auto cases = parse(vec.c_str(), &rom_crc);
    std::vector<uint8_t> rom;
    if (rom_file.empty()) {
        rom.assign(moon::kRomSize, 0);
        moon::build_rom(rom.data());
    } else {
        FILE* rf = std::fopen(rom_file.c_str(), "rb");
        if (!rf) { std::fprintf(stderr, "tb_opl4_pcm: cannot open %s\n", rom_file.c_str()); return 2; }
        std::fseek(rf, 0, SEEK_END);
        long sz = std::ftell(rf);
        std::fseek(rf, 0, SEEK_SET);
        if (sz != (2l << 20) && sz != (4l << 20)) {
            std::fprintf(stderr, "tb_opl4_pcm: %s must be 2 or 4 MB\n", rom_file.c_str());
            return 2;
        }
        rom.assign((size_t)sz, 0);
        if (std::fread(rom.data(), 1, rom.size(), rf) != rom.size()) return 2;
        std::fclose(rf);
    }
    const uint32_t kRomQ = (uint32_t)(rom.size() / 8);
    if (crc32_of(rom.data(), rom.size()) != rom_crc) {
        std::fprintf(stderr,
                     "tb_opl4_pcm: ROM image CRC %08x != vectors %08x - rebuild "
                     "the vectors with the current moon-synth.h\n",
                     crc32_of(rom.data(), rom.size()), rom_crc);
        return 2;
    }
    std::vector<uint8_t> ram(1u << 20, 0);

    auto top = std::make_unique<Vps_opl4_pcm>();
    top->mem_grant = 1;
    top->mem_wready = 1;

    // DDR client model, one transaction at a time: mem_req is level; the
    // response (rvalid for reads, done together, rdata) is presented on the
    // edge after the request was accepted and held until done clears req -
    // the arbiter's single-beat contract.
    bool ddr_pending = false;
    uint64_t ddr_rdata = 0;
    bool ddr_we = false;
    long long ddr_bad = 0;
    // DDR_LAT=N (debug): hold each response N extra cycles, a stand-in for
    // the real arbiter's queueing behind the video/audio readers.
    const int ddr_lat = getenv("DDR_LAT") ? atoi(getenv("DDR_LAT")) : 0;
    int ddr_wait = 0;
    long long ddr_reads = 0;

    auto cycle = [&]() {
        if (ddr_pending && ddr_wait > 0) {
            ddr_wait--;
            top->mem_rvalid = 0;
            top->mem_done = 0;
        } else if (ddr_pending) {
            top->mem_rvalid = ddr_we ? 0 : 1;
            top->mem_done = 1;
            top->mem_rdata = ddr_rdata;
        } else {
            top->mem_rvalid = 0;
            top->mem_done = 0;
        }
        top->clk = 0;
        top->eval();
        if (!ddr_pending && top->mem_req) {
            // accept: capture the request, compute the beat, apply writes
            uint32_t a = top->mem_addr;
            ddr_we = top->mem_we;
            ddr_rdata = 0;
            const char* br = "?";
            if (a >= kQMoonRam && a < kQMoonRam + kRamQ) {
                uint32_t q = a - kQMoonRam;
                br = ddr_we ? "WR" : "RR";
                if (ddr_we) {
                    for (int i = 0; i < 8; i++)
                        if (top->mem_ben & (1u << i))
                            ram[q * 8 + i] = (uint8_t)(top->mem_wdata >> (8 * i));
                } else {
                    for (int i = 0; i < 8; i++)
                        ddr_rdata |= (uint64_t)ram[q * 8 + i] << (8 * i);
                }
            } else if (a >= kQMoonRom && a < kQMoonRom + kRomQ) {
                uint32_t q = a - kQMoonRom;
                br = "RO";
                for (int i = 0; i < 8; i++)
                    ddr_rdata |= (uint64_t)rom[q * 8 + i] << (8 * i);
            } else {
                br = "BA";
                ddr_bad++;
            }
            ddr_pending = true;
            ddr_wait = ddr_lat;
            ddr_reads++;
            if (getenv("DDR_TRACE"))
                std::fprintf(stderr, "DDR %s a=%08x we=%d d=%016llx b=%02x\n",
                             br, a, (int)ddr_we,
                             (unsigned long long)(ddr_we ? top->mem_wdata
                                    : ddr_rdata),
                             top->mem_ben);
        }
        top->clk = 1;
        top->eval();
        // done was accepted when the DUT dropped req
        if (ddr_pending && !top->mem_req) ddr_pending = false;
    };

    // clock_increment(33868800) for the 105 MHz grid, >> 8 per slot convention
    // CLK_HZ: the clock the DUT runs on in the core (TSConf clk_sys, 84 MHz)
    const uint64_t clk_hz = getenv("CLK_HZ") ? strtoull(getenv("CLK_HZ"), 0, 10) : 84000000ull;
    const uint32_t ci = (uint32_t)((((uint64_t)33868800u) << 32) / clk_hz);

    long long grand = 0, worst = 0, total = 0;
    int fails = 0;
    for (auto& c : cases) {
        // fresh chip; the RAM image is shared across cases like the model's
        top->reset = 1;
        top->rst = 0;
        top->wr = 0;
        top->port = 0;
        top->data = 0;
        top->cfg = 0;
        top->cfg_idx = 0;
        top->cfg_val = 0;
        for (int i = 0; i < 6; i++) cycle();
        top->reset = 0;
        cycle();
        // cfg 0: the chip clock
        top->cfg = 1;
        top->cfg_idx = 0;
        top->cfg_val = ci >> 8;
        cycle();
        top->cfg = 0;
        cycle();
        // cfg 1: the chip's ROM size (2 MB factory layout unless --rom says more)
        top->cfg = 1;
        top->cfg_idx = 1;
        top->cfg_val = (uint32_t)rom.size();
        cycle();
        top->cfg = 0;
        cycle();

        size_t wi = 0;
        long long shown = 0;
        long long n = 0, sum = 0, mx = 0;
        bool broke = false;
        for (size_t s = 0; s < c.smp.size() && !broke; s++) {
            // this sample's writes: port 2/0 latches the register, port 3/1
            // performs the write, one idle cycle between (registered port)
            while (wi < c.ev.size() && c.ev[wi].sample == s) {
                top->wr = 1;
                top->port = 0;
                top->data = c.ev[wi].reg;
                cycle();
                top->wr = 0;
                cycle();
                top->wr = 1;
                top->port = 1;
                top->data = c.ev[wi].val;
                cycle();
                top->wr = 0;
                top->port = 0;
                wi++;
            }
            bool got = false;
            for (int t = 0; t < 60000; t++) {
                cycle();
                if (top->smp_stb) { got = true; break; }
            }
            if (!got) {
                std::fprintf(stderr, "%s: no smp_stb before timeout at sample %zu\n",
                             c.name.c_str(), s);
                broke = true;
                break;
            }
            long long dl = (int16_t)top->smp_l - c.smp[s].first;
            long long dr = (int16_t)top->smp_r - c.smp[s].second;
            if (dl < 0) dl = -dl;
            if (dr < 0) dr = -dr;
            long long d = dl > dr ? dl : dr;
            sum += d;
            n++;
            if (d > mx) mx = d;
            if (d != 0 && shown < first_n) {
                std::fprintf(stderr, "%s: MISMATCH s=%zu rtl=(%d,%d) ref=(%d,%d)\n",
                             c.name.c_str(), s, (int16_t)top->smp_l,
                             (int16_t)top->smp_r, c.smp[s].first, c.smp[s].second);
                shown++;
            }
            if (d > max_mae && mx == d && d != 0)
                std::fprintf(stderr, "%s: s=%zu rtl=(%d,%d) ref=(%d,%d)\n",
                             c.name.c_str(), s, (int16_t)top->smp_l,
                             (int16_t)top->smp_r, c.smp[s].first, c.smp[s].second);
        }
        double mae = n ? (double)sum / (double)n : 0.0;
        bool ok = n > 0 && (long long)mae <= max_mae && mx <= max_mae && !top->f_of &&
                  !broke;
        printf("%-18s reads=%lld n=%lld mae=%.3f max=%lld f_of=%d %s\n", c.name.c_str(), ddr_reads, n, mae,
               mx, (int)top->f_of, ok ? "PASS" : "FAIL");
        if (!ok) fails++;
        grand += sum;
        total += n;
        if (mx > worst) worst = mx;
    }

    if (getenv("RAMDUMP"))
        std::fprintf(stderr, "RAM[0..11]: %02x %02x %02x %02x %02x %02x %02x "
                             "%02x %02x %02x %02x %02x\n",
                     ram[0], ram[1], ram[2], ram[3], ram[4], ram[5], ram[6],
                     ram[7], ram[8], ram[9], ram[10], ram[11]);
    if (ddr_bad) {
        std::fprintf(stderr, "tb_opl4_pcm: %lld accesses outside the moon windows\n",
                     ddr_bad);
        fails++;
    }
    printf("total n=%lld mae=%.4f worst=%lld -> %s\n", total,
           total ? (double)grand / (double)total : 0.0, worst,
           fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
