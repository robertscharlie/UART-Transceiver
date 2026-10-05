`timescale 1ns / 1ps
// Self-checking testbench for the UART transceiver.
//
// Loops uart_tx's serial output straight into uart_rx's serial input,
// drives a set of test bytes through the transmitter, and checks that
// the receiver reproduces each byte exactly (data_valid pulses with
// the correct data_out, no frame_error). Dumps a VCD for GTKWave.
//
// Clock/baud numbers are chosen for fast simulation, not real
// hardware timing: CLK_FREQ=1.536MHz, BAUD_RATE=9600 gives an exact
// 160-cycle bit period (10-cycle x16 oversample tick). A real board
// clock (e.g. 50MHz) at a low baud rate would take far more simulated
// cycles per byte for no extra verification value.

module uart_tb;

    localparam CLK_FREQ  = 1_536_000;
    localparam BAUD_RATE = 9600;
    localparam CLK_PERIOD = 1_000_000_000 / CLK_FREQ; // ns, = 651ns (rounded)

    reg clk;
    reg rst_n;

    // ---- DUT interconnect ----
    wire baud_tick_tx;
    wire baud_tick_rx16;

    reg  [7:0] tx_data;
    reg        tx_start;
    wire       tx_busy;
    wire       tx_done;
    wire       serial_line;

    wire [7:0] rx_data;
    wire       rx_valid;
    wire       rx_frame_error;

    // ---- clock ----
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ---- baud generators ----
    baud_gen #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE),
        .OVERSAMPLE(1)
    ) u_baud_tx (
        .clk      (clk),
        .rst_n    (rst_n),
        .baud_tick(baud_tick_tx)
    );

    baud_gen #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE),
        .OVERSAMPLE(16)
    ) u_baud_rx (
        .clk      (clk),
        .rst_n    (rst_n),
        .baud_tick(baud_tick_rx16)
    );

    // ---- DUTs ----
    uart_tx u_tx (
        .clk      (clk),
        .rst_n    (rst_n),
        .baud_tick(baud_tick_tx),
        .start    (tx_start),
        .data_in  (tx_data),
        .tx       (serial_line),
        .busy     (tx_busy),
        .done     (tx_done)
    );

    uart_rx u_rx (
        .clk          (clk),
        .rst_n        (rst_n),
        .baud_tick_x16(baud_tick_rx16),
        .rx           (serial_line),   // loopback: tx serial out -> rx serial in
        .data_out     (rx_data),
        .data_valid   (rx_valid),
        .frame_error  (rx_frame_error)
    );

    // ---- scoreboard ----
    integer errors;
    integer sent_count;
    integer recv_count;

    task send_and_check(input [7:0] test_byte);
        integer timeout;
        begin
            // drive one clk-wide start pulse
            @(posedge clk);
            tx_data  <= test_byte;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;
            sent_count = sent_count + 1;

            // wait for the receiver to produce a byte, with a watchdog
            // so a stuck design fails fast instead of hanging forever
            timeout = 0;
            while (rx_valid !== 1'b1 && timeout < (CLK_FREQ / BAUD_RATE) * 20) begin
                @(posedge clk);
                timeout = timeout + 1;
            end

            if (rx_valid !== 1'b1) begin
                $display("[%0t] FAIL: byte 0x%02h never arrived at receiver (timeout)", $time, test_byte);
                errors = errors + 1;
            end else begin
                recv_count = recv_count + 1;
                if (rx_frame_error) begin
                    $display("[%0t] FAIL: frame_error asserted for byte 0x%02h", $time, test_byte);
                    errors = errors + 1;
                end else if (rx_data !== test_byte) begin
                    $display("[%0t] FAIL: sent 0x%02h, received 0x%02h", $time, test_byte, rx_data);
                    errors = errors + 1;
                end else begin
                    $display("[%0t] PASS: byte 0x%02h received correctly", $time, test_byte);
                end
            end

            // let the line return to idle before sending the next byte
            @(posedge clk);
        end
    endtask

    integer i;
    reg [7:0] test_vectors [0:7];

    // ---- back-to-back burst stress test ----
    // Sends a run of bytes with only a busy-to-busy gap (no waiting for
    // the receiver in between), so each new start bit lands at a
    // different phase relative to uart_rx's bit-boundary tracking. This
    // guards against exactly the kind of start/data phase-drift bug the
    // receiver's start-bit detection had during development.
    localparam BURST_LEN = 5;
    reg [7:0] burst_expected [0:BURST_LEN-1];
    integer   burst_ptr;
    reg       burst_active;

    always @(posedge clk) begin
        if (!rst_n) begin
            burst_ptr <= 0;
        end else if (burst_active && rx_valid) begin
            if (rx_frame_error) begin
                $display("[%0t] FAIL: burst byte %0d - frame_error asserted", $time, burst_ptr);
                errors = errors + 1;
            end else if (rx_data !== burst_expected[burst_ptr]) begin
                $display("[%0t] FAIL: burst byte %0d - sent 0x%02h, received 0x%02h",
                          $time, burst_ptr, burst_expected[burst_ptr], rx_data);
                errors = errors + 1;
            end else begin
                $display("[%0t] PASS: burst byte %0d (0x%02h) received correctly",
                          $time, burst_ptr, rx_data);
                recv_count = recv_count + 1;
            end
            burst_ptr <= burst_ptr + 1;
        end
    end

    task send_burst_byte(input [7:0] b);
        begin
            @(posedge clk);
            while (tx_busy) @(posedge clk);
            tx_data  <= b;
            tx_start <= 1'b1;
            @(posedge clk);
            tx_start <= 1'b0;
            sent_count = sent_count + 1;
        end
    endtask

    initial begin
        $dumpfile("uart_tb.vcd");
        $dumpvars(0, uart_tb);

        errors       = 0;
        sent_count   = 0;
        recv_count   = 0;
        tx_data      = 8'h00;
        tx_start     = 1'b0;
        rst_n        = 1'b0;
        burst_active = 1'b0;

        test_vectors[0] = 8'h00; // all zeros
        test_vectors[1] = 8'hFF; // all ones
        test_vectors[2] = 8'hA5; // alternating 10100101
        test_vectors[3] = 8'h5A; // alternating 01011010
        test_vectors[4] = 8'h01; // single low bit set
        test_vectors[5] = 8'h80; // single high bit set
        test_vectors[6] = "U";   // ASCII 0x55, alternating pattern
        test_vectors[7] = 8'h3C;

        burst_expected[0] = 8'h12;
        burst_expected[1] = 8'h34;
        burst_expected[2] = 8'hE7;
        burst_expected[3] = 8'h00;
        burst_expected[4] = 8'hFF;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (4) @(posedge clk);

        for (i = 0; i < 8; i = i + 1)
            send_and_check(test_vectors[i]);

        burst_active = 1'b1;
        for (i = 0; i < BURST_LEN; i = i + 1)
            send_burst_byte(burst_expected[i]);

        // give the last byte time to fully arrive
        repeat ((CLK_FREQ / BAUD_RATE) * 12) @(posedge clk);
        burst_active = 1'b0;

        if (burst_ptr != BURST_LEN) begin
            $display("[%0t] FAIL: only %0d of %0d burst bytes arrived", $time, burst_ptr, BURST_LEN);
            errors = errors + 1;
        end

        $display("--------------------------------------------------");
        $display("Sent: %0d  Received: %0d  Errors: %0d", sent_count, recv_count, errors);
        if (errors == 0 && recv_count == sent_count)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: TESTS FAILED");
        $display("--------------------------------------------------");

        $finish;
    end

    // global watchdog in case something hangs completely
    initial begin
        #(CLK_PERIOD * 200000);
        $display("RESULT: TESTS FAILED (global timeout, simulation hung)");
        $finish;
    end

endmodule
