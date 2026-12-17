`timescale 1ns / 1ps

// TMDS encoder - clean rewrite based on HDMI spec 1.3a Section 5.4.2
// Verified against WangXuan RTL structure

module tmds_encoder (
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  data_in,
    input  wire [1:0]  ctrl_in,
    input  wire        video_on,
    output reg  [9:0]  tmds_out
);

//统计输入字节中 1 的个数
wire [3:0] n1d;
assign n1d = data_in[0] + data_in[1] + data_in[2] + data_in[3]
           + data_in[4] + data_in[5] + data_in[6] + data_in[7];

//根据 1 的个数和最低位选择异或或同或，减少电平翻转
wire [8:0] q_m;
wire       use_xnor_enc = (n1d > 4) || (n1d == 4 && data_in[0] == 1'b0);

assign q_m[0] = data_in[0];
assign q_m[1] = use_xnor_enc ? (q_m[0] ~^ data_in[1])
                              : (q_m[0]  ^ data_in[1]);
assign q_m[2] = use_xnor_enc ? (q_m[1] ~^ data_in[2])
                              : (q_m[1]  ^ data_in[2]);
assign q_m[3] = use_xnor_enc ? (q_m[2] ~^ data_in[3])
                              : (q_m[2]  ^ data_in[3]);
assign q_m[4] = use_xnor_enc ? (q_m[3] ~^ data_in[4])
                              : (q_m[3]  ^ data_in[4]);
assign q_m[5] = use_xnor_enc ? (q_m[4] ~^ data_in[5])
                              : (q_m[4]  ^ data_in[5]);
assign q_m[6] = use_xnor_enc ? (q_m[5] ~^ data_in[6])
                              : (q_m[5]  ^ data_in[6]);
assign q_m[7] = use_xnor_enc ? (q_m[6] ~^ data_in[7])
                              : (q_m[6]  ^ data_in[7]);
assign q_m[8] = ~use_xnor_enc; //高位为 1 表示采用异或

//统计编码后低 8 位中 1 和 0 的个数
wire [3:0] n1q_m, n0q_m;
assign n1q_m = q_m[0] + q_m[1] + q_m[2] + q_m[3]
             + q_m[4] + q_m[5] + q_m[6] + q_m[7];
assign n0q_m = 4'd8 - n1q_m;

//根据累计偏差决定是否反相，维持直流平衡
reg [4:0] cnt; //以 16 表示平衡，大于 16 表示累计发送的 1 较多

//消隐期控制码，见 HDMI 规范表 5-2
wire [9:0] ctrl_token;
assign ctrl_token = (ctrl_in == 2'b00) ? 10'b1101010100 :
                    (ctrl_in == 2'b01) ? 10'b0010101011 :
                    (ctrl_in == 2'b10) ? 10'b0101010100 :
                                         10'b1010101011 ;

always @(posedge clk or posedge rst) begin
    if (rst) begin
        tmds_out <= 10'b1101010100;
        cnt      <= 5'd16; //初始平衡值
    end else if (!video_on) begin
        //消隐时发送控制码并清除累计偏差
        tmds_out <= ctrl_token;
        cnt      <= 5'd16;
    end else begin
        //有效显示期间更新累计偏差
        if (cnt == 5'd16 || n1q_m == n0q_m) begin
            //累计偏差为零或当前数据平衡时，由编码方式决定是否反相
            tmds_out[9]   <= ~q_m[8];
            tmds_out[8]   <=  q_m[8];
            if (q_m[8]) begin
                tmds_out[7:0] <= q_m[7:0];
                cnt <= cnt + n1q_m - n0q_m;
            end else begin
                tmds_out[7:0] <= ~q_m[7:0];
                cnt <= cnt + n0q_m - n1q_m;
            end
        end else if ((cnt > 5'd16 && n1q_m > n0q_m) ||
                     (cnt < 5'd16 && n1q_m < n0q_m)) begin
            //当前数据会加重偏差，反相后发送
            tmds_out[9]   <= 1'b1;
            tmds_out[8]   <= q_m[8];
            tmds_out[7:0] <= ~q_m[7:0];
            cnt <= cnt + {3'b0, q_m[8], 1'b0} + n0q_m - n1q_m;
        end else begin
            //保持低 8 位原值
            tmds_out[9]   <= 1'b0;
            tmds_out[8]   <= q_m[8];
            tmds_out[7:0] <= q_m[7:0];
            cnt <= cnt - {3'b0, ~q_m[8], 1'b0} + n1q_m - n0q_m;
        end
    end
end

endmodule