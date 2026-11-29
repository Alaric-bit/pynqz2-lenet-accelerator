"""run_lenet_selftest.py - on-board end-to-end MNIST self-test for LeNet overlay.

Run on PYNQ-Z2:
  echo xilinx | sudo -S XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 run_lenet_selftest.py

Checks: 8 golden images -> argmax == label; image 0 additionally compared
layer-by-layer (all 10 readback stages) against software integer golden.
"""
import json
import os
import sys
import time

from pynq import Overlay

from lenet_axi import LenetAxi, STAGE_SIZE

HERE = os.path.dirname(os.path.abspath(__file__))
STAGE_NAMES = ["input", "conv1_acc", "pool1", "conv2_acc", "pool2",
               "fc1_acc", "fc1_int8", "fc2_acc", "fc2_int8", "logits"]


def main():
    with open(os.path.join(HERE, "board_golden.json")) as f:
        g = json.load(f)
    ol = Overlay(os.path.join(HERE, "lenet_accel.bit"))
    ol.download()
    acc = LenetAxi()
    lines = []
    npass = 0
    t0 = time.time()
    for k in range(8):
        label = g["labels"][k]
        acc.load_image(g["inputs"][k])
        pred = acc.run()
        ok = (pred == label)
        npass += ok
        msg = "IMG%d label=%d pred=%d %s" % (k, label, pred, "PASS" if ok else "FAIL")
        print(msg)
        lines.append(msg)
    # deep check on image 0: every layer vs golden
    acc.load_image(g["inputs"][0])
    acc.run()
    deep_err = 0
    for sel in range(10):
        got = acc.read_stage(sel)
        exp = g["stages0"][STAGE_NAMES[sel]]
        bad = [i for i in range(len(exp)) if got[i] != exp[i]]
        deep_err += len(bad)
        msg = "  stage %-9s n=%4d mismatches=%d" % (STAGE_NAMES[sel], len(exp), len(bad))
        print(msg)
        lines.append(msg)
        if bad:
            i = bad[0]
            lines.append("    first[%d] got=%d exp=%d" % (i, got[i], exp[i]))
    dt = time.time() - t0
    summary = "ARGMAX %d/8 PASS; image0 layer mismatches=%d; %.2fs total" % (npass, deep_err, dt)
    print(summary)
    lines.append(summary)
    ok = (npass == 8 and deep_err == 0)
    lines.append("BOARD E2E SELF-TEST " + ("PASSED" if ok else "FAILED"))
    print(lines[-1])
    with open(os.path.join(HERE, "board_lenet_selftest_log.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
