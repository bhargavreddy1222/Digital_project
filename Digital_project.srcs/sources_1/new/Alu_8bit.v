`timescale 1ns / 1ps

module alu_8bit_add_sub (
    input  [7:0]     A,
    input  [7:0]     B,
    input  [1:0]     opcode,
    output reg [7:0] result,
    output reg       Z, N, C, V
);
    wire [8:0]  sum  = {1'b0, A} + {1'b0, B};   // bit 8 = carry
    wire [8:0]  diff = {1'b0, A} - {1'b0, B};   // bit 8 = borrow
    wire [15:0] prod = A * B;                   // full 8x8 product

    always @(*) begin
        // defaults: every output gets a value on every path -> no latches
        result = 8'h00;
        C      = 1'b0;
        V      = 1'b0;

        case (opcode)
            2'b00: begin                                    // ADD
                result = sum[7:0];
                C      = sum[8];
                // two positives give a negative, or two negatives give a positive
                V      = (~A[7] & ~B[7] &  sum[7]) | (A[7] & B[7] & ~sum[7]);
            end
            2'b01: begin                                    // SUB
                result = diff[7:0];
                C      = diff[8];
                // positive - negative gives a negative, or negative - positive gives a positive
                V      = (~A[7] &  B[7] & diff[7]) | (A[7] & ~B[7] & ~diff[7]);
            end
            2'b10: begin                                    // MUL (unsigned)
                result = prod[7:0];
                C      = |prod[15:8];                       // product does not fit in 8 bits
                V      = |prod[15:8];
            end
            default: ;                                      // 11: reserved -> 0
        endcase

        Z = (result == 8'h00);
        N = result[7];
    end
endmodule
