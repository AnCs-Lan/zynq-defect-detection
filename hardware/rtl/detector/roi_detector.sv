module roi_detector (
    input [8:0] roi_xmax,
    input [8:0] roi_xmin,
    input [7:0] roi_ymax,
    input [7:0] roi_ymin,
    input [8:0] pixel_x,
    input [7:0] pixel_y,
    output inside_roi
);
    //ROI 包含左右和上下边界
    assign inside_roi = ((pixel_x >= roi_xmin) && (roi_xmax >= pixel_x)
                        && (pixel_y >= roi_ymin) && (roi_ymax >= pixel_y));
endmodule
