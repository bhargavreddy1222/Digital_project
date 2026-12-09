# UART + Hamming(7,4) + ALU on PYNQ-Z2

Digital course project (IIST). A PC sends two 8-bit operands and an opcode to the PYNQ-Z2 over UART. Every byte on the wire is a Hamming(7,4) codeword, so the FPGA can correct any single flipped bit in a byte. The FPGA decodes the packet, runs it through an 8-bit ALU (ADD / SUB / MUL), re-encodes the result and flags with Hamming, and sends them back.

Built in Vivado for the PYNQ-Z2 (Zynq XC7Z020, 125 MHz `sysclk`).

## Block diagram

```mermaid
flowchart LR
    PC["PC<br/>host/uart_alu_host.py"] -- "UART 9600 8N1<br/>Hamming(7,4) bytes" --> RX["UART_rx"]
    RX --> DEC["hamming_dec<br/>single-bit correction"]
    DEC --> ALU["alu_8bit_add_sub<br/>ADD / SUB / MUL"]
    ALU --> ENC["hamming_enc"]
    ENC --> TX["UART_tx"]
    TX -- "result + Z N C V flags" --> PC
    ALU --> LED["LEDs on board"]
```

## Protocol

Each UART byte is one Hamming(7,4) codeword: `{0, c7 c6 c5 c4 c3 c2 c1}`.

| Position | 7 | 6 | 5 | 4 | 3 | 2 | 1 |
|---|---|---|---|---|---|---|---|
| Content | d3 | d2 | d1 | p4 | d0 | p2 | p1 |

- p1 = d0 ^ d1 ^ d3
- p2 = d0 ^ d2 ^ d3
- p4 = d1 ^ d2 ^ d3

- **PC → FPGA (5 bytes):** `op`, `A[7:4]`, `A[3:0]`, `B[7:4]`, `B[3:0]`
- **FPGA → PC (3 bytes):** `R[7:4]`, `R[3:0]`, `{Z, N, C, V}`

| opcode | Operation | C / V meaning |
|---|---|---|
| `00` | ADD | carry / signed overflow |
| `01` | SUB | borrow / signed overflow |
| `10` | MUL (unsigned, low 8 bits) | product didn't fit in 8 bits |
| `11` | reserved (result 0) | — |

## Board I/O (PYNQ-Z2)

| Signal | Pin | Use |
|---|---|---|
| `sysclk` | H16 | 125 MHz clock |
| `uart_rx` / `uart_tx` | Y18 / Y19 | UART to the PC (USB-UART adapter) |
| `btn[0]` | D19 | Reset |
| `btn[1]` | D20 | Resync UART |
| `btn[2]` | L20 | Clear status |
| `sw[1:0]` | M19, M20 | What the LEDs show |
| `led[3:0]` | M14, N16, P14, R14 | Output display |

LED display, selected by `sw[1:0]`:

| `sw` | LEDs show |
|---|---|
| `00` | result low nibble |
| `01` | result high nibble |
| `10` | flags `{Z, N, C, V}` |
| `11` | `{frame error seen, correction seen, opcode}` |

## Repo layout

```
Digital_project.xpr                  Vivado project (open this)
Digital_project.srcs/
  sources_1/new/
    overall.v                        top: top_uart_hamming_alu
    Uart_rec.v / Uart_trans.v        UART_rx / UART_tx (9600 baud)
    hamming_enc.v / hamming.v        Hamming(7,4) encoder / decoder
    Alu_8bit.v                       alu_8bit_add_sub
  sources_1/bd/PROJECT/              block design (top + VIO for debugging)
  sim_1/new/
    tb_final.v                       unit tests: UART loopback, Hamming, ALU
    sim.v                            tb_top_uart_hamming_alu: full-system self-checking TB
  constrs_1/new/uart_cons.xdc        pins + timing constraints
build_and_check.tcl                  synth -> impl -> bitstream -> reports -> sim
host/uart_alu_host.py                PC-side driver / self-test
```

## Build

1. Open `Digital_project.xpr` in Vivado.
2. Generate the bitstream and program the board, **or** run the full flow from the Tcl console:
   ```tcl
   source {<path-to-repo>/build_and_check.tcl}
   ```
   The script has `set root C:/Users/bharg/Documents/verilog/Digital_project` at the top. Change it if you cloned the repo somewhere else. Reports land in `reports/`.

## Run the host script

```bash
pip install pyserial
python host/uart_alu_host.py COM5                 # interactive, e.g. "100 + 27", "5 - 10"
python host/uart_alu_host.py COM5 --selftest 200  # random tests against a software model
python host/uart_alu_host.py --fake               # no board, software model only
```

In interactive mode, `flip 2 4` flips bit 4 of byte 2 in the next packet so you can watch the Hamming correction work. The host script currently covers ADD and SUB.

## Results

- Synthesis, implementation and bitstream all complete.
- Timing met at 125 MHz: WNS = 2.910 ns, WHS = 0.124 ns.
