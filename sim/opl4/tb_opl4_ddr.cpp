// opl4_ddr: loader writes, RAM clear, engine port, read-back, DDR stalls.
#include <verilated.h>
#include <memory>
#include "Vopl4_ddr.h"
#include "ddr_model.h"

static constexpr uint32_t ROMQ = 0x06000000u, RAMQ = 0x06080000u;
static int fails = 0;
static std::unique_ptr<Vopl4_ddr> top;
static DdrModel ddr;

static void cycle() {
    top->clk = 0; ddr.drive(*top); top->eval();
    ddr.sample(*top);
    top->clk = 1; top->eval();
}
static void idle(int n) { for (int i = 0; i < n; i++) cycle(); }

static void load_byte(uint32_t a, uint8_t d) {
    top->ld_wr = 1; top->ld_addr = a; top->ld_data = d; cycle(); top->ld_wr = 0;
    int t = 0;
    do { cycle(); } while (top->ld_busy && ++t < 2000);
    CHECK(t < 2000, "loader stuck");
}
// engine-style request: level until done
static bool engine(bool we, uint32_t qa, uint64_t wd, uint8_t be, uint64_t* rd) {
    top->e_req = 1; top->e_we = we; top->e_addr = qa; top->e_wdata = wd; top->e_ben = be;
    bool got = false;
    for (int t = 0; t < 3000; t++) {
        cycle();
        if (top->e_rvalid && rd) { *rd = top->e_rdata; got = true; }
        if (top->e_done) {
            cycle();            // the engine drops req on the edge that sees done
            top->e_req = 0; idle(3);
            return we || got;
        }
    }
    top->e_req = 0;
    return false;
}
static int readback(uint32_t a) {
    top->rb_req = 1; top->rb_addr = a;
    for (int t = 0; t < 3000; t++) {
        cycle();
        if (top->rb_done) { int v = top->rb_data; cycle(); top->rb_req = 0; idle(3); return v; }
    }
    top->rb_req = 0;
    return -1;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    top = std::make_unique<Vopl4_ddr>();
    top->reset = 1; idle(4); top->reset = 0; idle(4);
    top->rom_loaded = 1;

    // (a) loader byte into the ROM region: one single-byte write
    long long w0 = ddr.writes;
    load_byte(0x123457, 0x5A);
    CHECK(ddr.writes == w0 + 1, "writes %lld", ddr.writes - w0);
    CHECK(ddr.byte(ROMQ + (0x123457 >> 3), 7) == 0x5A, "lane 7");
    CHECK(ddr.byte(ROMQ + (0x123457 >> 3), 6) != 0x5A && ddr.wr_max == ROMQ + (0x123457 >> 3), "one lane only");

    // (b) clear zeroes exactly the 1 MB SRAM
    ddr.mem.clear(); ddr.writes = 0; ddr.wr_min = 0xFFFFFFFFu; ddr.wr_max = 0;
    top->clr_start = 1; cycle(); top->clr_start = 0; cycle();
    CHECK(top->clr_busy, "clr_busy not set");
    int t = 0;
    while (top->clr_busy && ++t < 4000000) cycle();
    CHECK(!top->clr_busy, "clear never finished");
    CHECK(ddr.writes == 131072 && ddr.wr_min == RAMQ && ddr.wr_max == RAMQ + 131071,
          "range %lld %08x %08x", ddr.writes, ddr.wr_min, ddr.wr_max);
    bool allz = ddr.mem.size() == 131072;
    for (auto& kv : ddr.mem) allz &= kv.second == 0;
    CHECK(allz, "not all zero");

    // (c) engine read and byte write
    ddr.mem[RAMQ + 5] = 0x1122334455667788ull;
    uint64_t rd = 0;
    CHECK(engine(false, RAMQ + 5, 0, 0xFF, &rd) && rd == 0x1122334455667788ull, "read %016llx", (unsigned long long)rd);
    CHECK(engine(true, RAMQ + 5, 0xABABABABABABABABull, 0x04, nullptr), "write done");
    CHECK(ddr.qw(RAMQ + 5) == 0x1122334455AB7788ull, "byte write %016llx", (unsigned long long)ddr.qw(RAMQ + 5));

    // (d) 500 cycles of BUSY: the request survives
    ddr.busy_left = 500; rd = 0; long long r0 = ddr.reads;
    CHECK(engine(false, RAMQ + 5, 0, 0xFF, &rd) && rd == 0x1122334455AB7788ull, "busy read");
    CHECK(ddr.reads == r0 + 1, "reads %lld", ddr.reads - r0);

    // (e) read-back by chip address; beyond the SRAM: FF without DDR traffic
    ddr.mem[RAMQ + (0xABCDE >> 3)] = (uint64_t)0xC3 << (8 * (0xABCDE & 7));
    CHECK(readback(0x2ABCDE) == 0xC3, "ram readback");
    ddr.mem[ROMQ + (0x1ABCDE >> 3)] = (uint64_t)0x7E << (8 * (0x1ABCDE & 7));
    CHECK(readback(0x1ABCDE) == 0x7E, "rom readback");
    r0 = ddr.reads; w0 = ddr.writes;
    CHECK(readback(0x300000) == 0xFF && readback(0x3FFFFF) == 0xFF, "beyond");
    CHECK(ddr.reads == r0 && ddr.writes == w0, "DDR touched");

    // (f) no ROM loaded: ROM reads are all ones for engine and read-back, no DDR
    top->rom_loaded = 0; r0 = ddr.reads;
    rd = 0;
    CHECK(engine(false, ROMQ + 7, 0, 0xFF, &rd) && rd == ~0ull, "empty socket %016llx", (unsigned long long)rd);
    CHECK(readback(0x000100) == 0xFF && ddr.reads == r0, "empty readback");
    CHECK(engine(false, RAMQ + 5, 0, 0xFF, &rd) && rd == 0x1122334455AB7788ull, "ram still read");
    top->rom_loaded = 1;

    // (g) reset during an outstanding read: the late beat is not handed to the next request
    ddr.latency = 40; ddr.mem[RAMQ + 9] = 0x9999999999999999ull;
    top->e_req = 1; top->e_we = 0; top->e_addr = RAMQ + 9; idle(5);
    top->reset = 1; top->e_req = 0; idle(3); top->reset = 0;
    rd = 0;
    CHECK(engine(false, RAMQ + 5, 0, 0xFF, &rd) && rd == 0x1122334455AB7788ull, "stale beat %016llx", (unsigned long long)rd);

    CHECK(ddr.errors == 0, "protocol errors %lld", ddr.errors);
    std::printf("tb_opl4_ddr: %s\n", fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
