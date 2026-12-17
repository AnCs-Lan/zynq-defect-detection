`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/02/2026 05:37:55 PM
// Design Name:
// Module Name: cdc_sync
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


module cdc_sync(
    input clk,
    input rst_n,
    input async_in,
    output sync_out
    );

    //用两级触发器同步跨时钟域的单比特信号
    (* ASYNC_REG = "TRUE" *)
    logic [1:0] sync_ff;

    always_ff @(posedge clk or negedge rst_n) begin
        if(~rst_n) begin
            sync_ff <= 2'b00;
        end
        else begin
            sync_ff <= {sync_ff[0],async_in};
        end
    end

    assign sync_out = sync_ff[1];

endmodule
