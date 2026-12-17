`timescale 1ns / 1ps
//每个源像素对应 2×2 个显示像素，框线宽度为一个显示像素
//边框掩码与灰度图同步切换前后缓冲
module ccl_overlay (
    input logic clk, rst_n, back_buffer,
    input logic clear_pixel,
    input logic [16:0] clear_addr,
    input logic draw,
    input logic [8:0] xmin, xmax,
    input logic [7:0] ymin, ymax,
    output logic finished,
    input logic pixel_clk, front_buffer, rd_en,
    input logic [16:0] rd_addr,
    output logic [3:0] border
);
    typedef enum logic [2:0] {IDLE, TOP, BOTTOM, LEFT, RIGHT} state_t;
    state_t state;
    logic [8:0] x;
    logic [7:0] y;
    logic [16:0] addr;
    logic [3:0] mask;
    logic [3:0] pixels [0:1];

    assign addr = clear_pixel ? clear_addr : 17'd320 * y + {8'd0, x};
    assign finished = state == RIGHT && y == ymax;
    //掩码从低位到高位依次对应左上、右上、左下、右下
    always_comb begin
        case (state)
            TOP:    mask = 4'b0011;
            BOTTOM: mask = 4'b1100;
            LEFT:   mask = 4'b0101;
            RIGHT:  mask = 4'b1010;
            default: mask = 4'b0000;
        endcase
    end

    //依次画上、下、左、右四条边
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            x <= 0;
            y <= 0;
        end else case (state)
            IDLE: if (draw) begin
                x <= xmin;
                y <= ymin;
                state <= TOP;
            end
            TOP, BOTTOM: if (x != xmax) x <= x + 1'b1;
            else begin
                x <= xmin;
                y <= (state == TOP) ? ymax : ymin;
                state <= (state == TOP) ? BOTTOM : LEFT;
            end
            LEFT, RIGHT: if (y != ymax) y <= y + 1'b1;
            else begin
                x <= xmax;
                y <= ymin;
                state <= (state == LEFT) ? RIGHT : IDLE;
            end
            default: state <= IDLE;
        endcase
    end

    //采集时清零，画框时只置位，保留与其他框重叠的边
    for (genvar bank = 0; bank < 2; bank++) begin : buffers
        for (genvar plane = 0; plane < 4; plane++) begin : planes
            (* ram_style = "block" *) logic bits [0:76799];
            always_ff @(posedge clk)
                if (back_buffer == bank && (clear_pixel || mask[plane]))
                    bits[addr] <= !clear_pixel;
            always_ff @(posedge pixel_clk)
                if (front_buffer == bank && rd_en)
                    pixels[bank][plane] <= bits[rd_addr];
        end
    end
    assign border = pixels[front_buffer];
endmodule
