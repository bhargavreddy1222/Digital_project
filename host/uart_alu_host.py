#!/usr/bin/env python3
"""
PC-side driver for top_uart_hamming_alu (PYNQ-Z2 UART + Hamming(7,4) + ALU).

Protocol (matches overall.v):
  every UART byte = one Hamming(7,4) codeword, byte = {0, c7 c6 c5 c4 c3 c2 c1}
  codeword positions: 7=d3 6=d2 5=d1 4=p4 3=d0 2=p2 1=p1

  PC  -> FPGA (5 bytes): op, A[7:4], A[3:0], B[7:4], B[3:0]     op 0 = ADD, 1 = SUB
  FPGA -> PC  (3 bytes): R[7:4], R[3:0], {Z,N,C,V}

Install:   pip install pyserial
Run:       python uart_alu_host.py COM5            (interactive)
           python uart_alu_host.py COM5 --selftest 200
           python uart_alu_host.py --fake          (no board, software model of the FPGA)

Interactive commands:
  100 + 27        add            5 - 10        subtract (numbers can be -128..255)
  flip 2 4        flip bit 4 of byte 2 in the NEXT packet (shows error correction)
  q               quit
"""
import argparse
import random
import sys
import time

BAUD = 9600


# ---------------------------------------------------------------- Hamming(7,4)
def hamming_encode(nib):
    """4-bit nibble -> UART byte {0, c7..c1} (bit k-1 holds position k)."""
    d0, d1, d2, d3 = [(nib >> i) & 1 for i in range(4)]
    c = [0] * 8                       # c[1..7]
    c[3], c[5], c[6], c[7] = d0, d1, d2, d3
    c[1] = d0 ^ d1 ^ d3
    c[2] = d0 ^ d2 ^ d3
    c[4] = d1 ^ d2 ^ d3
    return sum(c[k] << (k - 1) for k in range(1, 8))


def hamming_decode(byte):
    """UART byte -> (nibble, error_position). error_position 0 = clean."""
    c = [0] + [(byte >> (k - 1)) & 1 for k in range(1, 8)]
    s1 = c[1] ^ c[3] ^ c[5] ^ c[7]
    s2 = c[2] ^ c[3] ^ c[6] ^ c[7]
    s4 = c[4] ^ c[5] ^ c[6] ^ c[7]
    syn = (s4 << 2) | (s2 << 1) | s1
    if syn:
        c[syn] ^= 1
    return (c[7] << 3) | (c[6] << 2) | (c[5] << 1) | c[3], syn


# ---------------------------------------------------------------- reference ALU
def alu_model(op, a, b):
    if op == 0:
        t = a + b
        r = t & 0xFF
        c = t >> 8
        v = int((a < 128) == (b < 128) and (r < 128) != (a < 128))
    else:
        r = (a - b) & 0xFF
        c = int(a < b)                        # borrow
        v = int((a < 128) != (b < 128) and (r < 128) != (a < 128))
    return r, {"Z": int(r == 0), "N": r >> 7, "C": c, "V": v}


def signed8(x):
    return x - 256 if x & 0x80 else x


# ---------------------------------------------------------------- link
def build_packet(op, a, b, flip=None):
    nibs = [op & 1, a >> 4, a & 0xF, b >> 4, b & 0xF]
    pkt = [hamming_encode(n) for n in nibs]
    if flip is not None:
        byte_i, bit_i = flip
        pkt[byte_i] ^= 1 << bit_i
    return bytes(pkt)


def parse_reply(reply):
    (rh, e0), (rl, e1), (fl, e2) = (hamming_decode(x) for x in reply)
    result = (rh << 4) | rl
    flags = {"Z": fl >> 3 & 1, "N": fl >> 2 & 1, "C": fl >> 1 & 1, "V": fl & 1}
    corrected = [i for i, e in enumerate((e0, e1, e2)) if e]
    return result, flags, corrected


class FakeFPGA:
    """Software stand-in for the board, so the script can be tried without hardware."""
    def __init__(self):
        self.out = b""

    def reset_input_buffer(self):
        self.out = b""

    def write(self, data):
        nibs = [hamming_decode(x)[0] for x in data]
        op, a, b = nibs[0] & 1, (nibs[1] << 4) | nibs[2], (nibs[3] << 4) | nibs[4]
        r, f = alu_model(op, a, b)
        fl = (f["Z"] << 3) | (f["N"] << 2) | (f["C"] << 1) | f["V"]
        self.out = bytes(hamming_encode(n) for n in (r >> 4, r & 0xF, fl))

    def read(self, n):
        data, self.out = self.out[:n], self.out[n:]
        return data

    def close(self):
        pass


