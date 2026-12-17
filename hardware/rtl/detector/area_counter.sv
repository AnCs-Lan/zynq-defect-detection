`timescale 1ns/1ps
module area_counter(
    input logic frame_start,
    input logic frame_end,
    input defect_valid,
    input rst_n,
    input clk,
    output logic [31:0]  result_area,
    output logic result_valid
);
    logic [16:0] area_cnt, area_next;
    //帧尾直接锁存更新后的面积，计入最后一个像素
    assign area_next = area_cnt + (defect_valid ? 17'd1 : 17'd0);
    always @(posedge clk or negedge rst_n) begin
        result_valid <= 1'd0;
        if (~rst_n) begin
            area_cnt <= 17'd0;
            result_area <= 32'd0;
            result_valid <= 1'd0;
        end else if (frame_start) begin
            area_cnt <= 17'd0;
        end else if (frame_end) begin
            result_valid <= 1'd1;
            result_area <= area_next;
            area_cnt <= area_next;
        end else if (defect_valid) area_cnt <= area_cnt + 1'd1;

    end
endmodule;
