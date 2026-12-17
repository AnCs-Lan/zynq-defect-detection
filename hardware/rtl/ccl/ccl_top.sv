`timescale 1ns / 1ps
//四连通检测仅在多缺陷模式下启动
module ccl_top (
    input logic clk, rst_n, enable,
    input logic [31:0] amin,
    input logic frame_start, frame_end, pixel_valid, defect_valid,
    input logic [8:0] pixel_x,
    input logic [7:0] pixel_y,
    output logic done,
    output logic [15:0] count,
    input logic [15:0] rd_addr,
    output logic [95:0] rd_data,
    input logic back_buffer, pixel_clk, front_buffer, pixel_rd_en,
    input logic [16:0] pixel_addr,
    output logic [3:0] border
);
    localparam int CAPACITY = 4096;
    localparam int AW = $clog2(CAPACITY);
    logic [16:0] capture_addr, area;
    logic [8:0] xmin, xmax;
    logic [7:0] ymin, ymax;
    logic capture, valid, keep, full, accept, draw, finished;
    logic [31:0] min_area;

    //采集整帧二值图，收到帧尾后开始遍历
    assign capture = enable && pixel_valid;
    assign capture_addr = 17'd320 * pixel_y + {8'd0, pixel_x};
    ccl_walk walk (
        .clk(clk), .rst_n(rst_n), .capture(capture), .capture_addr(capture_addr),
        .defect(defect_valid), .start(enable && frame_end),
        .valid(valid), .accept(accept), .done(done),
        .area(area), .xmin(xmin), .ymin(ymin), .xmax(xmax), .ymax(ymax)
    );

    //小于 Amin 的区域直接跳过，其余区域等画框完成后提交
    assign keep = {15'd0,area} >= min_area;
    assign full = count >= 16'(CAPACITY);
    assign draw = valid && keep && !full;
    assign accept = !keep || full || finished;

    //统计保留的连通域，0xFFFF 表示记录容量不足
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 0;
            min_area <= 0;
        end else if (frame_start) begin
            count <= 0;
            if (enable) min_area <= amin;
        end else if (valid && keep && accept) begin
            count <= full ? 16'hffff : count + 1'b1;
        end
    end

    //每条记录存 51 位，读出时扩展为 96 位
    (* ram_style = "block" *) logic [50:0] records [0:CAPACITY-1];
    logic [50:0] record_q;
    always_ff @(posedge clk) begin
        if (draw && finished) records[count[AW-1:0]] <= {area,xmin,ymin,xmax,ymax};
        if (enable && rd_addr < count) record_q <= records[rd_addr[AW-1:0]];
    end
    assign rd_data = {15'd0,record_q[50:34], 7'd0,record_q[33:25], 8'd0,record_q[24:17],
                      7'd0,record_q[16:8], 8'd0,record_q[7:0]};

    //采集时清除旧框，遍历时绘制保留的矩形
    ccl_overlay overlay (
        .clk(clk), .rst_n(rst_n), .back_buffer(back_buffer),
        .clear_pixel(capture), .clear_addr(capture_addr),
        .draw(draw), .xmin(xmin), .ymin(ymin), .xmax(xmax), .ymax(ymax),
        .finished(finished), .pixel_clk(pixel_clk), .front_buffer(front_buffer),
        .rd_en(pixel_rd_en), .rd_addr(pixel_addr), .border(border)
    );
endmodule
