`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/22/2026 05:27:52 PM
// Design Name:
// Module Name: video_top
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


module video_top(
    input pixel_clk,
    input rst_n,
    input dis_mod,
    input logic display_valid,
    output logic frame_switch_point,
    input [7:0] threshold,
    input [8:0] roi_xmin,
    input [7:0] roi_ymin,
    input [8:0] roi_xmax,
    input [7:0] roi_ymax,
    input logic [15:0] result_xmax,
    input logic [15:0] result_xmin,
    input logic [15:0] result_ymax,
    input logic [15:0] result_ymin,
    input rect_valid,
    input logic [3:0] ccl_border,
    input logic [7:0] gray,
    output logic [16:0] addr,
    output rd_en,
    output logic hsync,
    output logic vsync,
    output logic de,
    output logic [23:0] rgb
    );
    localparam logic [23:0] DefectColor  = 24'hEE0000;
    localparam logic [23:0] RoiColor     = 24'h66CCFF;
    localparam logic [23:0] OverlapColor = 24'hCC66FF;

    logic hsync_pre, vsync_pre, de_pre;
    logic inside_roi_pre, inside_roi, on_roi_border_pre, on_roi_border;
    logic on_defect_border_pre, on_defect_border, on_basic_border;
    logic [1:0] subpixel;
    //合并整体框与当前显示像素对应的多框掩码
    assign on_defect_border = on_basic_border || ccl_border[subpixel];
    logic [10:0] h_cnt;
    logic [9:0] v_cnt;
    logic [9:0] local_h, local_v;
    logic image_de_pre, image_de;

    //在 1024×600 画面中居中显示两倍放大的图像
    assign image_de_pre = de_pre &&
                          (h_cnt >= 11'd192) && (h_cnt < 11'd832) &&
                          (v_cnt >= 10'd60)  && (v_cnt < 10'd540);
    //将屏幕坐标转换为图像窗口内的坐标
    assign local_h = image_de_pre ? (h_cnt[9:0] - 10'd192) : 10'd0;
    assign local_v = image_de_pre ? (v_cnt - 10'd60) : 10'd0;
    //场消隐起点允许切换显示帧
    assign frame_switch_point = (h_cnt == 11'd0) && (v_cnt == 10'd600);
    video_timing u_video_timing (
        .pixel_clk(pixel_clk),
        .rst_n(rst_n),
        .h_cnt(h_cnt),
        .v_cnt(v_cnt),
        .hsync(hsync_pre),
        .vsync(vsync_pre),
        .de(de_pre)
    );

    //计算 ROI 范围和边框
    rect_judge roi_rect_judge(
        .h_cnt(local_h),
        .v_cnt(local_v),
        .xmin(roi_xmin),
        .ymin(roi_ymin),
        .xmax(roi_xmax),
        .ymax(roi_ymax),
        .rect_valid(1'd1),
        .inside_rect(inside_roi_pre),
        .on_border(on_roi_border_pre)
    );

    //基础模式绘制整体缺陷框
    rect_judge defect_rect_judge(
        .h_cnt(local_h),
        .v_cnt(local_v),
        .xmin(result_xmin[8:0]),
        .ymin(result_ymin[7:0]),
        .xmax(result_xmax[8:0]),
        .ymax(result_ymax[7:0]),
        .rect_valid(rect_valid),
        .inside_rect(),
        .on_border(on_defect_border_pre)
    );

    //根据窗口内坐标读取灰度图和多框掩码
    image_addr_gen u_image_addr_gen (
        .de(image_de_pre),
        .h_cnt(local_h),
        .v_cnt(local_v),
        .rd_en(rd_en),
        .addr(addr)
    );



    //同步信号和边框标志延迟一拍，与 RAM 数据对齐
    always_ff @(posedge pixel_clk or negedge rst_n) begin
        if(~rst_n) begin
            hsync <= 1'd1;
            vsync <= 1'd0;
            inside_roi <= 1'd0;
            on_roi_border <= 1'd0;
            de <= 1'd0;
            image_de <= 1'b0;
            on_basic_border <= 1'd0;
            subpixel <= 0;
        end else begin
            hsync <=  hsync_pre;
            vsync <= vsync_pre;
            de <= de_pre;
            image_de <= image_de_pre;
            inside_roi <= inside_roi_pre;
            on_roi_border <= on_roi_border_pre;
            on_basic_border <= on_defect_border_pre;
            subpixel <= {local_v[0],local_h[0]};
        end
    end

    //优先显示边框及重叠色，其余像素按按键选择原图或二值图
    always_comb begin
        if (!de || !image_de || !display_valid) begin
            rgb = 24'd0;
        end else if (on_defect_border && on_roi_border) begin
            rgb = OverlapColor;
        end else if (on_roi_border) begin
            rgb = RoiColor;
        end else if (on_defect_border) begin
            rgb = DefectColor;
        end
        else if(dis_mod) begin
            rgb = (gray < threshold) && inside_roi ? 24'hFFFFFF : 24'd0;
        end else begin
            rgb = {gray, gray, gray};
        end
    end


endmodule

