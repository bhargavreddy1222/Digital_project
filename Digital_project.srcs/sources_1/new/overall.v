`timescale 1ns / 1ps

module top_uart_hamming_alu #(
    parameter BAUD_COUNT = 125000000/9600    
)(
    input  wire       sysclk,     
    input  wire [3:0] btn,
    input  wire [1:0] sw,
    output reg  [3:0] led,
    input  wire       uart_rx,  
    output wire       uart_tx    
);

    reg [3:0] por_cnt = 4'd0;
    wire      por     = ~&por_cnt;
    always @(posedge sysclk)
        if (por) por_cnt <= por_cnt + 4'd1;

    reg [5:0] in_m = 6'd0, in_s = 6'd0;         
    always @(posedge sysclk) begin
        in_m <= {sw, btn};
        in_s <= in_m;
    end
    wire [3:0] btn_s  = in_s[3:0];
    wire [1:0] sw_s   = in_s[5:4];

    wire rst    = por | btn_s[0];
    wire resync = btn_s[1];
    wire clr    = btn_s[2];


    wire [7:0] rx_data;
    wire       rx_valid;      // 1-cycle pulse, only for frames with a good stop bit
    wire       rx_ferr;       // level: last frame had a bad stop bit

    UART_rx #(.baud_count(BAUD_COUNT)) u_rx (
        .clk       (sysclk),
        .rst       (rst),
        .rx        (uart_rx),          // UART_rx already has its own 2-FF sync
        .data_rx   (rx_data),
        .data_valid(rx_valid),
        .frame_err (rx_ferr),
        .busy      ()
    );

    wire [7:1] rx_cw  = rx_data[6:0];  // position k <- byte bit k-1
    wire [2:0] rx_syn = { rx_cw[4] ^ rx_cw[5] ^ rx_cw[6] ^ rx_cw[7],     // s4
                          rx_cw[2] ^ rx_cw[3] ^ rx_cw[6] ^ rx_cw[7],     // s2
                          rx_cw[1] ^ rx_cw[3] ^ rx_cw[5] ^ rx_cw[7] };   // s1
    wire [3:0] rx_nib;

    hamming_dec u_dec (
        .code_in     (rx_cw),
        .syndrome    (rx_syn),
        .data_out    (rx_nib),
        .correct_code()
    );

   
    reg [2:0] rx_idx;
    reg [1:0] op_reg;                          // 00 ADD, 01 SUB, 10 MUL, 11 reserved
    reg [7:0] a_reg, b_reg;
    reg       calc_go;                         // 1-cycle pulse: packet complete

    always @(posedge sysclk) begin
        calc_go <= 1'b0;
        if (rst) begin
            rx_idx <= 3'd0;
            op_reg <= 2'b00;
            a_reg  <= 8'd0;
            b_reg  <= 8'd0;
        end else if (resync) begin
            rx_idx <= 3'd0;
        end else if (rx_valid) begin
            case (rx_idx)
                3'd0: op_reg       <= rx_nib[1:0];   // upper 2 bits of the nibble ignored
                3'd1: a_reg[7:4]   <= rx_nib;
                3'd2: a_reg[3:0]   <= rx_nib;
                3'd3: b_reg[7:4]   <= rx_nib;
                3'd4: b_reg[3:0]   <= rx_nib;
                default: ;
            endcase
            if (rx_idx == 3'd4) begin
                rx_idx  <= 3'd0;
                calc_go <= 1'b1;
            end else
                rx_idx <= rx_idx + 3'd1;
        end
    end


    wire [7:0] alu_res;
    wire       alu_Z, alu_N, alu_C, alu_V;

    alu_8bit_add_sub u_alu (
        .A     (a_reg),
        .B     (b_reg),
        .opcode(op_reg),
        .result(alu_res),
        .Z(alu_Z), .N(alu_N), .C(alu_C), .V(alu_V)
    );

   

    localparam T_IDLE = 2'd0, T_SEND = 2'd1, T_WSTART = 2'd2, T_WDONE = 2'd3;

    reg  [1:0] t_state;
    reg  [1:0] t_idx;
    reg  [7:0] res_q;
    reg  [3:0] flg_q;                          // {Z,N,C,V}
    reg  [1:0] op_q;
    reg        tx_load;
    reg  [7:0] tx_data;
    wire       tx_busy;

    wire [3:0] t_nib = (t_idx == 2'd0) ? res_q[7:4] :
                       (t_idx == 2'd1) ? res_q[3:0] : flg_q;
    wire [7:1] t_cw;

    hamming_enc u_enc (
        .data_in (t_nib),
        .code_out(t_cw)
    );

    UART_tx #(.baud_count(BAUD_COUNT)) u_tx (
        .clk    (sysclk),
        .rst    (rst),
        .load   (tx_load),
        .data_tx(tx_data),
        .tx     (uart_tx),
        .busy   (tx_busy)
    );

    always @(posedge sysclk) begin
        tx_load <= 1'b0;                       // load is always a 1-cycle pulse
        if (rst) begin
            t_state <= T_IDLE;
            t_idx   <= 2'd0;
            res_q   <= 8'd0;
            flg_q   <= 4'd0;
            op_q    <= 2'b00;
            tx_data <= 8'd0;
        end else begin
            case (t_state)
                // a packet that completes while a reply is still going out is dropped
                T_IDLE: if (calc_go) begin
                    res_q   <= alu_res;
                    flg_q   <= {alu_Z, alu_N, alu_C, alu_V};
                    op_q    <= op_reg;
                    t_idx   <= 2'd0;
                    t_state <= T_SEND;
                end

                T_SEND: if (!tx_busy) begin
                    tx_data <= {1'b0, t_cw};
                    tx_load <= 1'b1;
                    t_state <= T_WSTART;
                end

                T_WSTART: if (tx_busy)         // UART_tx accepted the byte
                    t_state <= T_WDONE;

                T_WDONE: if (!tx_busy) begin   // byte fully shifted out
                    if (t_idx == 2'd2)
                        t_state <= T_IDLE;
                    else begin
                        t_idx   <= t_idx + 2'd1;
                        t_state <= T_SEND;
                    end
                end
            endcase
        end
    end


    reg ferr_d    = 1'b0;
    reg ferr_seen = 1'b0;                      // a frame with bad stop bit arrived
    reg corr_seen = 1'b0;                      // a single-bit error was corrected

    always @(posedge sysclk) begin
        ferr_d <= rx_ferr;
        if (rst || clr) begin
            ferr_seen <= 1'b0;
            corr_seen <= 1'b0;
        end else begin
            if (rx_ferr && !ferr_d)             ferr_seen <= 1'b1;
            if (rx_valid && (rx_syn != 3'b000)) corr_seen <= 1'b1;
        end
    end

    always @(posedge sysclk) begin
        case (sw_s)
            2'b00:   led <= res_q[3:0];
            2'b01:   led <= res_q[7:4];
            2'b10:   led <= flg_q;
            default: led <= {ferr_seen, corr_seen, op_q};   // op_q: 00 ADD 01 SUB 10 MUL
        endcase
    end

endmodule