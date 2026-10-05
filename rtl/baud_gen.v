`timescale 1ns / 1ps
// Baud rate generator: turns the system clock into a single-cycle
// "tick" pulse at the configured baud rate.
//
// The divider counts system clock cycles and pulses `baud_tick` high
// for exactly one clock period every CLK_FREQ/BAUD_RATE cycles.
// uart_tx uses the tick directly to advance one bit per tick.
// uart_rx uses an oversampled tick (16x baud) so it can locate the
// centre of each bit for reliable sampling.

module baud_gen #(
    parameter CLK_FREQ  = 50_000_000, // system clock frequency, Hz
    parameter BAUD_RATE = 600,        // desired baud rate
    parameter OVERSAMPLE = 1          // 1 = tick at baud rate, 16 = tick at 16x baud rate
) (
    input  wire clk,
    input  wire rst_n,      // active-low synchronous reset
    output reg  baud_tick
);

    // Ticks per second we need to generate = BAUD_RATE * OVERSAMPLE.
    // DIVISOR-1 is the terminal count for a free-running counter.
    localparam integer DIVISOR = CLK_FREQ / (BAUD_RATE * OVERSAMPLE);

    localparam integer CNT_WIDTH = $clog2(DIVISOR);

    reg [CNT_WIDTH-1:0] count;

    always @(posedge clk) begin
        if (!rst_n) begin
            count     <= {CNT_WIDTH{1'b0}};
            baud_tick <= 1'b0;
        end else if (count == DIVISOR - 1) begin
            count     <= {CNT_WIDTH{1'b0}};
            baud_tick <= 1'b1;
        end else begin
            count     <= count + 1'b1;
            baud_tick <= 1'b0;
        end
    end

endmodule
