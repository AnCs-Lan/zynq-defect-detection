# 在新目录重建 Vivado 工程。可用环境变量指定构建目录。
set hw [file normalize [file join [file dirname [info script]] ..]]
set out_dir [file normalize [file join $hw .. build vivado]]
if {[info exists ::env(DEFECT_HW_BUILD)]} {
    set out_dir [file normalize $::env(DEFECT_HW_BUILD)]
}
if {[file exists [file join $out_dir basic_func.xpr]]} {
    error "Project exists in $out_dir. Open it or select a new DEFECT_HW_BUILD directory."
}
create_project basic_func $out_dir -part xa7z020clg400-1I
set_property target_language Verilog [current_project]
# BD 内部的模块引用需要先找到 axi_frame_if。
add_files -norecurse [lsort [glob -directory [file join $hw rtl] *.sv */*.sv */*.v]]
add_files -fileset constrs_1 -norecurse [file join $hw constraints basic.xdc]
import_ip -files [file join $hw ip clk_wiz_0.xci]
source [file join $hw bd ps_system.tcl]
set bd [get_files ps_system.bd]
validate_bd_design -force
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top soc_top [get_filesets sources_1]
update_compile_order -fileset sources_1
puts "Created [file join $out_dir basic_func.xpr]"
