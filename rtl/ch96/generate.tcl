# Only the generated shell changes. A 512 x 342 frame fits in 1 MiB even
# at four bytes per pixel. Leave the base of the HDMI scaler unchanged.
proc contents {path} {
    set f [open $path r]
    set data [read $f]
    close $f
    return $data
}
file mkdir generated_ch96
set shell [contents template/sys/sys_top.v]
if {[string first {.RAMBASE(32'h1E800000)} $shell] < 0 ||
    [regsub -all {\.RAMSIZE\(32'h00200000\)} $shell {.RAMSIZE(32'h00100000)} shell] != 1} {
    error "Check the template scaler allocation against the SE/30 DDR map"
}
set out [open generated_ch96/sys_top.v w]
puts -nonewline $out $shell
close $out
set out [open generated_ch96/sys.qip w]
foreach line [split [contents template/sys/sys.qip] "\n"] {
    # The template's PLL list includes the SE/30 project PLL.
    if {[string first "pll_q " $line] >= 0} {
        puts $out "set_global_assignment -name QIP_FILE template/sys/pll_q17.qip"
    } elseif {[string first "sys_top.v" $line] >= 0} {
        puts $out $line
    } else {
        puts $out [string map [list {$::quartus(qip_path)} template/sys] $line]
    }
}
close $out
