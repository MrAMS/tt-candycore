## How it works

Load 16 packed entries, then issue RUN. Each entry supplies a signed coefficient and a four-bit code for each of two lanes. Both lanes produce a signed 24-bit result. Blocks can be accumulated using a signed eight-bit exponent.

On a rising clock edge with `ena=1` and `uio[0]=1`, the unit accepts the command in `uio[3:1]` and data in `ui[7:0]`. Commands 0 and 1 set the entry index and exponent. Commands 2 and 3 load the low and high bytes of an entry and advance the index after the high byte. The first entry is at index 0. Command 4 runs the block: data bit 0 starts a fresh sum and bit 1 updates the readable results. Use bit 0 for the first block after reset. Command 5 clears the done and error flags.

Select the read register with `uio[7:4]` and sample `uo[7:0]`. Register 0 reports busy, all entries loaded, done, and error in bits 0 through 3. Register 1 holds the result exponent. Registers 2–4 and 5–7 hold the two results, least significant byte first.

## How to test

Hold reset low for two rising edges, then release reset and assert enable. Set exponent 0 and, for each of the 16 entries, write low byte 0x87 followed by high byte 0x59. Issue RUN with data 3. When busy clears and done is set, registers 2–4 should read 0x00, 0x70, 0x00 and registers 5–7 should read 0x00, 0x90, 0xFF. These are +28672 and −28672.

## External hardware

A Tiny Tapeout demo board or equivalent digital I/O controller.
