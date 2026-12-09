`timescale 1ns / 1ps
//UART reciever

module UART_rx(
    input clk, rst,
    input rx,
    output reg [7:0] data_rx,
    output reg data_valid,     
    output reg frame_err,      
    output busy
);
    parameter baud_count = 125000000/9600;   

    parameter IDLE = 2'b00,
              RCV  = 2'b01,
              STOP = 2'b10;

    reg [1:0]  state;
    reg [9:0]  shift_reg;
    reg [15:0] baud_tik;
    reg [3:0]  bit_count;
    reg        sampled_bit;

    assign busy = (state == RCV);

    reg rx_meta, rx_sync, rx_prev;
    always @(posedge clk) begin
        if (rst) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
            rx_prev <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
            rx_prev <= rx_sync;
        end
    end

    always @(posedge clk) begin
        data_valid <= 1'b0;                  
        if (rst) begin
            state       <= IDLE;
            shift_reg   <= 10'h3FF;
            baud_tik    <= 0;
            bit_count   <= 0;
            sampled_bit <= 1'b1;
            data_rx     <= 8'h00;
            frame_err   <= 1'b0;
        end
        else begin
            case (state)

                IDLE: begin
                    baud_tik  <= 0;
                    bit_count <= 0;
                    // start on a 1 -> 0 edge only, so a line held low
                    // (e.g. after a framing error / break) is not re-read
                    if (rx_prev && !rx_sync)
                        state <= RCV;
                end

                RCV: begin
                    if (bit_count == 9 && baud_tik == baud_count/2) begin
                        // stop bit: sample it in the middle and finish the frame
                        // here, so the next start edge (even with no idle gap)
                        // is caught on time
                        shift_reg <= {rx_sync, shift_reg[9:1]};
                        baud_tik  <= 0;
                        state     <= STOP;
                    end
                    else begin
                        if (baud_tik == baud_count/2)
                            sampled_bit <= rx_sync;

                        if (baud_tik == baud_count - 1) begin
                            baud_tik <= 0;
                            if (bit_count == 0 && sampled_bit) begin
                                state <= IDLE;               // false start
                            end else begin
                                shift_reg <= {sampled_bit, shift_reg[9:1]};
                                bit_count <= bit_count + 1;
                            end
                        end
                        else
                            baud_tik <= baud_tik + 1;
                    end
                end

                STOP: begin
                    if (shift_reg[9]) begin                  // good stop bit
                        data_rx    <= shift_reg[8:1];
                        data_valid <= 1'b1;
                    end
                    frame_err  <= ~shift_reg[9];
                    state      <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule