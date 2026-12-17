`timescale 1ns / 1ps
//逐行查找种子，按四邻域深度优先遍历
//位图最高位表示待访问，低两位保存回溯方向
module ccl_walk (
    input logic clk, rst_n,
    input logic capture, defect, start,
    input logic [16:0] capture_addr,
    output logic valid, done,
    input logic accept,
    output logic [16:0] area,
    output logic [8:0] xmin, xmax,
    output logic [7:0] ymin, ymax
);
    typedef enum logic [3:0] {
        IDLE, SEED, CHECK_SEED, PROBE, CHECK_NEIGHBOR, PARENT, RETURN_TO_PARENT,
        EMIT, ADVANCE, COMPLETE
    } state_t;
    state_t state;
    localparam logic [1:0] RIGHT=0, LEFT=1, DOWN=2, UP=3;
    logic [8:0] sx, x, nx;
    logic [7:0] sy, y, ny;
    logic [1:0] direction, move_dir;
    logic in_bounds;
    logic [16:0] addr;
    logic [2:0] cell_data;
    (* ram_style = "block" *) logic [2:0] bitmap [0:76799];

    function automatic logic [16:0] offset(input logic [8:0] col, input logic [7:0] row);
        return 17'd320 * row + {8'd0,col};
    endfunction

    assign valid = state == EMIT;
    assign done = state == COMPLETE;
    //探测时依次检查邻点，回溯时读取返回方向
    assign move_dir = (state == RETURN_TO_PARENT) ? cell_data[1:0] : direction;
    always_comb begin
        nx = x;
        ny = y;
        case (move_dir)
            RIGHT: nx = x + 1'b1;
            LEFT:  nx = x - 1'b1;
            DOWN:  ny = y + 1'b1;
            UP:    ny = y - 1'b1;
        endcase
        //向左或向上越界时，无符号坐标分别回绕到 511 或 255
        in_bounds = nx < 320 && ny < 240;
        case (state)
            SEED, CHECK_SEED: addr = offset(sx,sy);
            PROBE, CHECK_NEIGHBOR: addr = in_bounds ? offset(nx,ny) : 17'd0;
            default: addr = offset(x,y);
        endcase
    end

    //采集时覆盖整帧，单端口 RAM 无需额外清零
    logic map_we, map_re;
    logic [16:0] map_addr;
    logic [2:0] map_data;
    assign map_addr = capture ? capture_addr : addr;
    assign map_we = capture || (state == CHECK_SEED && cell_data[2]) ||
                    (state == CHECK_NEIGHBOR && in_bounds && cell_data[2]);
    assign map_re = state == SEED || state == PROBE || state == PARENT;
    //首次访问清除前景位，翻转方向最低位得到返回方向
    assign map_data = capture ? {defect,2'b00} :
                      (state == CHECK_SEED ? 3'b000 : {1'b0, direction ^ 2'b01});
    always_ff @(posedge clk) begin
        if (map_we) bitmap[map_addr] <= map_data;
        else if (map_re) cell_data <= bitmap[map_addr];
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            sx <= '0;
            sy <= '0;
            x <= '0;
            y <= '0;
            direction <= RIGHT;
            area <= '0;
            xmin <= '0;
            xmax <= '0;
            ymin <= '0;
            ymax <= '0;
        end else case (state)
            IDLE: if (start) begin
                sx <= 0;
                sy <= 0;
                state <= SEED;
            end
            //遇到未访问的前景像素，以它为种子初始化面积和边界
            SEED: state <= CHECK_SEED;
            CHECK_SEED: if (cell_data[2]) begin
                x <= sx;
                y <= sy;
                xmin <= sx;
                xmax <= sx;
                ymin <= sy;
                ymax <= sy;
                area <= 1;
                direction <= RIGHT;
                state <= PROBE;
            end else state <= ADVANCE;
            //依次探测右、左、下、上，只统计首次访问的像素
            PROBE: state <= CHECK_NEIGHBOR;
            CHECK_NEIGHBOR: begin
                if (in_bounds && cell_data[2]) begin
                    x <= nx;
                    y <= ny;
                    if (nx < xmin) xmin <= nx;
                    if (nx > xmax) xmax <= nx;
                    if (ny < ymin) ymin <= ny;
                    if (ny > ymax) ymax <= ny;
                    area <= area + 1'b1;
                    direction <= RIGHT;
                    state <= PROBE;
                end else if (direction != UP) begin
                    direction <= direction + 1'b1;
                    state <= PROBE;
                end else if (x == sx && y == sy) state <= EMIT;
                else state <= PARENT;
            end
            //非种子像素探测完四个方向后，退回父像素
            PARENT: state <= RETURN_TO_PARENT;
            RETURN_TO_PARENT: begin
                x <= nx;
                y <= ny;
                direction <= RIGHT;
                state <= PROBE;
            end
            //保持本域结果，等待筛选和画框完成
            EMIT: if (accept) state <= ADVANCE;
            //继续扫描下一个像素
            ADVANCE: begin
                if (sx == 319 && sy == 239) state <= COMPLETE;
                else begin
                    if (sx == 319) begin
                        sx <= 0;
                        sy <= sy + 1'b1;
                    end else sx <= sx + 1'b1;
                    state <= SEED;
                end
            end
            default: state <= IDLE;
        endcase
    end
endmodule
