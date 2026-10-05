`timescale 1ns / 1ps
// UART transmitter: 8N1 framing (1 start bit, 8 data bits LSB-first,
// 1 stop bit), no parity.
//
// `baud_tick` is expected to pulse once per bit period (i.e. driven by
// baud_gen with OVERSAMPLE=1). One tick = advance to the next bit.

module uart_tx (
    input  wire       clk,
    input  wire       rst_n,     // active-low synchronous reset
    input  wire       baud_tick, // one pulse per bit period
    input  wire       start,     // pulse to begin sending `data_in`
    input  wire [7:0] data_in,
    output reg        tx,        // serial line, idles high
    output reg        busy,      // high from `start` until the stop bit goes out
    output reg        done       // one-cycle pulse as the stop bit goes out; the
                                 // next byte can be started straight away and
                                 // still waits a full bit period
);

    localparam [1:0] IDLE  = 2'd0,
                      START = 2'd1,
                      DATA  = 2'd2,
                      STOP  = 2'd3;

    reg [1:0] state;
    reg [2:0] bit_idx;   // which of the 8 data bits is currently on the line
    reg [7:0] shift_reg;

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= IDLE;
            tx        <= 1'b1;
            busy      <= 1'b0;
            done      <= 1'b0;
            bit_idx   <= 3'd0;
            shift_reg <= 8'd0;
        end else begin
            done <= 1'b0;

            case (state)
                IDLE: begin
                    tx <= 1'b1;
                    if (start) begin
                        shift_reg <= data_in;
                        busy      <= 1'b1;
                        state     <= START;
                    end
                end

                START: begin
                    if (baud_tick) begin
                        tx      <= 1'b0; // start bit
                        bit_idx <= 3'd0;
                        state   <= DATA;
                    end
                end

                DATA: begin
                    if (baud_tick) begin
                        tx        <= shift_reg[0];
                        shift_reg <= {1'b0, shift_reg[7:1]};
                        if (bit_idx == 3'd7)
                            state <= STOP;
                        else
                            bit_idx <= bit_idx + 1'b1;
                    end
                end

                STOP: begin
                    if (baud_tick) begin
                        tx    <= 1'b1; // stop bit
                        busy  <= 1'b0;
                        done  <= 1'b1;
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
