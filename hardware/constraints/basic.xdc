# ==========================================
# Physical Pin Constraints
# ==========================================

# KEY1
set_property PACKAGE_PIN J16 [get_ports key1]
set_property IOSTANDARD LVCMOS33 [get_ports key1]

# LED1
set_property PACKAGE_PIN K16 [get_ports led1]
set_property IOSTANDARD LVCMOS33 [get_ports led1]

# HDMI Clock
set_property PACKAGE_PIN M19 [get_ports hdmi_clk_p]
set_property IOSTANDARD TMDS_33 [get_ports hdmi_clk_p]

# HDMI Data
set_property PACKAGE_PIN L19 [get_ports {hdmi_d_p[0]}]
set_property PACKAGE_PIN G19 [get_ports {hdmi_d_p[1]}]
set_property PACKAGE_PIN F19 [get_ports {hdmi_d_p[2]}]

set_property IOSTANDARD TMDS_33 [get_ports {hdmi_d_p[*]}]


# ==========================================
# Clock Constraints
# ==========================================

# FCLK_CLK0: 50 MHz
# Clock constraint provided by PS / BD IP

# Pixel clock: approximately 49.0625 MHz
# Serial clock: approximately 245.3125 MHz
# Generated clock constraints provided by Clocking Wizard

set_property PHASESHIFT_MODE WAVEFORM \
    [get_cells -hierarchical -filter {
        REF_NAME == MMCME2_ADV
    }]


# ==========================================
# Frame Buffer CDC Constraints
# ==========================================

# REQ: sys_clk -> pixel_clk
# Ignore asynchronous path to first synchronizer stage

set_false_path \
    -from [get_clocks -of_objects \
        [get_pins u_system_top/u_clk_wiz_0/clk_in1]] \
    -to [get_pins -of_objects \
        [get_cells -hier -filter {
            NAME == "u_system_top/u_frame_buffer_ctrl/req_cdc_sync/sync_ff_reg[0]"
        }] -filter {
            REF_PIN_NAME == D
        }]


# ACK: pixel_clk -> sys_clk
# Ignore asynchronous path to first synchronizer stage

set_false_path \
    -from [get_clocks -of_objects \
        [get_pins u_system_top/u_clk_wiz_0/clk_out1]] \
    -to [get_pins -of_objects \
        [get_cells -hier -filter {
            NAME == "u_system_top/u_frame_buffer_ctrl/ack_cdc_sync/sync_ff_reg[0]"
        }] -filter {
            REF_PIN_NAME == D
        }]


# ==========================================
# Bundled-data CDC Constraints
# ==========================================

# Configuration data is held stable during REQ/ACK handshake

set_max_delay -datapath_only \
    -from [get_cells -hier -filter {
        NAME =~ *u_frame_buffer_ctrl/cfg_hold_reg*
    }] \
    -to [get_cells -hier -filter {
        NAME =~ *u_frame_buffer_ctrl/cfg_active_reg*
    }] \
    20.000


# ==========================================
# Pixel Reset Synchronizer CDC
# ==========================================

# Asynchronous assertion, synchronous deassertion

set pix_rst_cells [get_cells -hier -filter {
    NAME =~ u_system_top/pix_rst_sync_reg*
    && ASYNC_REG == TRUE
}]

set pix_rst_pre [get_pins \
    -of_objects $pix_rst_cells \
    -filter {
        REF_PIN_NAME == PRE
    }]

set_false_path \
    -from [get_clocks clk_fpga_0] \
    -to $pix_rst_pre