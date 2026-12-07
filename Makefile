PROJECT_NAME = soc_picorv32
TOP_LEVEL_PROJECT = top_$(PROJECT_NAME)

DIR_BUILD = build
DIR_BUILD_PROJECT = $(DIR_BUILD)_$(PROJECT_NAME)

# Synthesis and place-and-route run from build/$(DIR_BUILD_PROJECT).
DIR_RTL = ../../rtl
DIR_TCL = ../../tcl
DIR_CONS = ../../cons
DIR_XDC = $(DIR_CONS)/xdc
DIR_PCF = ../../cons/pcf

BOARD = icesugarv15
PCF_FILENAME = $(TOP_LEVEL_PROJECT)_$(BOARD).pcf
BITSTREAM_FILENAME = $(TOP_LEVEL_PROJECT).bin

export PROJECT_NAME TOP_LEVEL_PROJECT DIR_BUILD DIR_BUILD_PROJECT
export DIR_RTL DIR_TCL DIR_CONS DIR_XDC DIR_PCF BOARD

.PHONY: all build syn pnr bit prog sim clean cleanall

all: bit
build: bit

syn:
	if not exist $(DIR_BUILD) mkdir $(DIR_BUILD)
	cd $(DIR_BUILD) && if not exist $(DIR_BUILD_PROJECT) mkdir $(DIR_BUILD_PROJECT)
	cd $(DIR_BUILD) && cd $(DIR_BUILD_PROJECT) && yosys -m slang -c $(DIR_TCL)/$(PROJECT_NAME)/build-yosys.tcl

pnr: syn
	cd $(DIR_BUILD) && cd $(DIR_BUILD_PROJECT) && nextpnr-ice40 --up5k --package sg48 --json $(TOP_LEVEL_PROJECT)_netlist.json --pcf $(DIR_PCF)/$(PCF_FILENAME) --asc $(TOP_LEVEL_PROJECT).asc

bit: pnr
	cd $(DIR_BUILD) && cd $(DIR_BUILD_PROJECT) && if not exist bitstream mkdir bitstream
	cd $(DIR_BUILD) && cd $(DIR_BUILD_PROJECT) && icepack $(TOP_LEVEL_PROJECT).asc bitstream/$(BITSTREAM_FILENAME)

prog: bit
	icesprog $(DIR_BUILD)/$(DIR_BUILD_PROJECT)/bitstream/$(BITSTREAM_FILENAME)

# Focused RTL simulation: verify the AXI display register drives the TM1638
# display bytes for -500355- and verifies the module LEDs turn on and off.
sim:
	if not exist $(DIR_BUILD) mkdir $(DIR_BUILD)
	iverilog -g2012 -s axi_tm1638_tb -o $(DIR_BUILD)/axi_tm1638_tb.vvp rtl/soc_picorv32/peripherals/axi_tm1638.v sim/axi_tm1638_tb.v
	vvp $(DIR_BUILD)/axi_tm1638_tb.vvp

clean:
	if exist "$(DIR_BUILD)/$(DIR_BUILD_PROJECT)" rmdir /S /Q "$(DIR_BUILD)/$(DIR_BUILD_PROJECT)"
	if exist "$(DIR_BUILD)/axi_tm1638_tb.vvp" del /Q "$(DIR_BUILD)/axi_tm1638_tb.vvp"

cleanall:
	if exist "$(DIR_BUILD)" rmdir /S /Q "$(DIR_BUILD)"
