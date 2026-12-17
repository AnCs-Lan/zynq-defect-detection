`timescale 1ns / 1ps
//按低字节优先的顺序将像素写入后缓冲
module frame_ingress (
    input  logic clk, rst_n,
    input  logic start_pulse, finish_pulse, abort_pulse,
    output logic ingress_start_ready, ingress_finish_ready,
    output logic ingress_abort_ready, ingress_active, ingress_accepting,
    input  logic [31:0] pixel_word_data,
    input  logic pixel_word_valid,
    output logic pixel_word_ready,
    output logic [16:0] pixel_count,
    input  logic core_ready, core_write_enable,
    output logic frame_req, write_done, frame_abort,
    output logic source_wr_en,
    output logic [16:0] source_wr_addr,
    output logic [7:0] source_wr_data
);
    localparam logic [16:0] PIXELS = 17'd76800;
    localparam logic [14:0] WORDS = 15'd19200;
    typedef enum logic [2:0] {IDLE, REQUEST, RECEIVE, DRAIN, ABORTING} state_t;
    state_t state;

    //分别统计已接收的数据字和已写入 RAM 的像素
    logic [14:0] word_count;
    logic [31:0] shift_reg;
    logic [2:0] bytes_left;
    logic word_fire;

    assign ingress_start_ready = rst_n && state == IDLE && core_ready && bytes_left == 0;
    assign ingress_active = rst_n && state != IDLE;
    assign ingress_accepting = rst_n && state == RECEIVE && core_write_enable && word_count < WORDS;
    assign ingress_abort_ready = rst_n && (state == REQUEST || state == RECEIVE);
    assign frame_req = rst_n && state == REQUEST;
    assign frame_abort = rst_n && state == ABORTING;

    //当前字拆完前暂停接收下一字
    assign pixel_word_ready = rst_n && state != ABORTING && bytes_left == 0;
    assign word_fire = ingress_accepting && pixel_word_valid && pixel_word_ready;
    assign source_wr_en = rst_n && (state == RECEIVE || state == DRAIN) &&
                          core_write_enable && bytes_left != 0 && pixel_count < PIXELS;
    assign source_wr_addr = pixel_count;
    assign source_wr_data = shift_reg[7:0];

    //收齐数据字即可接受 FINISH，写完所有像素才发 write_done
    assign ingress_finish_ready = rst_n && state == RECEIVE && word_count == WORDS;
    assign write_done = rst_n && state == DRAIN && core_write_enable &&
                        word_count == WORDS && pixel_count == PIXELS && bytes_left == 0;

    //申请写帧，接收数据，等待剩余像素写完
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
        end else begin
            case (state)
                IDLE: if (start_pulse && ingress_start_ready) state <= REQUEST;
                REQUEST: if (abort_pulse) state <= ABORTING;
                         else if (core_ready) state <= RECEIVE;
                RECEIVE: if (abort_pulse) state <= ABORTING;
                         else if (finish_pulse && ingress_finish_ready) state <= DRAIN;
                DRAIN: if (write_done) state <= IDLE;
                ABORTING: if (core_ready) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    //每写入一个像素，数据右移 8 位并递增写地址
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            word_count <= '0;
            pixel_count <= '0;
            shift_reg <= '0;
            bytes_left <= '0;
        end else if (state == ABORTING || (start_pulse && ingress_start_ready)) begin
            //中止时丢弃剩余字节，核心就绪后清除计数
            shift_reg <= '0;
            bytes_left <= '0;
            if (core_ready) begin
                word_count <= '0;
                pixel_count <= '0;
            end
        end else if (word_fire) begin
            word_count <= word_count + 1'b1;
            shift_reg <= pixel_word_data;
            bytes_left <= 3'd4;
        end else if (source_wr_en) begin
            pixel_count <= pixel_count + 1'b1;
            shift_reg <= {8'd0, shift_reg[31:8]};
            bytes_left <= bytes_left - 1'b1;
        end
    end
endmodule
