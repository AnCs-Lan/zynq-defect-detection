`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/26/2026 04:16:50 PM
// Design Name:
// Module Name: defect_core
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


module defect_core(
    input clk,
    input rst_n,
    input frame_start,
    input frame_end,
    input pixel_valid,
    input [7:0] pixel_data,
    input [7:0] threshold,
    input [8:0] roi_xmax,
    input [8:0] roi_xmin,
    input [7:0] roi_ymax,
    input [7:0] roi_ymin,
    output logic [8:0] pixel_x,
    output logic [7:0] pixel_y,
    output logic defect_valid,
    output [31:0] result_area,
    output [15:0] result_xmax,
    output [15:0] result_xmin,
    output [15:0] result_ymax,
    output [15:0] result_ymin,
    output result_valid
    );

    logic [8:0] roi_xmax_reg, roi_xmin_reg;
    logic [7:0] roi_ymax_reg, roi_ymin_reg, threshold_reg;
    //帧开始时锁存 ROI 和灰度阈值
    always_ff @(posedge clk) begin
        if(frame_start) begin
            roi_xmax_reg <= roi_xmax;
            roi_xmin_reg <= roi_xmin;
            roi_ymax_reg <= roi_ymax;
            roi_ymin_reg <= roi_ymin;
            threshold_reg <= threshold;
        end
    end

    //根据有效像素生成源图坐标
    pixel_coord_gen u_pixel_coord_gen(
        .clk(clk),
        .rst_n(rst_n),
        .frame_start(frame_start),
        .pixel_valid(pixel_valid),
        .pixel_x(pixel_x),
        .pixel_y(pixel_y)
    );

    logic inside_roi;
    //判断当前像素是否位于 ROI 内
    roi_detector u_roi_detector (
        .roi_xmax(roi_xmax_reg),
        .roi_xmin(roi_xmin_reg),
        .roi_ymax(roi_ymax_reg),
        .roi_ymin(roi_ymin_reg),
        .pixel_x(pixel_x),
        .pixel_y(pixel_y),
        .inside_roi(inside_roi)
    );

    //生成基础统计和四连通检测共用的缺陷标志
    threshold_detector u_threshold_detector (
        .pixel_valid(pixel_valid),
        .pixel_data(pixel_data),
        .threshold(threshold_reg),
        .inside_roi(inside_roi),
        .defect_valid(defect_valid)
    );

    logic counter_result_valid;
    //累计原始缺陷像素数
    area_counter u_area_counter (
        .clk(clk),
        .rst_n(rst_n),
        .defect_valid(defect_valid),
        .frame_start(frame_start),
        .frame_end(frame_end),
        .result_area(result_area),
        .result_valid(counter_result_valid)
    );

    logic bbox_result_valid;
    //跟踪全部缺陷的最小外接矩形
    bbox_detector u_bbox_detecter (
        .clk(clk),
        .rst_n(rst_n),
        .pixel_x(pixel_x),
        .pixel_y(pixel_y),
        .defect_valid(defect_valid),
        .frame_start(frame_start),
        .frame_end(frame_end),
        .result_xmax(result_xmax),
        .result_xmin(result_xmin),
        .result_ymax(result_ymax),
        .result_ymin(result_ymin),
        .result_valid(bbox_result_valid)
    );

    //面积和坐标同时就绪时提交基础结果
    assign result_valid = counter_result_valid && bbox_result_valid;

endmodule
