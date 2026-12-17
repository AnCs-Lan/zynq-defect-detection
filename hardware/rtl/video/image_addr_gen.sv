`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/28/2026 09:13:56 PM
// Design Name:
// Module Name: image_addr_gen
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


module image_addr_gen(
    input [9:0] h_cnt,
    input [9:0] v_cnt,
    input de,
    output logic [16:0] addr,
    output logic rd_en
    );

    logic [16:0] x_ext;
    logic [16:0] y_ext;
    //显示坐标除以 2 得到源图坐标
    assign x_ext = {7'd0,(h_cnt >> 1)};
    assign y_ext = {7'd0,(v_cnt >> 1)};
    assign rd_en = de;
    //按行寻址，地址为 y×320+x
    assign addr = de ? ((y_ext << 8) + (y_ext << 6) + x_ext) : 17'd0;

endmodule
