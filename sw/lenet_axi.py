"""lenet_axi.py - PYNQ driver for the full-LeNet AXI-Lite accelerator.

Register map (word offsets from base 0x40000000):
  0x00 CTRL   W bit0=start (also clears sticky done)
  0x04 STATUS R bit0=done sticky, bit1=busy
  0x08 IMG_A  W image address 0..1023
  0x0C IMG_D  W image data (int8 low byte)
  0x10 W_SEL / 0x14 W_A / 0x18 W_D   weight write (mem 0..4)
  0x1C B_SEL / 0x20 B_A / 0x24 B_D   bias write (mem 0..4, int32)
  0x28 RD_SEL W readback select 0..9
  0x2C RD_A   W readback address
  0x30 RD_D   R readback data
  0x34 ARGMAX R predicted class

Readback stages: 0 input, 1 conv1_acc, 2 pool1, 3 conv2_acc, 4 pool2,
5 fc1_acc, 6 fc1_int8, 7 fc2_acc, 8 fc2_int8, 9 logits.
Weights/bias are baked into the bitstream BRAM INIT; PS only writes the image.
"""
from pynq import MMIO

CTRL, STATUS = 0x00, 0x04
IMG_A, IMG_D = 0x08, 0x0C
W_SEL, W_A, W_D = 0x10, 0x14, 0x18
B_SEL, B_A, B_D = 0x1C, 0x20, 0x24
RD_SEL, RD_A, RD_D = 0x28, 0x2C, 0x30
ARGMAX = 0x34

INT8_STAGES = {0, 2, 4, 6, 8}
STAGE_SIZE = {0: 1024, 1: 4704, 2: 1176, 3: 1600, 4: 400,
              5: 120, 6: 120, 7: 84, 8: 84, 9: 10}


def s32(v):
    v &= 0xFFFFFFFF
    return v - (1 << 32) if v & (1 << 31) else v


def s8(v):
    v &= 0xFF
    return v - 256 if v & 0x80 else v


class LenetAxi:
    def __init__(self, base=0x40000000, size=0x1000):
        self.mmio = MMIO(base, size)

    def wr(self, off, val):
        self.mmio.write(off, val & 0xFFFFFFFF)

    def rd(self, off):
        return self.mmio.read(off)

    def load_image(self, pixels):
        assert len(pixels) == 1024
        for i, v in enumerate(pixels):
            self.wr(IMG_A, i)
            self.wr(IMG_D, v & 0xFF)

    def run(self, timeout_s=5.0):
        import time
        self.wr(CTRL, 1)
        t0 = time.time()
        while not (self.rd(STATUS) & 1):
            if time.time() - t0 > timeout_s:
                raise TimeoutError("LeNet run did not finish")
        return self.rd(ARGMAX)

    def read_stage(self, sel):
        self.wr(RD_SEL, sel)
        out = []
        for a in range(STAGE_SIZE[sel]):
            self.wr(RD_A, a)
            v = self.rd(RD_D)
            out.append(s8(v) if sel in INT8_STAGES else s32(v))
        return out
