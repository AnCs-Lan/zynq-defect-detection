`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 11/29/2026 04:52:28 PM
// Design Name:
// Module Name: key_debounce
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


module key_debounce #(
    parameter int ClkFreq = 25_000_000,
    parameter int DeBounceMs = 20
)(
    input clk,
    input rst_n,
    input key_in,
    output logic key_state,
    output logic key_pressed
    );

    localparam int CntMax = (ClkFreq/1000) * DeBounceMs;
    localparam int CntWidth = (CntMax > 1) ? $clog2(CntMax) : 1;

    (* ASYNC_REG = "TRUE" *)
    logic [1:0] key_sync;

    //将按键电平同步到像素时钟域
    always_ff @(posedge clk or negedge rst_n) begin
        if(~rst_n) key_sync <= 2'b11;
        else key_sync <= {key_sync[0],key_in};
    end

    logic [CntWidth-1:0] cnt;

    //电平稳定达到消抖时间后更新状态，按下时输出单拍脉冲
    always_ff @(posedge clk or negedge rst_n) begin
        if(~rst_n) begin
            cnt <= '0;
            key_state <= 1'd1;
            key_pressed <= 1'd0;
        end else begin
            key_pressed <= 1'd0;
            if(key_sync[1] == key_state) begin
                cnt <= '0;
            end
            else if (cnt == CntMax - 1) begin
                cnt <= '0;
                key_state <= key_sync[1];
                if(!key_sync[1]) begin
                    key_pressed <= 1'd1;
                end
            end else begin
                cnt <= cnt + 1'd1;
            end
        end
    end

endmodule
