# 在新目录内重建工程、生成位流并导出带位流的 XSA。
source [file join [file dirname [info script]] create_project.tcl]
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
set bit [file join [get_property DIRECTORY [get_runs impl_1]] soc_top.bit]
if {![file isfile $bit]} {
    error "Implementation failed: [get_property STATUS [get_runs impl_1]]"
}
open_run impl_1
report_timing_summary -file [file join $out_dir timing.rpt]
report_utilization -file [file join $out_dir utilization.rpt]
write_hw_platform -fixed -include_bit -file [file join $out_dir soc_top.xsa]
puts "Bitstream: $bit"
