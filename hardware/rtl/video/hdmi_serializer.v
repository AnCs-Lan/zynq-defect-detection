`timescale 1ns / 1ps

//级联两个 OSERDESE2，将 10 位 TMDS 数据串行输出
//低位先发，主串行器接收低 8 位，从串行器接收高 2 位

module hdmi_serializer (
    input  wire        clk_pix,      //像素时钟
    input  wire        clk_pix_x5,   //五倍像素时钟
    input  wire        rst,          //高电平复位
    input  wire [9:0]  tmds_in,      //10 位 TMDS 数据
    output wire        tmds_p,       //差分输出正端
    output wire        tmds_n        //差分输出负端
);

    wire cascade_do, cascade_to;
    wire serial_out_w;

    //从串行器将高两位送入主串行器
    OSERDESE2 #(
        .DATA_RATE_OQ   ("DDR"),
        .DATA_RATE_TQ   ("SDR"),
        .DATA_WIDTH     (10),
        .INIT_OQ        (1'b0),
        .INIT_TQ        (1'b0),
        .SERDES_MODE    ("SLAVE"),
        .SRVAL_OQ       (1'b0),
        .SRVAL_TQ       (1'b0),
        .TRISTATE_WIDTH (1)
    ) u_slave (
        .OQ        (),
        .OFB       (),
        .TQ        (),
        .TFB       (),
        .SHIFTOUT1 (cascade_do),   //接主串行器 SHIFTIN1
        .SHIFTOUT2 (cascade_to),   //接主串行器 SHIFTIN2
        .TBYTEOUT  (),
        .CLK       (clk_pix_x5),
        .CLKDIV    (clk_pix),
        .D1        (1'b0),
        .D2        (1'b0),
        .D3        (tmds_in[8]),   //第 9 位
        .D4        (tmds_in[9]),   //第 10 位
        .D5        (1'b0),
        .D6        (1'b0),
        .D7        (1'b0),
        .D8        (1'b0),
        .OCE       (1'b1),
        .RST       (rst),
        .SHIFTIN1  (1'b0),
        .SHIFTIN2  (1'b0),
        .T1        (1'b0),
        .T2        (1'b0),
        .T3        (1'b0),
        .T4        (1'b0),
        .TBYTEIN   (1'b0),
        .TCE       (1'b0)
    );

    //主串行器在五倍时钟的双沿依次发送 10 位数据
    OSERDESE2 #(
        .DATA_RATE_OQ   ("DDR"),
        .DATA_RATE_TQ   ("SDR"),
        .DATA_WIDTH     (10),
        .INIT_OQ        (1'b0),
        .INIT_TQ        (1'b0),
        .SERDES_MODE    ("MASTER"),
        .SRVAL_OQ       (1'b0),
        .SRVAL_TQ       (1'b0),
        .TRISTATE_WIDTH (1)
    ) u_master (
        .OQ        (serial_out_w),
        .OFB       (),
        .TQ        (),
        .TFB       (),
        .SHIFTOUT1 (),
        .SHIFTOUT2 (),
        .TBYTEOUT  (),
        .CLK       (clk_pix_x5),
        .CLKDIV    (clk_pix),
        .D1        (tmds_in[0]),   //第 1 位
        .D2        (tmds_in[1]),
        .D3        (tmds_in[2]),
        .D4        (tmds_in[3]),
        .D5        (tmds_in[4]),
        .D6        (tmds_in[5]),
        .D7        (tmds_in[6]),
        .D8        (tmds_in[7]),   //第 8 位
        .OCE       (1'b1),
        .RST       (rst),
        .SHIFTIN1  (cascade_do),   //接从串行器 SHIFTOUT1
        .SHIFTIN2  (cascade_to),   //接从串行器 SHIFTOUT2
        .T1        (1'b0),
        .T2        (1'b0),
        .T3        (1'b0),
        .T4        (1'b0),
        .TBYTEIN   (1'b0),
        .TCE       (1'b0)
    );

    //单端信号转差分输出
    OBUFDS #(
        .IOSTANDARD ("TMDS_33"),
        .SLEW       ("FAST")
    ) u_obufds (
        .I  (serial_out_w),
        .O  (tmds_p),
        .OB (tmds_n)
    );

endmodule