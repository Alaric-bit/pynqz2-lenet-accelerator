import json, pathlib, re
G = pathlib.Path(r'D:/fpga_projects/ai_nn_accelerator/software/lenet/golden')
labels = [7, 2, 1, 0, 4, 1, 4, 9]
stages = ["input_int8", "conv1_acc_int32", "pool1_int8", "conv2_acc_int32", "pool2_int8",
          "fc1_acc_int32", "fc1_int8", "fc2_acc_int32", "fc2_int8", "logits_int32"]
names = ["input", "conv1_acc", "pool1", "conv2_acc", "pool2",
         "fc1_acc", "fc1_int8", "fc2_acc", "fc2_int8", "logits"]

def rd(p, bits):
    vals = []
    for tok in p.read_text().split():
        if tok.startswith('//') or tok.startswith('@'):
            continue
        v = int(tok, 16)
        mask = (1 << bits) - 1
        v &= mask
        if v & (1 << (bits - 1)):
            v -= 1 << bits
        vals.append(v)
    return vals

out = {"labels": labels, "inputs": [], "stages0": {}}
for k, lab in enumerate(labels):
    d = G / ("img%d_label%d" % (k, lab))
    out["inputs"].append(rd(d / "input_int8.mem", 8))
    if k == 0:
        for s, n in zip(stages, names):
            bits = 8 if s.endswith("int8") else 32
            out["stages0"][n] = rd(d / (s + ".mem"), bits)
dst = pathlib.Path(r'D:/fpga_projects/ai_nn_lenet/pynq_deploy/board_golden.json')
dst.write_text(json.dumps(out))
print("wrote", dst, dst.stat().st_size, "bytes")
print("sizes", [len(x) for x in out["inputs"]], {n: len(v) for n, v in out["stages0"].items()})
