`timescale 1ns / 1ps
module hamming_dec(
  input wire[7:1] code_in,
  input wire[2:0]syndrome,
  output wire[3:0]data_out,
  output wire[7:1]correct_code);
  
  reg[7:1]correction;
  always @(*) begin
    case(syndrome)
      3'd1: correction= 7'b000_0001;
      3'd2: correction= 7'b000_0010;
      3'd3: correction= 7'b000_0100;
      3'd4: correction= 7'b000_1000;
      3'd5: correction= 7'b001_0000;
      3'd6: correction= 7'b010_0000;
      3'd7: correction= 7'b100_0000;
      default: correction=7'b000_0000;
    endcase
  end
  
  assign correct_code=correction^code_in;
  assign data_out={correct_code[7], correct_code[6], correct_code[5],correct_code[3]};
endmodule