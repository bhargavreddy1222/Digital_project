`timescale 1ns / 1ps
//UART transmitter

module UART_tx(
    input clk,rst,load,
    input [7:0] data_tx,
    output reg tx,
    output busy
    );
    
    reg [1:0] state;
    reg [9:0] shift_reg;
    reg [15:0] baud_tik;
    reg [3:0] bit_count;
    
    
    parameter baud_count = 125000000/9600;
    
    parameter IDLE  = 2'b00,
              TRSMT = 2'b01;
              
    assign busy = (state == TRSMT);
                      
    always@(posedge clk) begin
    
        if(rst) begin
        
            tx <= 1'b1 ;
            bit_count <= 0;
            shift_reg <= 10'b1111111111;
            baud_tik <= 0;
            state <= IDLE;
            
         end
        
        else begin
            
            case(state)
            
            IDLE : begin
            
                tx <= 1'b1;
                baud_tik <= 0; 
                bit_count <= 0;
                    
                if(load) begin
                    shift_reg <= {1'b1 ,data_tx , 1'b0} ;
                    state <= TRSMT;
                    end
                    
                else begin
                    state <= IDLE;
                end
            end
            
            TRSMT : begin
                
                tx <= shift_reg[0];
                if(baud_tik == baud_count - 1) begin
                
                baud_tik <= 0;
                shift_reg <= {1'b1 , shift_reg[9:1]};
                bit_count <= bit_count+1;
                if(bit_count == 9)
                    state <= IDLE;
                end
                else
                    baud_tik <= baud_tik + 1;
                end
             
            default : state <= IDLE;
         endcase
          end
       end             
endmodule