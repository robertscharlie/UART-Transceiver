`timescale 1ns / 1ps
// UART receiver: 8N1 framing (1 start bit, 8 data bits LSB-first,
// 1 stop bit), no parity.
//
// `baud_tick_x16` is expected to pulse 16 times per bit period (i.e.
// driven by baud_gen with OVERSAMPLE=16). This lets the receiver find
// the falling edge of the start bit and then sample every following
// bit at its centre (tick count 7 of 0..15).

module uart_rx (
    input  wire       clk,
    input  wire       rst_n,        // active-low synchronous reset
    input  wire       baud_tick_x16,
    input  wire       rx,
    output reg  [7:0] data_out,
    output reg        data_valid,   // one-cycle pulse when a byte is ready
    output reg        frame_error   // one-cycle pulse if the stop bit was not 1
);

    localparam [1:0] IDLE  = 2'd0,
                      START = 2'd1,
                      DATA  = 2'd2,
                      STOP  = 2'd3;

    // Two-flop synchronizer on the async serial input, plus the
    // previous sample so we can detect the start bit's falling edge.
    reg rx_meta, rx_sync, rx_prev;

    always @(posedge clk) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
            rx_prev <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
            rx_prev <= rx_sync;
        end
    end

    wire start_edge = rx_prev & ~rx_sync; // falling edge: idle(1) -> start(0)

    reg [1:0] state;
    reg [3:0] os_count;   // 0..15 position within the current bit period
    reg [2:0] bit_idx;    // which data bit (0=LSB) is being received
    reg [7:0] shift_reg;
    reg       start_ok;
    reg       stop_sample;

    always @(posedge clk) begin
        if (!rst_n) begin
            state       <= IDLE;
            os_count    <= 4'd0;
            bit_idx     <= 3'd0;
            shift_reg   <= 8'd0;
            start_ok    <= 1'b0;
            stop_sample <= 1'b1;
            data_out    <= 8'd0;
            data_valid  <= 1'b0;
            frame_error <= 1'b0;
        end else begin
            data_valid  <= 1'b0;
            frame_error <= 1'b0;

            case (state)
                IDLE: begin
                    os_count <= 4'd0;
                    if (start_edge)
                        state <= START;
                end

                // Sample at the middle of the start bit to reject noise
                // glitches, but keep counting to the full period (count
                // 15) before moving on, so the start bit occupies its
                // whole nominal length and bit 0 lines up with the next
                // period's centre -- same two-step pattern as DATA/STOP.
                START: if (baud_tick_x16) begin
                    if (os_count == 4'd7)
                        start_ok <= ~rx_sync;

                    if (os_count == 4'd15) begin
                        os_count <= 4'd0;
                        if (start_ok) begin
                            bit_idx <= 3'd0;
                            state   <= DATA;
                        end else begin
                            state <= IDLE;
                        end
                    end else begin
                        os_count <= os_count + 1'b1;
                    end
                end

                // Sample each data bit at its centre (count 7), LSB first;
                // roll over to the next bit period at count 15.
                DATA: if (baud_tick_x16) begin
                    if (os_count == 4'd7)
                        shift_reg[bit_idx] <= rx_sync;

                    if (os_count == 4'd15) begin
                        os_count <= 4'd0;
                        if (bit_idx == 3'd7)
                            state <= STOP;
                        else
                            bit_idx <= bit_idx + 1'b1;
                    end else begin
                        os_count <= os_count + 1'b1;
                    end
                end

                // Sample the stop bit at its centre; publish the byte
                // once the full frame period has elapsed.
                STOP: if (baud_tick_x16) begin
                    if (os_count == 4'd7)
                        stop_sample <= rx_sync;

                    if (os_count == 4'd15) begin
                        os_count <= 4'd0;
                        state    <= IDLE;
                        if (stop_sample) begin
                            data_out   <= shift_reg;
                            data_valid <= 1'b1;
                        end else begin
                            frame_error <= 1'b1;
                        end
                    end else begin
                        os_count <= os_count + 1'b1;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
