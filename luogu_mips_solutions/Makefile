MIPS_PREFIX ?= mips-mti-elf-
CC          := $(MIPS_PREFIX)gcc
LD          := $(MIPS_PREFIX)ld
OBJCOPY     := $(MIPS_PREFIX)objcopy
OBJDUMP     := $(MIPS_PREFIX)objdump

CPPFLAGS    := -I.
ASFLAGS     := -mips32r2 -mno-abicalls -mno-shared -EL -nostdlib -nostdinc -G0 -msoft-float -g
LDFLAGS     := -nostdlib -EL -static -Ttext 0x80100000 -e _start
OUT         := build
PROGRAMS    := $(patsubst problems/%.s,%,$(wildcard problems/*.s))

.PHONY: all clean list $(PROGRAMS)
.SECONDARY:

all: $(PROGRAMS)

list:
	@printf '%s\n' $(PROGRAMS)

$(PROGRAMS): %: $(OUT)/%.bin

$(OUT):
	mkdir -p $(OUT)

$(OUT)/%.o: problems/%.s runtime.inc | $(OUT)
	$(CC) $(CPPFLAGS) $(ASFLAGS) -x assembler-with-cpp -c -o $@ $<

$(OUT)/%.elf: $(OUT)/%.o
	$(LD) $(LDFLAGS) -o $@ $<

$(OUT)/%.bin: $(OUT)/%.elf
	$(OBJCOPY) -j .text -O binary $< $@

clean:
	rm -rf $(OUT)
