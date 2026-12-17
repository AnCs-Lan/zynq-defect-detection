`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:
// Engineer:
//
// Create Date: 12/03/2026 09:52:28 PM
// Design Name:
// Module Name: frame_process_ctrl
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


module frame_process_ctrl(
    input logic clk,
    input logic rst_n,

    //外部帧写入控制
    input  logic frame_req,
    input  logic write_done,
    input  logic frame_abort,
    input  logic [41:0] frame_cfg_in,

    output logic ready,
    output logic write_enable,
    output logic busy,

    //frame_reader 控制
    output logic detect_start,

    //defect_core 参数与结果
    output logic [41:0] detect_cfg,
    input  logic result_valid,
    input  logic [63:0] result_bbox,
    input  logic result_rect_valid,

    //frame_buffer_ctrl 接口
    input  logic write_allowed,
    output logic frame_ready,
    output logic [106:0] display_cfg
);
    typedef enum logic [2:0] {
        IDLE = 3'b000,
        WRITE_START = 3'b001,
        WRITE = 3'b010,
        DETECT_START = 3'b011,
        DETECT = 3'b100,
        SUBMIT = 3'b101,
        WAIT_SWAP_LOW = 3'b110,
        WAIT_SWAP_HIGH = 3'b111
    } state_e;
    state_e proc_state;
    logic [64:0] hold_cfg;

    //依次完成写帧、检测和换帧
    always_ff @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            proc_state <= IDLE;
            detect_cfg <= '0;
            hold_cfg <= '0;
        end else begin
            case (proc_state)
                IDLE: if(frame_req&&ready&&!frame_abort) proc_state <= WRITE_START;
                //开始写帧时锁存 ROI 和阈值
                WRITE_START: begin
                    if (frame_abort) proc_state <= IDLE;
                    else begin
                        detect_cfg <= frame_cfg_in;
                        proc_state <= WRITE;
                    end
                end
                WRITE: if(frame_abort) proc_state <= IDLE;
                       else if(write_done) proc_state <= DETECT_START;
                DETECT_START: proc_state <= DETECT;
                //检测完成后保存整体框坐标和显示使能
                DETECT:
                    if(result_valid) begin
                        proc_state <= SUBMIT;
                        hold_cfg <= {result_bbox,result_rect_valid};
                    end
                SUBMIT: proc_state <= WAIT_SWAP_LOW;
                //等待写许可先撤销再恢复，确认换帧完成
                WAIT_SWAP_LOW: if(!write_allowed) proc_state <= WAIT_SWAP_HIGH;
                WAIT_SWAP_HIGH: if(write_allowed) proc_state <= IDLE;
                default:;
            endcase
        end
    end

    //根据当前状态产生控制信号并打包显示参数
    always_comb begin
        busy = (proc_state != IDLE);
        ready = (proc_state == IDLE) && write_allowed;
        write_enable = (proc_state == WRITE) || (proc_state == WRITE_START);
        detect_start = proc_state == DETECT_START;
        frame_ready = proc_state == SUBMIT;
        display_cfg = {detect_cfg,hold_cfg};
    end


endmodule
