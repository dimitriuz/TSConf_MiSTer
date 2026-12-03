# Verilator tests of rtl/sound/opl4 (run through tools/vsim.sh):
#   tools/vsim.sh make -C sim/opl4 test
VERILATOR ?= verilator
RTL := ../../rtl/sound/opl4
VFLAGS := --cc --exe --build -Wall -Wno-UNUSED -Wno-DECLFILENAME -I$(RTL) -CFLAGS -std=c++14 -CFLAGS -I$(CURDIR)
PCM_SRC := $(RTL)/ps_opl4_pcm.sv $(RTL)/ps_snd_cen.sv
PCM_DEP := $(PCM_SRC) $(RTL)/ps_opl4_rom.svh $(RTL)/opl4_map.svh

.PHONY: test tb_opl4_pcm tb_opl4_ddr tb_opl4_bus clean
test: tb_opl4_pcm tb_opl4_ddr tb_opl4_bus

tb_opl4_pcm: obj/pcm/Vps_opl4_pcm
	./$< --vec vectors/opl4.vec
	DDR_LAT=30 ./$< --vec vectors/opl4.vec
	DDR_LAT=120 ./$< --vec vectors/opl4.vec

obj/pcm/Vps_opl4_pcm: tb_opl4_pcm.cpp moon-synth.h $(PCM_DEP)
	@mkdir -p obj
	$(VERILATOR) $(VFLAGS) --Mdir obj/pcm --top-module ps_opl4_pcm $(PCM_SRC) $(abspath tb_opl4_pcm.cpp)

tb_opl4_ddr: obj/ddr/Vopl4_ddr
	./$<

obj/ddr/Vopl4_ddr: tb_opl4_ddr.cpp ddr_model.h $(RTL)/opl4_ddr.sv $(RTL)/opl4_map.svh
	@mkdir -p obj
	$(VERILATOR) $(VFLAGS) --Mdir obj/ddr --top-module opl4_ddr $(RTL)/opl4_ddr.sv $(abspath tb_opl4_ddr.cpp)

tb_opl4_bus: obj/bus/Vopl4_bus
	./$<

obj/bus/Vopl4_bus: tb_opl4_bus.cpp ddr_model.h $(RTL)/opl4_bus.sv
	@mkdir -p obj
	$(VERILATOR) $(VFLAGS) --Mdir obj/bus --top-module opl4_bus $(RTL)/opl4_bus.sv $(abspath tb_opl4_bus.cpp)

clean:
	$(RM) -r obj
