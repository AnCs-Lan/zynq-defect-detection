`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/30/2026 04:01:27 PM
// Design Name:
// Module Name: rect_judge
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


module rect_judge(
    input [9:0] h_cnt,
    input [9:0] v_cnt,
    input [8:0] xmin,
    input [7:0] ymin,
    input [8:0] xmax,
    input [7:0] ymax,
    input rect_valid,
    output logic inside_rect,
    output logic on_border
    );

    logic [9:0] hmin, hmax, vmin, vmax;

    //将源图矩形映射到两倍显示坐标，包含最右列和最下行
    always_comb begin
        hmin = {xmin,1'd0};
        hmax = {xmax,1'd1};
        vmin = {1'd0,ymin,1'd0};
        vmax = {1'd0,ymax,1'd1};
    end

    //判断是否在矩形内，并标出一像素宽的边框
    always_comb begin
        inside_rect = ((hmax >= h_cnt) && (h_cnt >= hmin)
                    && (vmax >= v_cnt) && (v_cnt >= vmin)) && rect_valid;
        on_border = ((h_cnt == hmax) || (h_cnt == hmin)
                    || (v_cnt == vmax) || (v_cnt == vmin)) && inside_rect;
    end

endmodule
