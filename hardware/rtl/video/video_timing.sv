
`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/22/2026 03:33:42 PM
// Design Name:
// Module Name: video_timing
// Project Name:
// Target Devices:
// Tool Versions:
// Description:
//
// Dependencies:
//
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
//
//////////////////////////////////////////////////////////////////////////////////


module video_timing(
    input logic pixel_clk,
    input logic rst_n,
    output logic [10:0] h_cnt,
    output logic [9:0] v_cnt,
    output logic hsync,
    output logic vsync,
    output logic de
);

    //行计数结束后换行，场计数结束后回到左上角
    always_ff @(posedge pixel_clk or negedge rst_n) begin
        if (~rst_n) begin
            h_cnt <= 11'd0;
            v_cnt <= 10'd0;
        end
        else if(h_cnt < 11'd1311) begin
            h_cnt <= h_cnt + 11'd1;
        end
        else begin
            h_cnt <= 11'd0;
            if(v_cnt < 10'd623) v_cnt <= v_cnt + 10'd1;
            else v_cnt <= 10'd0;
        end
    end

    //生成行同步、场同步和有效显示信号
    assign hsync = ~((h_cnt >= 11'd1072) && (h_cnt < 11'd1168));
    assign vsync = ((v_cnt >= 10'd603) && (v_cnt < 10'd613));
    assign de = (h_cnt < 11'd1024) && (v_cnt < 10'd600);

endmodule
