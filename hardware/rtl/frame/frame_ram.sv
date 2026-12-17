`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/03/2026 02:22:40 PM
// Design Name:
// Module Name: frame_ram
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


module frame_ram(
    //A 端口用于系统时钟域读写
    input  logic        sys_clk,
    input  logic        sys_wr_en,
    input  logic        sys_rd_en,
    input  logic [16:0] sys_addr,
    input  logic [7:0]  sys_wr_data,
    output logic [7:0]  sys_rd_data,

    //B 端口用于像素时钟域读取
    input  logic        pixel_clk,
    input  logic        pixel_rd_en,
    input  logic [16:0] pixel_addr,
    output logic [7:0]  pixel_rd_data
);

    //一块 RAM 保存一帧 320×240 灰度图
    (* ram_style = "block" *)
    logic [7:0] mem [0:76799];

    //系统端口优先写入，检测时同步读出
    always_ff @(posedge sys_clk) begin
        if (sys_wr_en)
            mem[sys_addr] <= sys_wr_data;
        else if (sys_rd_en)
            sys_rd_data <= mem[sys_addr];
    end

    //显示端口按像素时钟同步读出
    always_ff @(posedge pixel_clk) begin
        if (pixel_rd_en)
            pixel_rd_data <= mem[pixel_addr];
    end

endmodule
