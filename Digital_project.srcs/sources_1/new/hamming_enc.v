`timescale 1ns / 1ps
//==============================================================================
// Hamming(7,4) encoder  -  companion of your hamming_dec
//
// Codeword position map (same convention as hamming_dec):
//     position : 7   6   5   4   3   2   1
//     content  : d3  d2  d1  p4  d0  p2  p1
//
//   p1 (pos 1) covers pos 1,3,5,7  ->  d0 ^ d1 ^ d3
//   p2 (pos 2) covers pos 2,3,6,7  ->  d0 ^ d2 ^ d3
//   p4 (pos 4) covers pos 4,5,6,7  ->  d1 ^ d2 ^ d3
//
// hamming_dec returns data_out = {c[7], c[6], c[5], c[3]} = {d3,d2,d1,d0},
// so enc -> dec is the identity (for 0 or 1 flipped bits).
//==============================================================================
module hamming_enc (
    input  wire [3:0] data_in,
    output wire [7:1] code_out
);
    assign code_out[3] = data_in[0];
    assign code_out[5] = data_in[1];
    assign code_out[6] = data_in[2];
    assign code_out[7] = data_in[3];

    assign code_out[1] = data_in[0] ^ data_in[1] ^ data_in[3];
    assign code_out[2] = data_in[0] ^ data_in[2] ^ data_in[3];
    assign code_out[4] = data_in[1] ^ data_in[2] ^ data_in[3];
endmodule