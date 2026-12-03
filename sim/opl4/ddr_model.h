// A small model of the MiSTer DDRAM_* (Avalon-MM) slave: sparse qword memory,
// forced BUSY stretches and a read latency. Single-beat bursts only.
#pragma once
#include <cstdint>
#include <cstdio>
#include <map>

struct DdrModel {
    std::map<uint32_t, uint64_t> mem;
    int latency = 4;       // cycles from an accepted read to DOUT_READY
    int busy_left = 0;     // hold DDRAM_BUSY high for this many cycles
    long long reads = 0, writes = 0, errors = 0;
    uint32_t wr_min = 0xFFFFFFFFu, wr_max = 0;
    int pend = -1;         // cycles until the outstanding read returns
    uint32_t pend_addr = 0;

    uint64_t qw(uint32_t a) const {
        auto it = mem.find(a);
        return it == mem.end() ? 0xDEADBEEFDEADBEEFull : it->second;
    }
    uint8_t byte(uint32_t q, int lane) const { return (uint8_t)(qw(q) >> (8 * lane)); }

    // call with clk low: drives BUSY/DOUT for the coming edge
    template <class T> void drive(T& top) {
        top.DDRAM_BUSY = busy_left > 0;
        top.DDRAM_DOUT_READY = (pend == 0);
        top.DDRAM_DOUT = (pend == 0) ? qw(pend_addr) : 0;
    }
    // call after eval with clk low: samples what the DUT presents to that edge
    template <class T> void sample(T& top) {
        if (pend == 0) pend = -1;
        else if (pend > 0) pend--;
        if (busy_left > 0) { busy_left--; return; }
        if (top.DDRAM_RD) {
            if (pend >= 0 || top.DDRAM_BURSTCNT != 1) errors++;
            pend = latency;
            pend_addr = top.DDRAM_ADDR;
            reads++;
        }
        if (top.DDRAM_WE) {
            if (top.DDRAM_BURSTCNT != 1) errors++;
            uint32_t a = top.DDRAM_ADDR;
            uint64_t v = qw(a);
            for (int i = 0; i < 8; i++)
                if (top.DDRAM_BE & (1u << i)) {
                    v &= ~(0xFFull << (8 * i));
                    v |= (uint64_t)top.DDRAM_DIN & (0xFFull << (8 * i));
                }
            mem[a] = v;
            writes++;
            if (a < wr_min) wr_min = a;
            if (a > wr_max) wr_max = a;
        }
    }
};

#define CHECK(c, ...) do { if (!(c)) { std::printf("FAIL %s:%d ", __FILE__, __LINE__); \
    std::printf(__VA_ARGS__); std::printf("\n"); fails++; } } while (0)
