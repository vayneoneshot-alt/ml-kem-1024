# Goi cac script tu PowerShell (huong dan menu va synpdk: scripts/HUONG_DAN.md), vi du:
#   .\scripts\run.ps1 gen                        # sinh hang so, rom microcode, bo vector, vet (Python, Windows)
#   .\scripts\run.ps1 model smoke basic          # chay mo hinh Python tren bo vector
#   .\scripts\run.ps1 lint                       # lint moi khoi (Verilator)
#   .\scripts\run.ps1 block poly_mem --neg       # mo phong khoi (WSL), them --icarus / --sv2v / --wave
#   .\scripts\run.ps1 core                       # testbench ca core (mlkem_top), nhan +plusarg
#   .\scripts\run.ps1 wave clear_eng +wave_to=2000 +wave_stop   # mo phong roi mo GTKWave
#   .\scripts\run.ps1 syn mlkem_top --flat       # tong hop Yosys (--flat / --mem / --netlist)
#   .\scripts\run.ps1 synhier mlkem_top 10 40  # dinh vi duong dai nhat (giu phan cap)
#   .\scripts\run.ps1 mut                        # mutation test;  cov: coverage
param(
    [Parameter(Mandatory = $true)][ValidateSet('gen', 'model', 'lint', 'block', 'core', 'syn', 'wave', 'mut', 'cov', 'menu', 'synpdk', 'synpdkref', 'synhier')][string]$Cmd,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest
)
$root = Split-Path -Parent $PSScriptRoot
$env:PYTHONUTF8 = '1'
if ($Cmd -eq 'gen') {
    foreach ($s in @('scripts/gen_consts.py', 'model/asm.py', 'scripts/gen_vectors.py', 'model/trace.py', 'scripts/gen_alu_trace.py')) {
        python (Join-Path $root $s)
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    exit 0
}
if ($Cmd -eq 'model') {
    python (Join-Path $root 'model/check_model.py') @Rest
    exit $LASTEXITCODE
}
wsl.exe -d Ubuntu-22.04 --cd $root -- bash "scripts/run_$Cmd.sh" @Rest
exit $LASTEXITCODE
