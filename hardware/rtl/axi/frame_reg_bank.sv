`timescale 1ns / 1ps
//START 锁存本帧参数，PS 写 ACK 后释放结果
module frame_reg_bank #(
    parameter integer ADDR_WIDTH = 16
)(
    input  logic clk,
    input  logic rst_n,

    //内部写接口
    input  logic [ADDR_WIDTH-1:0] wr_addr,
    input  logic [31:0] wr_data,
    input  logic [3:0] wr_strb,
    input  logic wr_valid,
    output logic wr_ready,
    output logic [1:0] wr_resp,

    //内部读接口
    input  logic [ADDR_WIDTH-1:0] rd_addr,
    input  logic rd_valid,
    output logic rd_ready,
    output logic [31:0] rd_data,
    output logic [1:0] rd_resp,

    //图像处理系统状态
    input  logic core_online,
    input  logic core_busy,

    //帧输入控制接口
    input  logic ingress_start_ready,
    input  logic ingress_finish_ready,
    input  logic ingress_abort_ready,
    input  logic ingress_active,

    output logic start_pulse,
    output logic finish_pulse,
    output logic abort_pulse,

    output logic [41:0] frame_cfg,

    //像素数据输入接口
    input  logic ingress_accepting,
    input  logic pixel_word_ready,

    output logic pixel_word_valid,
    output logic [31:0] pixel_word_data,

    input  logic [16:0] pixel_count,

    //检测结果接口
    output logic frame_mode,
    output logic [31:0] frame_amin,
    input logic [15:0] ccl_count,
    output logic [15:0] ccl_rd_addr,
    input logic [95:0] ccl_rd_data,
    input  logic result_valid,
    input  logic [31:0] result_area,
    input  logic [63:0] result_bbox
);

    //AXI 响应编码
    localparam logic [1:0]
        OKAY   = 2'b00,
        SLVERR = 2'b10;

    //寄存器地址映射
    localparam logic [ADDR_WIDTH-1:0]
        REG_ID            = 'h0000,
        REG_VERSION       = 'h0004,
        REG_CONTROL       = 'h0008,
        REG_STATUS        = 'h000C,

        REG_ROI_MIN       = 'h0010,
        REG_ROI_MAX       = 'h0014,
        REG_THRESHOLD     = 'h0018,
        REG_MODE          = 'h001C,
        REG_AMIN          = 'h0020,
        REG_FRAME_ID      = 'h0024,

        REG_PIXEL_DATA    = 'h0100,
        REG_PIXEL_COUNT   = 'h0104,
        REG_INPUT_STATUS  = 'h0108,

        REG_RESULT_STATUS = 'h0200,
        REG_RESULT_AREA   = 'h0204,
        REG_RESULT_MIN    = 'h0208,
        REG_RESULT_MAX    = 'h020C,
        REG_RESULT_K_N    = 'h0210,
        REG_RESULT_ID     = 'h0214,
        REG_RESULT_ACK    = 'h0218,
        REG_CCL_INDEX     = 'h021C,
        REG_CCL_AREA      = 'h0220,
        REG_CCL_MIN       = 'h0224,
        REG_CCL_MAX       = 'h0228;

    //CONTROL 命令定义
    localparam logic [31:0]
        CMD_START       = 32'h00000001,
        CMD_FINISH      = 32'h00000002,
        CMD_ABORT       = 32'h00000004,
        CMD_CLEAR_ERROR = 32'h00000008;

    logic [31:0] roi_min_reg, roi_max_reg, threshold_reg, amin_reg, frame_id_reg;
    logic mode_reg;
    logic [15:0] count_hold;
    logic record_valid;
    logic [31:0] active_id, area_hold, result_id_hold;
    logic [63:0] bbox_hold;
    logic awaiting_result, capture_result, result_available, sticky_error;
    logic cfg_ok, busy, can_start, frame_active, can_write, can_finish, can_abort;
    logic wr_fire, wr_ok, ctrl_wr;
    logic [31:0] byte_mask, cmd, threshold_next;

    //按 WSTRB 合并配置字节，屏蔽命令中的无效字节
    assign byte_mask = {{8{wr_strb[3]}}, {8{wr_strb[2]}}, {8{wr_strb[1]}}, {8{wr_strb[0]}}};
    assign cmd = wr_data & byte_mask;
    function automatic logic [31:0] merge_bytes(input logic [31:0] old_data,
                                                input logic [31:0] data,
                                                input logic [31:0] mask);
        return (old_data & ~mask) | (data & mask);
    endfunction

    assign threshold_next = merge_bytes(threshold_reg, wr_data, byte_mask);
    //检查 ROI 坐标顺序和图像边界
    assign cfg_ok = roi_min_reg[15:0]  <= roi_max_reg[15:0] &&
                    roi_min_reg[31:16] <= roi_max_reg[31:16] &&
                    roi_max_reg[15:0]  <= 16'd319 && roi_max_reg[31:16] <= 16'd239;

    //命令校验和状态回读共用同一组条件
    assign busy = awaiting_result || ingress_active || core_busy;
    assign can_start = core_online && ingress_start_ready && !busy && !result_available && cfg_ok;
    assign frame_active = core_online && awaiting_result;
    assign can_write  = frame_active && ingress_accepting;
    assign can_finish = frame_active && ingress_finish_ready;
    assign can_abort  = frame_active && ingress_abort_ready;

    //合法像素写等待解包器空闲，非法写直接返回错误
    always_comb begin
        wr_ready = rst_n;
        wr_resp = OKAY;
        case (wr_addr)
            REG_ROI_MIN, REG_ROI_MAX, REG_AMIN, REG_FRAME_ID: wr_resp = OKAY;
            REG_THRESHOLD: if (threshold_next > 255) wr_resp = SLVERR;
            REG_MODE: if (cmd > 1) wr_resp = SLVERR;
            REG_CCL_INDEX: if (cmd > 65535) wr_resp = SLVERR;
            REG_CONTROL: begin
                case (cmd)
                    32'd0, CMD_CLEAR_ERROR: wr_resp = OKAY;
                    CMD_START:  if (!can_start)  wr_resp = SLVERR;
                    CMD_FINISH: if (!can_finish) wr_resp = SLVERR;
                    CMD_ABORT:  if (!can_abort)  wr_resp = SLVERR;
                    default: wr_resp = SLVERR;
                endcase
            end
            REG_PIXEL_DATA: begin
                if (wr_strb != 0) begin
                    if (wr_strb != 4'hF || !can_write) wr_resp = SLVERR;
                    else wr_ready = rst_n && pixel_word_ready;
                end
            end
            REG_RESULT_ACK: if (cmd > 1) wr_resp = SLVERR;
            default: wr_resp = SLVERR;
        endcase
    end

    //控制寄存器写成功后产生单拍命令
    assign wr_fire = wr_valid && wr_ready;
    assign wr_ok = wr_fire && wr_resp == OKAY;
    assign ctrl_wr = wr_ok && wr_addr == REG_CONTROL;
    assign start_pulse  = ctrl_wr && cmd == CMD_START;
    assign finish_pulse = ctrl_wr && cmd == CMD_FINISH;
    assign abort_pulse  = ctrl_wr && cmd == CMD_ABORT;

    //等待解包器就绪时保持像素字有效
    assign pixel_word_valid = rst_n && wr_valid && wr_addr == REG_PIXEL_DATA &&
                              wr_strb == 4'hF && can_write;
    assign pixel_word_data = wr_data;

    //切换记录索引后等一拍，让结果 RAM 输出新数据
    logic index_pending;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ccl_rd_addr <= '0;
            index_pending <= 1'b0;
        end else begin
            index_pending <= wr_ok && wr_addr == REG_CCL_INDEX;
            if (wr_ok && wr_addr == REG_CCL_INDEX) begin
                if (wr_strb[0]) ccl_rd_addr[7:0] <= wr_data[7:0];
                if (wr_strb[1]) ccl_rd_addr[15:8] <= wr_data[15:8];
            end
        end
    end
    assign record_valid = result_available && ccl_rd_addr < count_hold && count_hold != 16'hffff;
    assign rd_ready = rst_n && !index_pending;
    //按地址回读配置、状态和检测结果
    always_comb begin
        rd_data = '0;
        rd_resp = OKAY;
        case (rd_addr)
            REG_ID:          rd_data = 32'h44454654; // DEFT
            REG_VERSION:     rd_data = 32'h00010001;
            REG_STATUS: begin
                rd_data[0] = can_start;
                rd_data[1] = busy;
                rd_data[2] = ingress_active;
                rd_data[3] = result_available;
                rd_data[4] = sticky_error;
                rd_data[5] = core_online;
                rd_data[6] = cfg_ok;
            end
            REG_ROI_MIN:     rd_data = roi_min_reg;
            REG_ROI_MAX:     rd_data = roi_max_reg;
            REG_THRESHOLD:   rd_data = threshold_reg;
            REG_MODE:        rd_data[0] = mode_reg;
            REG_AMIN:        rd_data = amin_reg;
            REG_FRAME_ID:    rd_data = frame_id_reg;
            REG_PIXEL_COUNT: rd_data = {15'd0, pixel_count};
            REG_INPUT_STATUS: begin
                rd_data[0] = can_write;
                rd_data[1] = can_write && pixel_word_ready;
                rd_data[2] = can_finish;
                rd_data[3] = can_abort;
            end
            REG_RESULT_STATUS: rd_data[0] = result_available;
            REG_RESULT_AREA:   rd_data = area_hold;
            //坐标回读时低 16 位为 x，高 16 位为 y
            REG_RESULT_MIN:    rd_data = {bbox_hold[47:32], bbox_hold[63:48]};
            REG_RESULT_MAX:    rd_data = {bbox_hold[15:0], bbox_hold[31:16]};
            //K 和 N 均为筛选后保留的连通域数
            REG_RESULT_K_N:    rd_data = {count_hold, count_hold};
            REG_CCL_INDEX:     rd_data[15:0] = ccl_rd_addr;
            REG_CCL_AREA:      if (record_valid) rd_data = ccl_rd_data[95:64];
            REG_CCL_MIN:       if (record_valid) rd_data = {ccl_rd_data[47:32], ccl_rd_data[63:48]};
            REG_CCL_MAX:       if (record_valid) rd_data = {ccl_rd_data[15:0], ccl_rd_data[31:16]};
            REG_RESULT_ID:     rd_data = result_id_hold;
            default: rd_resp = SLVERR;
        endcase
    end

    //允许提前写入下一帧配置
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            roi_min_reg <= '0;
            roi_max_reg <= {16'd239, 16'd319};
            threshold_reg <= 32'd100;
            mode_reg <= 1'b0;
            amin_reg <= '0;
            frame_id_reg <= '0;
        end else if (wr_ok) begin
            case (wr_addr)
                REG_ROI_MIN:   roi_min_reg   <= merge_bytes(roi_min_reg, wr_data, byte_mask);
                REG_ROI_MAX:   roi_max_reg   <= merge_bytes(roi_max_reg, wr_data, byte_mask);
                REG_THRESHOLD: threshold_reg <= threshold_next;
                REG_MODE:      if (wr_strb[0]) mode_reg <= wr_data[0];
                REG_AMIN:      amin_reg      <= merge_bytes(amin_reg, wr_data, byte_mask);
                REG_FRAME_ID:  frame_id_reg  <= merge_bytes(frame_id_reg, wr_data, byte_mask);
                default: ;
            endcase
        end
    end

    assign capture_result = frame_active && result_valid && !abort_pulse;

    //锁存本帧参数和帧号，跟踪处理状态
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            frame_mode <= 1'b0;
            frame_amin <= '0;
            frame_cfg <= '0;
            active_id <= '0;
            awaiting_result <= 1'b0;
            sticky_error <= 1'b0;
        end else begin
            if (start_pulse) begin
                frame_mode <= mode_reg;
                frame_amin <= amin_reg;
                frame_cfg <= {roi_min_reg[8:0], roi_min_reg[23:16],
                              roi_max_reg[8:0], roi_max_reg[23:16], threshold_reg[7:0]};
                active_id <= frame_id_reg;
                awaiting_result <= 1'b1;
            end else if (!core_online || abort_pulse || capture_result) begin
                awaiting_result <= 1'b0;
            end

            //非法写入或处理中掉线时保留错误标志
            if ((wr_fire && wr_resp == SLVERR) || (!core_online && awaiting_result))
                sticky_error <= 1'b1;
            else if (ctrl_wr && cmd == CMD_CLEAR_ERROR)
                sticky_error <= 1'b0;
        end
    end

    //新结果和 ACK 同拍时优先保留新结果
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count_hold <= '0;
            area_hold <= '0;
            bbox_hold <= '1;
            result_id_hold <= '0;
            result_available <= 1'b0;
        end else if (capture_result) begin
            count_hold <= frame_mode ? ccl_count : 16'd0;
            area_hold <= result_area;
            bbox_hold <= result_bbox;
            result_id_hold <= active_id;
            result_available <= 1'b1;
        end else if (wr_ok && wr_addr == REG_RESULT_ACK && cmd == 1) begin
            result_available <= 1'b0;
        end
    end
endmodule