def transact(port, op, a, b, flip=None):
    port.reset_input_buffer()
    port.write(build_packet(op, a, b, flip))
    reply = port.read(3)
    if len(reply) != 3:
        raise TimeoutError(f"got {len(reply)}/3 reply bytes - check wiring, baud, "
                           "or press BTN1 (resync) on the board")
    return parse_reply(reply)


def to_u8(x):
    if not -128 <= x <= 255:
        raise ValueError("numbers must be in -128..255")
    return x & 0xFF


# ---------------------------------------------------------------- modes
def interactive(port):
    print(__doc__.split("Interactive commands:")[1])
    flip = None
    while True:
        try:
            line = input("alu> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            return
        if not line:
            continue
        if line.lower() in ("q", "quit", "exit"):
            return
        parts = line.split()
        try:
            if parts[0].lower() == "flip":
                flip = (int(parts[1]), int(parts[2]))
                if not (0 <= flip[0] <= 4 and 0 <= flip[1] <= 7):
                    raise ValueError("byte 0..4, bit 0..7")
                print(f"  next packet: bit {flip[1]} of byte {flip[0]} will be flipped")
                continue
            if len(parts) != 3 or parts[1] not in "+-":
                raise ValueError("format: A + B  or  A - B")
            a, b = to_u8(int(parts[0], 0)), to_u8(int(parts[2], 0))
            op = 0 if parts[1] == "+" else 1
            sent_flip = flip
            result, flags, corrected = transact(port, op, a, b, flip)
            flip = None
        except (ValueError, IndexError) as e:
            print(f"  ?? {e}")
            continue
        except TimeoutError as e:
            print(f"  !! {e}")
            continue

        exp, exp_flags = alu_model(op, a, b)
        ok = (result == exp and flags == exp_flags)
        fstr = " ".join(f"{k}={v}" for k, v in flags.items())
        print(f"  {parts[0]} {parts[1]} {parts[2]} = {result} (signed {signed8(result)}, 0x{result:02X})   {fstr}"
              f"   {'OK' if ok else 'MISMATCH, expected ' + str(exp) + ' ' + str(exp_flags)}")
        if sent_flip:
            print(f"  (byte {sent_flip[0]} was sent with bit {sent_flip[1]} flipped - "
                  f"FPGA corrected it; LED view sw=11 shows corrected_seen)")
        if corrected:
            print(f"  note: reply bytes {corrected} had a bit error, corrected on the PC side")


def selftest(port, n):
    fails = 0
    flipped = 0
    t0 = time.time()
    for i in range(n):
        op, a, b = random.randint(0, 1), random.randint(0, 255), random.randint(0, 255)
        flip = (random.randint(0, 4), random.randint(0, 6)) if random.random() < 0.5 else None
        flipped += flip is not None
        try:
            result, flags, _ = transact(port, op, a, b, flip)
        except TimeoutError as e:
            print(f"[{i}] {e}")
            fails += 1
            continue
        exp, exp_flags = alu_model(op, a, b)
        if result != exp or flags != exp_flags:
            fails += 1
            print(f"[{i}] FAIL op={op} A={a} B={b} flip={flip}: got {result} {flags}, "
                  f"expected {exp} {exp_flags}")
    print(f"{n} packets ({flipped} with a 1-bit error injected), {fails} failures, "
          f"{time.time() - t0:.1f} s  ->  {'PASS' if fails == 0 else 'FAIL'}")
    return fails == 0


def main():
    ap = argparse.ArgumentParser(description="PC driver for the PYNQ-Z2 UART+Hamming+ALU project")
    ap.add_argument("port", nargs="?", help="serial port, e.g. COM5 or /dev/ttyUSB0")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument("--selftest", type=int, metavar="N", help="send N random packets and check them")
    ap.add_argument("--fake", action="store_true", help="no board: use a software model of the FPGA")
    args = ap.parse_args()

    if args.fake:
        port = FakeFPGA()
        print("Using software model (no board).")
    else:
        if not args.port:
            ap.error("give a serial port (e.g. COM5), or use --fake")
        try:
            import serial
        except ImportError:
            sys.exit("pyserial missing:  pip install pyserial")
        port = serial.Serial(args.port, args.baud, bytesize=8, parity="N", stopbits=1, timeout=1)
        time.sleep(0.1)

    try:
        if args.selftest:
            ok = selftest(port, args.selftest)
            sys.exit(0 if ok else 1)
        interactive(port)
    finally:
        port.close()


if __name__ == "__main__":
    main()
