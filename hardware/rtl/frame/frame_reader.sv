`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/03/2026 04:03:55 PM
// Design Name:
// Module Name: frame_reader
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


module frame_reader #(
    parameter int unsigned IMG_SIZE = 76800,
    parameter int unsigned ADDR_WIDTH = 17
)(
    input logic clk,
    input logic rst_n,
    input logic start,

    //RAM 读取接口
    output logic [ADDR_WIDTH-1:0] rd_addr,
    output logic rd_en,

    //defect_core 控制接口
    output logic frame_start,
    output logic pixel_valid,
    output logic frame_end,

    //工作状态
    output logic busy
);

    typedef enum logic [1:0] {
        IDLE = 2'b00,
        BUSYING = 2'b01,
        STOPING = 2'b10
    } state_e;
    state_e reader_state;

    //收到开始信号后，从地址 0 顺序读完整帧
    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            rd_addr <= '0;
            frame_start <= 1'd0;
            pixel_valid <= 1'd0;
            frame_end <= 1'd0;
            busy <= 1'd0;
            reader_state <= IDLE;
            rd_en <= 1'd0;
        end else begin
            case (reader_state)
                IDLE:begin
                    if(start) begin
                        reader_state <= BUSYING;
                        frame_start <= 1'd1;
                        rd_en <= 1'd1;
                        rd_addr <= '0;
                        busy <= 1'd1;
                    end
                end BUSYING:begin
                    frame_start <= 1'd0;
                    if(rd_addr < ADDR_WIDTH'(IMG_SIZE - 1)) begin
                        rd_addr <= rd_addr + 1'd1;
                    end else begin
                        //帧尾信号与最后一个有效像素对齐
                        frame_end <= 1'd1;
                        rd_en <= 1'd0;
                        reader_state <= STOPING;
                    end
                end STOPING: begin
                    frame_end <= 1'd0;
                    busy <= 1'd0;
                    rd_addr <= '0;
                    reader_state <= IDLE;
                end default: ;
            endcase
            //读使能延迟一拍，匹配 RAM 读延迟
            pixel_valid <= rd_en;
        end
    end

endmodule
