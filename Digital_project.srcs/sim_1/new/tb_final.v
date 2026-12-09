`timescale 1ns / 1ps
//==============================================================================
// Unit testbench: UART_tx -> UART_rx loopback, hamming_enc/hamming_dec, ALU
//==============================================================================
module tb_final;

localparam BAUD = 16;                 // clocks per UART bit (fast sim)

// uart
reg        clk, rst, load;
reg  [7:0] data_tx;
wire       tx, busy;
wire [7:0] data_rx;
wire       data_valid, frame_err;

// hamming
reg  [7:1] code_in;
wire [2:0] syndrome;
wire [3:0] data_out;
wire [7:1] correct_code;
reg  [3:0] nib;
wire [7:1] enc_out;

// alu
reg  [7:0] A, B;
reg        opcode;                    // 0: ADD, 1: SUB
wire [7:0] result;
wire Z, N, C, V;

integer errors = 0, tests = 0;
integer i, k, d;

//------------------------------------------------------------------------------
// DUTs
//------------------------------------------------------------------------------
UART_tx #(.baud_count(BAUD)) u_tx (
    .clk(clk), .rst(rst), .load(load), .data_tx(data_tx), .tx(tx), .busy(busy));

UART_rx #(.baud_count(BAUD)) u_rx (
    .clk(clk), .rst(rst), .rx(tx), .data_rx(data_rx),
    .data_valid(data_valid), .frame_err(frame_err), .busy());

hamming_enc u_enc (.data_in(nib), .code_out(enc_out));

assign syndrome = { code_in[4] ^ code_in[5] ^ code_in[6] ^ code_in[7],
                    code_in[2] ^ code_in[3] ^ code_in[6] ^ code_in[7],
                    code_in[1] ^ code_in[3] ^ code_in[5] ^ code_in[7] };

hamming_dec u_dec (.code_in(code_in), .syndrome(syndrome),
                   .data_out(data_out), .correct_code(correct_code));

alu_8bit_add_sub u_alu (.A(A), .B(B), .opcode(opcode),
                        .result(result), .Z(Z), .N(N), .C(C), .V(V));

initial clk = 1'b0;
always #4 clk = ~clk;

//------------------------------------------------------------------------------
// Receive monitor: every byte sent must come back in order
//------------------------------------------------------------------------------
reg [7:0] exp_q [0:255];
integer   wr_ptr = 0, rd_ptr = 0;

always @(posedge clk) begin
    if (data_valid) begin
        tests = tests + 1;
        if (rd_ptr >= wr_ptr) begin
            errors = errors + 1;
            $display("FAIL uart: unexpected byte %h", data_rx);
        end else begin
            if (data_rx !== exp_q[rd_ptr]) begin
                errors = errors + 1;
                $display("FAIL uart: got %h exp %h", data_rx, exp_q[rd_ptr]);
            end
            rd_ptr = rd_ptr + 1;
        end
    end
    if (frame_err) begin
        errors = errors + 1;
        $display("FAIL uart: frame_err");
    end
end

task send;                            // load a byte as soon as the tx is free
    input [7:0] b;
    begin
        @(negedge clk);
        while (busy || load) @(negedge clk);
        data_tx = b;
        load    = 1'b1;
        exp_q[wr_ptr] = b;
        wr_ptr  = wr_ptr + 1;
        @(negedge clk);
        load    = 1'b0;
        @(negedge clk);               // let busy rise
    end
endtask

//------------------------------------------------------------------------------
// ALU check against a signed/unsigned integer model
//------------------------------------------------------------------------------
task check_alu;
    input       op;
    input [7:0] a, b;
    reg   [8:0] t;
    integer     sr;
    reg         ec, ev;
    begin
        A = a; B = b; opcode = op;
        #1;
        if (!op) begin
            t  = {1'b0, a} + {1'b0, b};
            sr = $signed(a) + $signed(b);
            ec = t[8];
        end else begin
            t  = {1'b0, a} - {1'b0, b};
            sr = $signed(a) - $signed(b);
            ec = (a < b);
        end
        ev = (sr > 127) || (sr < -128);
        tests = tests + 1;
        if (result !== t[7:0] || Z !== (t[7:0] == 0) || N !== t[7] || C !== ec || V !== ev) begin
            errors = errors + 1;
            $display("FAIL alu: op=%0d A=%0d B=%0d -> %0d ZNCV=%b%b%b%b (exp %0d %b%b%b%b)",
                     op, a, b, result, Z, N, C, V, t[7:0], t[7:0] == 0, t[7], ec, ev);
        end
    end
endtask

//------------------------------------------------------------------------------
// Main sequence
//------------------------------------------------------------------------------
initial begin
    rst = 1'b1; load = 1'b0; data_tx = 8'h00;
    code_in = 7'd0; nib = 4'd0; A = 8'd0; B = 8'd0; opcode = 1'b0;
    repeat (5) @(posedge clk);
    @(negedge clk) rst = 1'b0;

    // ---- Hamming: every nibble, with no error and with each single-bit error
    for (d = 0; d < 16; d = d + 1) begin
        nib = d;
        #1;
        for (k = 0; k <= 7; k = k + 1) begin
            code_in = (k == 0) ? enc_out : (enc_out ^ (7'd1 << (k - 1)));
            #1;
            tests = tests + 1;
            if (data_out !== nib || correct_code !== enc_out) begin
                errors = errors + 1;
                $display("FAIL hamming: nib=%h flip=%0d -> data %h code %b (exp %b)",
                         nib, k, data_out, correct_code, enc_out);
            end
        end
    end

    // ---- ALU: corner cases + random
    check_alu(0, 8'd0,   8'd0);
    check_alu(0, 8'd255, 8'd1);
    check_alu(0, 8'd127, 8'd1);
    check_alu(0, 8'd128, 8'd128);
    check_alu(1, 8'd5,   8'd5);
    check_alu(1, 8'd0,   8'd1);
    check_alu(1, 8'd128, 8'd1);
    check_alu(1, 8'd127, 8'd255);
    for (i = 0; i < 500; i = i + 1)
        check_alu($random, $random, $random);

    // ---- UART loopback: back-to-back bytes (no idle gap between frames)
    send(8'h00); send(8'hFF); send(8'h55); send(8'hAA);
    for (i = 0; i < 60; i = i + 1)
        send($random);
    repeat (BAUD * 12) @(posedge clk);
    tests = tests + 1;
    if (rd_ptr !== wr_ptr) begin
        errors = errors + 1;
        $display("FAIL uart: sent %0d bytes, received %0d", wr_ptr, rd_ptr);
    end

    $display("-----------------------------------------------");
    $display("%0d checks, %0d errors  ->  %s", tests, errors, (errors == 0) ? "PASS" : "FAIL");
    $display("-----------------------------------------------");
    $finish;
end

endmodule
