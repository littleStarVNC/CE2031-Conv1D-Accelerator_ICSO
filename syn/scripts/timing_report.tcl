# timing_report.tcl - run with: quartus_sta -t timing_report.tcl <project>
# Writes the worst-slack numbers for every analysis type and the Fmax summary.
set proj [lindex $quartus(args) 0]
set rev  [lindex $quartus(args) 1]
project_open $proj -revision $rev
create_timing_netlist
read_sdc
update_timing_netlist
set out [file join [file dirname [info script]] .. reports]
file mkdir $out
catch {report_clock_fmax_summary -file [file join $out fmax_summary.rpt]}
foreach {kind opt} {setup -setup hold -hold recovery -recovery removal -removal} {
    catch {report_timing $opt -npaths 5 -detail full_path -file [file join $out timing_${kind}_top5.rpt]}
}
catch {report_clock_transfers -file [file join $out clock_transfers.rpt]}
catch {report_ucp -file [file join $out unconstrained_paths.rpt]}
delete_timing_netlist
project_close
