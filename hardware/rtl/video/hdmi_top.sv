`timescale 1ns / 1ps
module hdmi_top(
    input clk_pix,
    input clk_pix_x5,
    input video_rst,
    input logic [23:0] rgb,
    input de,
    input hsync,
    input vsync,

    output logic hdmi_clk_p,
    output logic hdmi_clk_n,
    output logic [2:0] hdmi_d_p,
    output logic [2:0] hdmi_d_n
);

    //RGB 三路分别编码，消隐期间由蓝色通道传送行场同步
    logic [9:0] blue_tmds, green_tmds, red_tmds;
    tmds_encoder blue_tmds_encoder (
        .clk(clk_pix),
        .rst(video_rst),
        .data_in(rgb[7:0]),
        .ctrl_in({vsync,hsync}),
        .video_on(de),
        .tmds_out(blue_tmds)
    );

    tmds_encoder green_tmds_encoder (
        .clk(clk_pix),
        .rst(video_rst),
        .data_in(rgb[15:8]),
        .ctrl_in(2'd0),
        .video_on(de),
        .tmds_out(green_tmds)
    );

    tmds_encoder red_tmds_encoder (
        .clk(clk_pix),
        .rst(video_rst),
        .data_in(rgb[23:16]),
        .ctrl_in(2'd0),
        .video_on(de),
        .tmds_out(red_tmds)
    );

    //三路 TMDS 数据并串转换后差分输出
    hdmi_serializer d0_hdmi_serializer (
        .clk_pix(clk_pix),
        .clk_pix_x5(clk_pix_x5),
        .rst(video_rst),
        .tmds_in(blue_tmds),
        .tmds_p(hdmi_d_p[0]),
        .tmds_n(hdmi_d_n[0])
    );

    hdmi_serializer d1_hdmi_serializer (
        .clk_pix(clk_pix),
        .clk_pix_x5(clk_pix_x5),
        .rst(video_rst),
        .tmds_in(green_tmds),
        .tmds_p(hdmi_d_p[1]),
        .tmds_n(hdmi_d_n[1])
    );

    hdmi_serializer d2_hdmi_serializer (
        .clk_pix(clk_pix),
        .clk_pix_x5(clk_pix_x5),
        .rst(video_rst),
        .tmds_in(red_tmds),
        .tmds_p(hdmi_d_p[2]),
        .tmds_n(hdmi_d_n[2])
    );

    //利用双沿输出产生 HDMI 差分时钟
    logic hdmi_clk_single;
    ODDR #(
        .DDR_CLK_EDGE("SAME_EDGE"),
        .INIT(1'b0),
        .SRTYPE("ASYNC")
    ) u_oddr (
        .Q(hdmi_clk_single),
        .C(clk_pix),
        .CE(1'b1),
        .D1(1'b1),
        .D2(1'b0),
        .R(1'b0),
        .S(1'b0)
    );

    OBUFDS u_obufds (
        .I (hdmi_clk_single),
        .O (hdmi_clk_p),
        .OB (hdmi_clk_n)
    );

endmodule
