`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/03/2026 03:24:15 PM
// Design Name:
// Module Name: frame_buffer_mem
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


module frame_buffer_mem(
    //系统时钟域
    input  logic        sys_clk,
    input  logic        back_buffer,
    input  logic        write_allowed,

    input  logic        sys_wr_en,
    input  logic        sys_rd_en,
    input  logic [16:0] sys_addr,
    input  logic [7:0]  sys_wr_data,
    output logic [7:0]  sys_rd_data,

    //像素时钟域
    input  logic        pixel_clk,
    input  logic        front_buffer,
    input  logic        display_valid,

    input  logic        pixel_rd_en,
    input  logic [16:0] pixel_addr,
    output logic [7:0]  pixel_rd_data
    );

    logic a_wr_en;
    logic b_wr_en;
    logic a_sys_re;
    logic b_sys_re;
    logic a_pix_re;
    logic b_pix_re ;

    logic [7:0] a_sys_rd_data, b_sys_rd_data;
    logic [7:0] a_pix_rd_data, b_pix_rd_data;

    //系统端访问后缓冲，显示端读取前缓冲
    always_comb begin
        a_wr_en = ~back_buffer && sys_wr_en && write_allowed;
        b_wr_en = back_buffer && sys_wr_en && write_allowed;
        a_sys_re = ~back_buffer && sys_rd_en;
        b_sys_re = back_buffer && sys_rd_en;
        a_pix_re = ~front_buffer && pixel_rd_en;
        b_pix_re = front_buffer && pixel_rd_en;
    end

    frame_ram a_frame_ram(
        .sys_clk(sys_clk),
        .sys_rd_en(a_sys_re),
        .sys_wr_en(a_wr_en),
        .sys_addr(sys_addr),
        .sys_wr_data(sys_wr_data),
        .sys_rd_data(a_sys_rd_data),

        .pixel_clk(pixel_clk),
        .pixel_rd_en(a_pix_re),
        .pixel_addr(pixel_addr),
        .pixel_rd_data(a_pix_rd_data)
    );
    frame_ram b_frame_ram(
        .sys_clk(sys_clk),
        .sys_rd_en(b_sys_re),
        .sys_wr_en(b_wr_en),
        .sys_addr(sys_addr),
        .sys_wr_data(sys_wr_data),
        .sys_rd_data(b_sys_rd_data),

        .pixel_clk(pixel_clk),
        .pixel_rd_en(b_pix_re),
        .pixel_addr(pixel_addr),
        .pixel_rd_data(b_pix_rd_data)
    );

    //按前后缓冲编号选择读出数据
    assign sys_rd_data = back_buffer ? b_sys_rd_data : a_sys_rd_data;
    assign pixel_rd_data = front_buffer ? b_pix_rd_data : a_pix_rd_data;

endmodule
