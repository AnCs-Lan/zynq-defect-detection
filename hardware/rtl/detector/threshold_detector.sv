`timescale 1ns/1ps
module threshold_detector(
    input [7:0] pixel_data,
    input pixel_valid,
    input [7:0] threshold,
    input inside_roi,
    output defect_valid
);
    //ROI 内灰度严格小于阈值的有效像素判为缺陷
    assign defect_valid = pixel_valid && (pixel_data < threshold) && inside_roi;
endmodule
