`timescale 1ns / 1ps
//==============================================================================
// Self-checking testbench for top_uart_hamming_alu
//
//   BAUD  = clocks per UART bit. 128 = fast sim. 13020 = real 9600 baud @125 MHz
//   NRAND = number of random packets
//   QUICK = 1 -> only 3 packets (use together with BAUD = 13020)
//   GAP   = idle bit-times between packets in the stream test (see note below)
//
// NOTE on GAP: UART_rx finishes each frame in the middle of the stop bit, so
// GAP = 0 (no idle time between frames) is supported.
//
// The testbench has its OWN Hamming encoder, ALU model and UART receiver, so a
// bug in the DUT modules cannot hide itself.
//==============================================================================
module tb_top_uart_hamming_alu;

    parameter BAUD  = 128;
    parameter NRAND = 200;
    parameter QUICK = 0;
    parameter GAP   = 2;

    localparam integer BIT_NS = BAUD * 8;          // 125 MHz -> 8 ns / clk

    reg        sysclk  = 1'b0;
    reg  [3:0] btn     = 4'b0001;                  // start in reset
    reg  [1:0] sw      = 2'b00;
    reg        uart_rx = 1'b1;
    wire [3:0] led;
    wire       uart_tx;

    top_uart_hamming_alu #(.BAUD_COUNT(BAUD)) dut (
        .sysclk(sysclk), .btn(btn), .sw(sw), .led(led),
        .uart_rx(uart_rx), .uart_tx(uart_tx)
    );

    always #4 sysclk = ~sysclk;                    // posedges at t = 4 mod 8

    integer errors = 0;
    integer tests  = 0;

    //--------------------------------------------------------------------------
    // Reference Hamming(7,4) encoder (parity computed in a loop - independent
    // from the DUT's XOR equations)
    //--------------------------------------------------------------------------
    function [7:0] henc;
        input [3:0] d;
        reg [7:1] c;
        integer p, k;
        reg par;
        begin
            c = 7'd0;
            c[3] = d[0]; c[5] = d[1]; c[6] = d[2]; c[7] = d[3];
            for (p = 1; p <= 4; p = p * 2) begin
                par = 1'b0;
                for (k = 1; k <= 7; k = k + 1)
                    if (((k & p) != 0) && (k != p)) par = par ^ c[k];
                c[p] = par;
            end
            henc = {1'b0, c};
        end
    endfunction

    //--------------------------------------------------------------------------
    // Reference ALU model (signed-integer based for V, compare based for C)
    //--------------------------------------------------------------------------
    reg [7:0] m_res;
    reg       m_z, m_n, m_c, m_v;
    integer   sa, sb, sr;

    task model;
        input       op;
        input [7:0] a;
        input [7:0] b;
        reg   [8:0] t;
        begin
            sa = $signed(a);
            sb = $signed(b);
            if (!op) begin
                t   = {1'b0, a} + {1'b0, b};
                sr  = sa + sb;
                m_c = t[8];
            end else begin
                t   = {1'b0, a} - {1'b0, b};
                sr  = sa - sb;
                m_c = (a < b);
            end
            m_res = t[7:0];
            m_v   = (sr > 127) || (sr < -128);
            m_z   = (m_res == 8'd0);
            m_n   = m_res[7];
        end
    endtask

    //--------------------------------------------------------------------------
    // UART bit-bang drivers / receiver
    //--------------------------------------------------------------------------
    task align;                                    // drive only on clock negedges
        begin
            if (($time % 8) != 0) @(negedge sysclk);
        end
    endtask

    task send_byte;
        input [7:0] b;
        input       good_stop;
        integer i;
        begin
            align;
            uart_rx = 1'b0;           #(BIT_NS);   // start
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx = b[i];       #(BIT_NS);
            end
            uart_rx = good_stop;      #(BIT_NS);   // stop
            uart_rx = 1'b1;
        end
    endtask

    // errbyte = -1 -> clean packet, else flip bit 'errbit' (0..7) of that byte
    task send_packet;
        input         op;
        input [7:0]   a;
        input [7:0]   b;
        input integer errbyte;
        input integer errbit;
        reg [7:0] p0, p1, p2, p3, p4;
        begin
            p0 = henc({3'b000, op});
            p1 = henc(a[7:4]);
            p2 = henc(a[3:0]);
            p3 = henc(b[7:4]);
            p4 = henc(b[3:0]);
            if (errbyte == 0) p0 = p0 ^ (8'd1 << errbit);
            if (errbyte == 1) p1 = p1 ^ (8'd1 << errbit);
            if (errbyte == 2) p2 = p2 ^ (8'd1 << errbit);
            if (errbyte == 3) p3 = p3 ^ (8'd1 << errbit);
            if (errbyte == 4) p4 = p4 ^ (8'd1 << errbit);
            send_byte(p0, 1'b1);
            send_byte(p1, 1'b1);
            send_byte(p2, 1'b1);
            send_byte(p3, 1'b1);
            send_byte(p4, 1'b1);
        end
    endtask

    task recv_byte;
        output [7:0] b;
        integer i;
        begin
            @(negedge uart_tx);                    // start bit
            #(BIT_NS + BIT_NS / 2);                // middle of d0
            for (i = 0; i < 8; i = i + 1) begin
                b[i] = uart_tx;
                #(BIT_NS);
            end                                    // now in the middle of stop
            if (uart_tx !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL: bad stop bit on uart_tx");
            end
        end
    endtask

    //--------------------------------------------------------------------------
    // Checkers
    //--------------------------------------------------------------------------
    task check;
        input       op;
        input [7:0] a;
        input [7:0] b;
        input [7:0] g0, g1, g2;
        reg   [7:0] e0, e1, e2;
        begin
            model(op, a, b);
            e0 = henc(m_res[7:4]);
            e1 = henc(m_res[3:0]);
            e2 = henc({m_z, m_n, m_c, m_v});
            tests = tests + 1;
            if (g0 !== e0 || g1 !== e1 || g2 !== e2) begin
                errors = errors + 1;
                $display("FAIL op=%0d A=%0d B=%0d : got %h %h %h  exp %h %h %h",
                         op, a, b, g0, g1, g2, e0, e1, e2);
            end
        end
    endtask

    task run_one;
        input         op;
        input [7:0]   a;
        input [7:0]   b;
        input integer errbyte;
        input integer errbit;
        reg [7:0] g0, g1, g2;
        begin
            fork
                send_packet(op, a, b, errbyte, errbit);
                begin
                    recv_byte(g0);
                    recv_byte(g1);
                    recv_byte(g2);
                end
            join
            check(op, a, b, g0, g1, g2);
        end
    endtask

    task check_led;
        input [1:0] s;
        input [3:0] mask;
        input [3:0] expected;
        begin
            sw = s;
            repeat (8) @(posedge sysclk);
            tests = tests + 1;
            if ((led & mask) !== (expected & mask)) begin
                errors = errors + 1;
                $display("FAIL led: sw=%0d got %b exp %b (mask %b)", s, led, expected, mask);
            end
        end
    endtask

    task press;                                    // press a button for a few clocks
        input integer n;
        begin
            align;
            btn[n] = 1'b1;
            repeat (6) @(posedge sysclk);
            @(negedge sysclk);
            btn[n] = 1'b0;
            repeat (6) @(posedge sysclk);
        end
    endtask

    //--------------------------------------------------------------------------
    // Back-to-back stream: sender never pauses, replies come out while the next
    // packet is still arriving (full duplex)
    //--------------------------------------------------------------------------
    reg       s_op [0:15];
    reg [7:0] s_a  [0:15];
    reg [7:0] s_b  [0:15];

    task stream_test;
        integer i;
        reg [7:0] g0, g1, g2;
        begin
            for (i = 0; i < 16; i = i + 1) begin
                s_op[i] = $random;
                s_a[i]  = $random;
                s_b[i]  = $random;
            end
            fork
                begin : tx_thread
                    integer j;
                    for (j = 0; j < 16; j = j + 1) begin
                        send_packet(s_op[j], s_a[j], s_b[j], -1, 0);
                        #(BIT_NS * GAP);
                    end
                end
                begin : rx_thread
                    integer j;
                    for (j = 0; j < 16; j = j + 1) begin
                        recv_byte(g0);
                        recv_byte(g1);
                        recv_byte(g2);
                        check(s_op[j], s_a[j], s_b[j], g0, g1, g2);
                    end
                end
            join
        end
    endtask

    //--------------------------------------------------------------------------
    // Main sequence
    //--------------------------------------------------------------------------
    integer eb, ebit, n, r;

    initial begin
        repeat (20) @(posedge sysclk);
        @(negedge sysclk) btn[0] = 1'b0;
        repeat (20) @(posedge sysclk);

        if (QUICK) begin
            run_one(1'b0, 8'd200, 8'd100, -1, 0);       // add, carry
            run_one(1'b1, 8'd3,   8'd10,  2,  4);       // sub, borrow, 1-bit error
            run_one(1'b0, 8'd127, 8'd1,   4,  0);       // add, overflow, 1-bit error
        end else begin

            // ---- 1. directed arithmetic cases, no errors -------------------
            run_one(0, 8'd0,   8'd0,   -1, 0);
            run_one(0, 8'd1,   8'd1,   -1, 0);
            run_one(0, 8'd255, 8'd1,   -1, 0);          // carry + zero
            run_one(0, 8'd127, 8'd1,   -1, 0);          // signed overflow
            run_one(0, 8'd128, 8'd128, -1, 0);          // carry + overflow + zero
            run_one(0, 8'd100, 8'd27,  -1, 0);
            run_one(0, 8'd255, 8'd255, -1, 0);
            run_one(1, 8'd5,   8'd5,   -1, 0);          // zero
            run_one(1, 8'd0,   8'd1,   -1, 0);          // borrow
            run_one(1, 8'd128, 8'd1,   -1, 0);          // overflow
            run_one(1, 8'd127, 8'd255, -1, 0);          // overflow
            run_one(1, 8'd10,  8'd3,   -1, 0);
            run_one(1, 8'd3,   8'd10,  -1, 0);
            run_one(1, 8'd255, 8'd0,   -1, 0);

            // LED views after the last packet (SUB 255-0 = 255)
            check_led(2'd0, 4'b1111, m_res[3:0]);
            check_led(2'd1, 4'b1111, m_res[7:4]);
            check_led(2'd2, 4'b1111, {m_z, m_n, m_c, m_v});
            check_led(2'd3, 4'b1110, {1'b0, 1'b0, 1'b1, 1'b0}); // no err flags, op=SUB

            // ---- 2. every single-bit error in every byte (bit 7 = unused) --
            for (eb = 0; eb < 5; eb = eb + 1)
                for (ebit = 0; ebit < 8; ebit = ebit + 1)
                    run_one($random, $random, $random, eb, ebit);

            check_led(2'd3, 4'b1100, 4'b0100);          // corrected_seen = 1, ferr = 0
            press(2);                                   // clear sticky flags
            check_led(2'd3, 4'b1100, 4'b0000);

            // ---- 3. random packets, 50 % with a random 1-bit error ---------
            for (n = 0; n < NRAND; n = n + 1) begin
                r = {$random} % 10;
                if (r < 5) run_one($random, $random, $random, -1, 0);
                else       run_one($random, $random, $random, {$random} % 5, {$random} % 7);
            end

            // ---- 4. back-to-back stream, full duplex ----------------------
            stream_test;

            // ---- 5. resync button drops a half-received packet -------------
            send_byte(henc(4'h5), 1'b1);
            send_byte(henc(4'hA), 1'b1);
            repeat (20) @(posedge sysclk);
            press(1);
            run_one(0, 8'd77, 8'd33, -1, 0);

            // ---- 6. framing error: byte dropped, flag set, link recovers ---
            press(2);
            send_byte(henc(4'h3), 1'b0);                // stop bit = 0
            repeat (20) @(posedge sysclk);
            check_led(2'd3, 4'b1000, 4'b1000);          // ferr_seen
            run_one(1, 8'd50, 8'd8, -1, 0);             // next packet still fine
            check_led(2'd3, 4'b1000, 4'b1000);          // flag is sticky
            press(2);
            check_led(2'd3, 4'b1000, 4'b0000);          // ...and clearable
        end

        repeat (50) @(posedge sysclk);
        $display("-----------------------------------------------");
        $display("%0d checks, %0d errors  ->  %s", tests, errors, (errors == 0) ? "PASS" : "FAIL");
        $display("-----------------------------------------------");
        $finish;
    end

    // watchdog
    initial begin
        repeat (NRAND + 600) #(BIT_NS * 80);
        $display("TIMEOUT - testbench hung");
        $finish;
    end

endmodule