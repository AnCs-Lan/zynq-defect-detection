`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/03/2026 12:32:06 AM
// Design Name:
// Module Name: system_top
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


module system_top (
    input  logic clk_50m,
    input  logic axi_rst_n,
    input  logic frame_req, write_done, frame_abort,
    input  logic [41:0] frame_cfg_in,
    input  logic source_wr_en,
    input  logic [16:0] source_wr_addr,
    input  logic [7:0] source_wr_data,
    output logic core_online, core_ready, core_write_enable, core_busy,
    input logic frame_mode,
    input logic [31:0] frame_amin,
    output logic [15:0] ccl_count,
    input logic [15:0] ccl_rd_addr,
    output logic [95:0] ccl_rd_data,
    output logic result_valid,
    output logic [31:0] result_area,
    output logic [63:0] result_bbox,
    output logic led1,
    input  logic key1,
    output logic hdmi_clk_p,
    output logic hdmi_clk_n,
    output logic [2:0] hdmi_d_p,
    output logic [2:0] hdmi_d_n
);
    //时钟与软件复位信号
    logic clk_pix, clk_pix_x5, locked;
    logic sys_rst_n, pixel_rst_n, video_rst, arst_n;
    assign arst_n = axi_rst_n && locked;
    clk_wiz_0 u_clk_wiz_0 (
        .reset(1'b0),
        .clk_in1(clk_50m),
        .clk_out1(clk_pix),
        .clk_out2(clk_pix_x5),
        .locked(locked)
    );
    //复位异步拉低，在两个时钟域分别同步释放
    (* ASYNC_REG = "TRUE" *) logic [3:0] sys_rst_sync = 4'b1111;
    (* ASYNC_REG = "TRUE" *) logic [3:0] pix_rst_sync = 4'b1111;
    always_ff @(posedge clk_50m or negedge arst_n) begin
        if (!arst_n) sys_rst_sync <= 4'b1111;
        else sys_rst_sync <= {sys_rst_sync[2:0], 1'b0};
    end
    always_ff @(posedge clk_pix or negedge arst_n) begin
        if (!arst_n) pix_rst_sync <= 4'b1111;
        else pix_rst_sync <= {pix_rst_sync[2:0], 1'b0};
    end
    assign sys_rst_n = ~sys_rst_sync[3];
    assign pixel_rst_n = ~pix_rst_sync[3];
    assign video_rst = ~pixel_rst_n;

    //显示模式切换
    logic key_pressed, dis_mod;
    key_debounce #(
        .ClkFreq(49_062_500),
        .DeBounceMs(20)
    ) u_key_debounce (
        .clk(clk_pix),
        .rst_n(pixel_rst_n),
        .key_in(key1),
        .key_state(),
        .key_pressed(key_pressed)
    );
    always_ff @(posedge clk_pix or negedge pixel_rst_n) begin
        if (!pixel_rst_n) dis_mod <= 1'b0;
        else if (key_pressed) dis_mod <= ~dis_mod;
    end

    //帧控制与缓存接口信号
    logic ready, write_enable, process_busy;
    logic [41:0] detect_cfg;
    logic [106:0] display_cfg, cfg_active;
    logic detect_start, reader_busy, frame_start, pixel_valid, frame_end;
    logic detect_rd_en;
    logic [16:0] detect_rd_addr;
    logic [15:0] result_xmin, result_ymin, result_xmax, result_ymax;
    logic result_rect_valid;
    logic frame_ready, back_buffer, front_buffer, write_allowed, display_valid;
    logic frame_switch_point;

    //向 AXI 接口反馈核心状态
    assign core_online = sys_rst_n;
    assign core_ready = sys_rst_n && ready;
    assign core_write_enable = sys_rst_n && write_enable && write_allowed;
    assign core_busy = sys_rst_n && process_busy;
    //处理和换帧期间点亮低电平有效的 LED1
    assign led1 = !core_busy;

    logic basic_done, ccl_done, defect_valid, display_mode;
    logic [8:0] pixel_x;
    logic [7:0] pixel_y;
    logic [3:0] ccl_border;

    //基础模式直接提交，多缺陷模式等所有框画完
    assign result_valid = frame_mode ? ccl_done : basic_done;
    assign result_rect_valid = !frame_mode && result_area != 0;
    assign result_bbox = {result_xmin, result_ymin, result_xmax, result_ymax};
    //控制写帧、检测和显示换帧
    frame_process_ctrl u_frame_process_ctrl (
        .clk(clk_50m),
        .rst_n(sys_rst_n),
        .frame_req(frame_req),
        .write_done(write_done),
        .frame_abort(frame_abort),
        .frame_cfg_in(frame_cfg_in),
        .ready(ready),
        .write_enable(write_enable),
        .busy(process_busy),
        .detect_start(detect_start),
        .detect_cfg(detect_cfg),
        .result_valid(result_valid),
        .result_bbox(result_bbox),
        .result_rect_valid(result_rect_valid),
        .write_allowed(write_allowed),
        .frame_ready(frame_ready),
        .display_cfg(display_cfg)
    );
    //从后缓冲顺序读出待检测像素
    frame_reader u_frame_reader (
        .clk(clk_50m),
        .rst_n(sys_rst_n),
        .start(detect_start),
        .rd_addr(detect_rd_addr),
        .rd_en(detect_rd_en),
        .frame_start(frame_start),
        .pixel_valid(pixel_valid),
        .frame_end(frame_end),
        .busy(reader_busy)
    );

    //后缓冲用于写入和检测，前缓冲用于显示
    logic [16:0] sys_addr, pixel_addr;
    logic sys_wr_en, sys_rd_en, pixel_rd_en;
    logic [7:0] sys_rd_data, gray;
    assign sys_addr = write_enable ? source_wr_addr : detect_rd_addr;
    assign sys_wr_en = source_wr_en && core_write_enable;
    assign sys_rd_en = detect_rd_en && !write_enable;
    frame_buffer_mem u_frame_buffer_mem (
        .sys_clk(clk_50m),
        .back_buffer(back_buffer),
        .write_allowed(write_allowed),
        .sys_wr_en(sys_wr_en),
        .sys_rd_en(sys_rd_en),
        .sys_addr(sys_addr),
        .sys_wr_data(source_wr_data),
        .sys_rd_data(sys_rd_data),
        .pixel_clk(clk_pix),
        .front_buffer(front_buffer),
        .display_valid(display_valid),
        .pixel_rd_en(pixel_rd_en),
        .pixel_addr(pixel_addr),
        .pixel_rd_data(gray)
    );

    //统计未按 Amin 筛选的总面积和整体外接矩形
    logic [8:0] det_roi_xmin, det_roi_xmax;
    logic [7:0] det_roi_ymin, det_roi_ymax, det_threshold;
    assign {det_roi_xmin, det_roi_ymin, det_roi_xmax, det_roi_ymax, det_threshold} = detect_cfg;
    defect_core u_defect_core (
        .clk(clk_50m),
        .rst_n(sys_rst_n),
        .frame_start(frame_start),
        .frame_end(frame_end),
        .pixel_valid(pixel_valid),
        .pixel_data(sys_rd_data),
        .threshold(det_threshold),
        .roi_xmin(det_roi_xmin),
        .roi_ymin(det_roi_ymin),
        .roi_xmax(det_roi_xmax),
        .roi_ymax(det_roi_ymax),
        .result_area(result_area),
        .result_xmin(result_xmin),
        .result_ymin(result_ymin),
        .result_xmax(result_xmax),
        .result_ymax(result_ymax),
        .pixel_x(pixel_x), .pixel_y(pixel_y), .defect_valid(defect_valid),
        .result_valid(basic_done)
    );

    //多缺陷模式复用基础检测的坐标和阈值结果
    ccl_top u_ccl (
        .clk(clk_50m), .rst_n(sys_rst_n), .enable(frame_mode), .amin(frame_amin),
        .frame_start(frame_start), .frame_end(frame_end), .pixel_valid(pixel_valid),
        .pixel_x(pixel_x), .pixel_y(pixel_y), .defect_valid(defect_valid),
        .done(ccl_done), .count(ccl_count), .rd_addr(ccl_rd_addr), .rd_data(ccl_rd_data),
        .back_buffer(back_buffer), .pixel_clk(clk_pix), .front_buffer(front_buffer),
        .pixel_rd_en(pixel_rd_en && display_mode), .pixel_addr(pixel_addr), .border(ccl_border)
    );

    //跨时钟域换帧，检测模式和参数随图像一起更新
    frame_buffer_ctrl #(
        .CFG_WIDTH(108))
    u_frame_buffer_ctrl (
        .sys_clk(clk_50m),
        .sys_rst_n(sys_rst_n),
        .frame_ready(frame_ready),
        .cfg_in({frame_mode, display_cfg}),
        .back_buffer(back_buffer),
        .write_allowed(write_allowed),
        .pixel_clk(clk_pix),
        .pixel_rst_n(pixel_rst_n),
        .frame_switch_point(frame_switch_point),
        .cfg_active({display_mode, cfg_active}),
        .front_buffer(front_buffer),
        .display_valid(display_valid)
    );
    logic [8:0] disp_roi_xmin, disp_roi_xmax;
    logic [7:0] disp_roi_ymin, disp_roi_ymax, disp_threshold;
    logic [15:0] disp_xmin, disp_ymin, disp_xmax, disp_ymax;
    logic disp_rect_valid;
    assign {disp_roi_xmin, disp_roi_ymin, disp_roi_xmax, disp_roi_ymax, disp_threshold,
            disp_xmin, disp_ymin, disp_xmax, disp_ymax, disp_rect_valid} = cfg_active;

    logic hsync, vsync, de;
    logic [23:0] rgb;
    //叠加 ROI 框和缺陷框
    video_top u_video_top (
        .pixel_clk(clk_pix),
        .rst_n(pixel_rst_n),
        .dis_mod(dis_mod),
        .threshold(disp_threshold),
        .roi_xmin(disp_roi_xmin),
        .roi_ymin(disp_roi_ymin),
        .roi_xmax(disp_roi_xmax),
        .roi_ymax(disp_roi_ymax),
        .result_xmin(disp_xmin),
        .result_ymin(disp_ymin),
        .result_xmax(disp_xmax),
        .result_ymax(disp_ymax),
        .rect_valid(disp_rect_valid),
        .ccl_border(display_mode ? ccl_border : 4'b0),
        .display_valid(display_valid),
        .frame_switch_point(frame_switch_point),
        .addr(pixel_addr),
        .rd_en(pixel_rd_en),
        .gray(gray),
        .hsync(hsync),
        .vsync(vsync),
        .de(de),
        .rgb(rgb)
    );
    //HDMI 编码与差分输出
    hdmi_top u_hdmi_top (
        .clk_pix(clk_pix),
        .clk_pix_x5(clk_pix_x5),
        .video_rst(video_rst),
        .rgb(rgb),
        .de(de),
        .hsync(hsync),
        .vsync(vsync),
        .hdmi_clk_p(hdmi_clk_p),
        .hdmi_clk_n(hdmi_clk_n),
        .hdmi_d_p(hdmi_d_p),
        .hdmi_d_n(hdmi_d_n)
    );
endmodule
