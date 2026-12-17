`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/23/2026 03:13:48 PM
// Design Name:
// Module Name: pixel_coord_gen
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


module pixel_coord_gen(
    input clk,
    input rst_n,
    input frame_start,
    input pixel_valid,
    output logic [8:0] pixel_x,
    output logic [7:0] pixel_y
    );

    //只在像素有效时推进坐标，行末换行，末像素坐标保持不变
    always_ff @(posedge clk or negedge rst_n) begin
        if(~rst_n) begin
            pixel_x <= 9'd0;
            pixel_y <= 8'd0;
        end else if (frame_start) begin
            pixel_x <= 9'd0;
            pixel_y <= 8'd0;
        end else if(pixel_valid) begin
            pixel_x <= (pixel_x >= 9'd319 && pixel_y != 8'd239) ?
                        9'd0 : pixel_x + (pixel_x != 9'd319);
            pixel_y <= (pixel_x >= 9'd319 && pixel_y != 8'd239) ? pixel_y + 8'd1 : pixel_y;
        end
    end

endmodule
