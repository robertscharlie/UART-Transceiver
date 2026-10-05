# UART Transceiver in Verilog

A UART transmitter and receiver (8N1) written in Verilog, verified with a self-checking testbench in Icarus Verilog.

**Simulation only, not yet synthesised or run on an FPGA.**

## Why

UART is the serial link on almost every microcontroller: one wire in each direction and no shared clock. This project was an exercise in RTL design, building a protocol out of counters, shift registers and state machines, then testing it properly in simulation.

## Overview

`baud_gen` divides the system clock into a one-cycle tick. The transmitter sends one bit per tick: a low start bit, 8 data bits LSB first, then a high stop bit. The receiver runs off a tick 16 times faster. It passes the incoming line through two flip-flops, waits for the falling edge of a start bit, then samples each bit near its middle and checks the stop bit before outputting the byte.

![Timing diagram of one UART frame for 0x55, showing the serial line, receiver state, oversample counter and data_valid](media/frame_waveform.png)

One frame for `0x55`, plotted from the testbench's waveform dump. The orange dots are where the receiver samples the line, at count 7 of its 0–15 counter.

## Modules

| Module | Notes |
|---|---|
| `baud_gen.v` | Clock divider, parameterised on `CLK_FREQ` and `BAUD_RATE`. Outputs a one-cycle tick |
| `uart_tx.v` | Four-state FSM. Shifts out one bit per tick, with `busy` and `done` outputs |
| `uart_rx.v` | Four-state FSM with 16x oversampling. Outputs the byte with `data_valid`, or `frame_error` on a bad stop bit |
| `uart_tb.v` | Self-checking loopback testbench |

## How the receiver works

The receiver gets no clock from the transmitter, so it works out the timing from the line itself. After a falling edge, it counts 16 ticks per bit and does the same two things for every bit: sample the line at count 7, and move on to the next bit at count 15.

- **Start bit:** must still be low when sampled, otherwise it was a glitch and the receiver goes back to idle
- **Data bits:** sampled into a shift register, LSB first
- **Stop bit:** must be high, otherwise `frame_error` pulses instead of `data_valid`

The first version moved on from the start bit at count 7 instead of 15. Every later sample landed half a bit early, so bytes came out shifted or corrupted. Giving the start bit the same two steps as the other bits fixed it.

## Testing

The testbench connects the transmitter's output to the receiver's input and checks 13 bytes: 8 sent one at a time (`0x00`, `0xFF`, `0xA5`, `0x5A`, `0x01`, `0x80`, `0x55`, `0x3C`) and 5 sent back to back. A byte fails if it arrives wrong, raises `frame_error` or times out.

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/). [GTKWave](https://gtkwave.sourceforge.net/) is optional, for viewing the waveform.

```bash
make run     # compile and run the testbench
make wave    # run it, then open the waveform in GTKWave
make clean   # delete the build output
```

Without make:

```bash
mkdir -p sim
iverilog -g2005 -o sim/uart_tb.vvp rtl/baud_gen.v rtl/uart_tx.v rtl/uart_rx.v tb/uart_tb.v
vvp sim/uart_tb.vvp
```

The output should end with:

```
Sent: 13  Received: 13  Errors: 0
RESULT: ALL TESTS PASSED
```

## Project layout

```
rtl/
  baud_gen.v          clock divider, outputs the baud tick
  uart_tx.v           transmitter
  uart_rx.v           receiver
tb/
  uart_tb.v           self-checking loopback testbench
media/
  frame_waveform.png  timing diagram used in this README
Makefile              run, wave and clean targets
```

## Limitations

- Both ends of the loopback share one clock, so the testbench doesn't test clock mismatch between transmitter and receiver.
- 8N1 only, with no parity bit and no buffering.

## Future improvements

- An optional parity bit with a parity error flag
- Running it on an FPGA, with the transmitter wired to a USB-UART adapter so bytes show up in a terminal on a PC

## License

MIT. See [LICENSE](LICENSE).
