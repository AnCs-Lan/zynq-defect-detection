`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/26/2026 12:07:54 AM
// Design Name:
// Module Name: bbox_detector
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


module bbox_detector(
    input clk,
    input rst_n,
    input frame_start,
    input frame_end,
    input defect_valid,
    input [8:0] pixel_x,
    input [7:0] pixel_y,
    output logic [15:0] result_xmax,
    output logic [15:0] result_xmin,
    output logic [15:0] result_ymax,
    output logic [15:0] result_ymin,
    output logic result_valid
    );

    parameter logic [8:0] MaxX = 9'h1FF;
    parameter logic [7:0] MaxY = 8'hFF;
    parameter logic [15:0] NoBbox = 16'hFFFF;

    logic [8:0] x_min, x_max, x_min_next, x_max_next;
    logic [7:0] y_min, y_max, y_min_next, y_max_next;
    logic bbox_valid, bbox_valid_next;

    //帧尾锁存更新后的边界，无缺陷时四个坐标均为 0xFFFF
    always_ff @(posedge clk or negedge rst_n) begin
        result_valid <= 1'd0;
        if (~rst_n) begin
            x_min <= MaxX;
            x_max <= 9'd0;
            y_min <= MaxY;
            y_max <= 8'd0;
            bbox_valid <= 1'd0;
            result_xmax <= NoBbox;
            result_xmin <= NoBbox;
            result_ymax <= NoBbox;
            result_ymin <= NoBbox;
        end else if(frame_start) begin
            x_min <= MaxX;
            x_max <= 9'd0;
            y_min <= MaxY;
            y_max <= 8'd0;
            bbox_valid <= 1'd0;
        end else begin
            if (frame_end) begin
                result_valid <= 1'd1;
                if (~bbox_valid_next) begin
                    result_xmax <= NoBbox;
                    result_xmin <= NoBbox;
                    result_ymax <= NoBbox;
                    result_ymin <= NoBbox;
                end else begin
                    result_xmax <= x_max_next;
                    result_xmin <= x_min_next;
                    result_ymax <= y_max_next;
                    result_ymin <= y_min_next;
                end
            end
            bbox_valid <= bbox_valid_next;
            x_min <= x_min_next;
            x_max <= x_max_next;
            y_min <= y_min_next;
            y_max <= y_max_next;
        end
    end

    //仅在遇到缺陷像素时更新坐标极值
    always_comb begin
        if (defect_valid) begin
            x_min_next = (x_min >= pixel_x) ? pixel_x : x_min;
            x_max_next = (pixel_x >= x_max) ? pixel_x : x_max;
            y_min_next = (y_min >= pixel_y) ? pixel_y : y_min;
            y_max_next = (pixel_y >= y_max) ? pixel_y : y_max;
            bbox_valid_next =  1'd1;
        end else begin
            x_min_next = x_min;
            x_max_next = x_max;
            y_min_next = y_min;
            y_max_next = y_max;
            bbox_valid_next = bbox_valid;
        end
    end

endmodule
