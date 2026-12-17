`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/02/2026 06:07:43 PM
// Design Name:
// Module Name: frame_buffer_ctrl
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


module frame_buffer_ctrl #(
    parameter int unsigned CFG_WIDTH = 107
)(
    input sys_clk,
    input sys_rst_n,
    input frame_ready,
    input logic [CFG_WIDTH-1:0] cfg_in,

    output logic back_buffer,
    output logic write_allowed,

    input pixel_clk,
    input pixel_rst_n,
    input frame_switch_point,

    output logic [CFG_WIDTH-1:0] cfg_active,
    output logic front_buffer,
    output logic display_valid
    );

    logic swap_req;
    logic swap_ack;

    logic req_sync;
    logic ack_sync;

    logic [CFG_WIDTH-1:0] cfg_hold;

    typedef enum logic [1:0] {
        SYS_IDLE = 2'b00,
        PREPARE = 2'b01,
        WAIT_ACK_HIGH = 2'b10,
        WAIT_ACK_LOW = 2'b11
    } sys_state_e;

    sys_state_e req_state;



    //系统端先锁存显示参数并暂停写入，再发换帧请求
    always_ff @(posedge sys_clk or negedge sys_rst_n) begin
        if(~sys_rst_n) begin
            back_buffer <= 1'd1;
            write_allowed <= 1'd1;
            swap_req <= 1'd0;
            cfg_hold <= '0;
            req_state <= SYS_IDLE;
        end else begin
            case (req_state)
                SYS_IDLE: begin
                    if(frame_ready) begin
                        write_allowed <= 1'd0;
                        cfg_hold <= cfg_in;
                        req_state <= PREPARE;
                    end
                end PREPARE: begin
                        swap_req <= 1'd1;
                        req_state <= WAIT_ACK_HIGH;
                end WAIT_ACK_HIGH: begin
                    //收到换帧确认后切换后缓冲
                    if (ack_sync) begin
                        back_buffer <= ~back_buffer;
                        swap_req <= 1'd0;
                        req_state <= WAIT_ACK_LOW;
                    end
                end WAIT_ACK_LOW : begin
                    if(~ack_sync) begin
                        write_allowed <= 1'd1;
                        req_state <= SYS_IDLE;
                    end
                end default: ;
            endcase
        end
    end
    //将换帧请求同步到像素时钟域
    cdc_sync req_cdc_sync (
        .clk(pixel_clk),
        .rst_n(pixel_rst_n),
        .async_in(swap_req),
        .sync_out(req_sync)
    );

    typedef enum logic {
        PIX_IDLE = 1'b0,
        WAIT_REQ_LOW = 1'b1
    } pix_state_e;
    pix_state_e ack_state;

    //像素端在场消隐开始时切换前缓冲和显示参数
    always_ff @(posedge pixel_clk or negedge pixel_rst_n) begin
        if(~pixel_rst_n) begin
            front_buffer <= 1'd0;
            display_valid <= 1'd0;
            swap_ack <= 1'd0;
            cfg_active <= '0;
            ack_state <= PIX_IDLE;
        end else begin
            case (ack_state)
                PIX_IDLE: begin
                    if(frame_switch_point && req_sync) begin
                        front_buffer <= ~front_buffer;
                        display_valid <= 1'd1;
                        cfg_active <= cfg_hold;
                        swap_ack <= 1'd1;
                        ack_state <= WAIT_REQ_LOW;
                    end
                end WAIT_REQ_LOW: begin
                    if(~req_sync) begin
                        swap_ack <= 1'd0;
                        ack_state <= PIX_IDLE;
                    end
                end default: ;
            endcase
        end
    end

    //将换帧确认同步回系统时钟域
    cdc_sync ack_cdc_sync (
        .clk(sys_clk),
        .rst_n(sys_rst_n),
        .async_in(swap_ack),
        .sync_out(ack_sync)
    );

endmodule
