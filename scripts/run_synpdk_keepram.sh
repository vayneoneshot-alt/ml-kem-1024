#!/usr/bin/env bash
# run_synpdk_keepram.sh: tong hop core minh THEO CACH CUA run_synpdkref.sh / run_synpdkab.sh: giu module RAM
# (mk_ram_1r1w) rieng, phan con lai lam phang, roi STA. Dung de so Fmax cung phuong phap voi hai cong trinh kia
# (anchor_ref.md muc 16). Can ban sv2v tu run_synpdk.sh. Ket qua: build/mlkem_top/syn_keepram/.
source "$(dirname "$0")/env.sh"
[ -f build/mlkem_top/syn_pdk/mlkem_top.v ] || die "chay scripts/run_synpdk.sh mlkem_top 10 truoc (can ban sv2v)"
LIB="${LIBERTY:-$HOME/pdk/freepdk45/NangateOpenCellLibrary_typical.lib}"
src=build/mlkem_top/syn_pdk/mlkem_top.v
out=build/mlkem_top/syn_keepram; rm -rf $out; mkdir -p $out
printf 'set_driving_cell BUF_X1\nset_load 10.0\n' > $out/abc.constr
map="dfflibmap -liberty $LIB; abc -liberty $LIB -constr $out/abc.constr -D 10000"
yosys -q -l $out/yosys.log -p "read_liberty -lib $LIB; read_verilog $src; synth -top mk_mlkem_top; setattr -mod -set keep_hierarchy 1 *mk_ram_1r1w*; flatten; $map; setundef -zero; hilomap -hicell LOGIC1_X1 Z -locell LOGIC0_X1 Z; splitnets; insbuf -buf BUF_X1 A Z; opt_clean -purge; tee -o $out/area.txt stat -liberty $LIB; write_verilog -noattr -noexpr -nohex -nodec $out/netlist.v"
cat > $out/sta.tcl <<EOT
read_liberty $LIB
read_verilog $out/netlist.v
link_design mk_mlkem_top
create_clock -name clk -period 10 [get_ports clk]
set_input_delay 0 -clock clk [all_inputs]
set_output_delay 0 -clock clk [all_outputs]
report_checks -path_delay max -digits 3
EOT
sta -no_splash -exit $out/sta.tcl > $out/timing.txt 2>&1
s=$(awk '/slack \((MET|VIOLATED)\)/{print $1; exit}' $out/timing.txt)
echo "slack=$s  chu ky nho nhat=$(awk -v s=$s 'BEGIN{printf "%.3f", 10-s}') ns"
grep -E "Startpoint|Endpoint|data arrival" $out/timing.txt | head -3
