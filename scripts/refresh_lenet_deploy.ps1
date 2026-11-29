# refresh_lenet_deploy.ps1 - copy fresh bit/hwh into the LeNet deploy folder
# and mirror the whole folder into the session project directory.
$ErrorActionPreference = 'Stop'
$prj = 'D:\fpga_projects\ai_nn_lenet\lenet_axi'
$dep = 'D:\fpga_projects\ai_nn_lenet\pynq_deploy'
$bit = Join-Path $prj 'lenet_axi.runs\impl_1\design_1_wrapper.bit'
$hwh = Join-Path $prj 'lenet_axi.gen\sources_1\bd\design_1\hw_handoff\design_1.hwh'
if (-not (Test-Path -LiteralPath $bit)) { throw "bit not found: $bit" }
Copy-Item -LiteralPath $bit -Destination (Join-Path $dep 'lenet_accel.bit') -Force
Copy-Item -LiteralPath $hwh -Destination (Join-Path $dep 'lenet_accel.hwh') -Force
$mirror = 'C:\Users\yun\Doubao\chats\2026-09-16\new-chat\pynq_deploy_lenet'
if (-not (Test-Path -LiteralPath $mirror)) { New-Item -ItemType Directory -Path $mirror | Out-Null }
Copy-Item -LiteralPath (Join-Path $dep 'lenet_accel.bit') -Destination $mirror -Force
Copy-Item -LiteralPath (Join-Path $dep 'lenet_accel.hwh') -Destination $mirror -Force
Copy-Item -LiteralPath (Join-Path $dep 'lenet_axi.py') -Destination $mirror -Force
Copy-Item -LiteralPath (Join-Path $dep 'run_lenet_selftest.py') -Destination $mirror -Force
Copy-Item -LiteralPath (Join-Path $dep 'board_golden.json') -Destination $mirror -Force
if (Test-Path -LiteralPath (Join-Path $dep 'README.md')) {
    Copy-Item -LiteralPath (Join-Path $dep 'README.md') -Destination $mirror -Force
}
$h = (Get-FileHash -LiteralPath (Join-Path $dep 'lenet_accel.bit') -Algorithm SHA256).Hash
Write-Output "lenet_accel.bit SHA256 $h"
Write-Output 'deploy refreshed'
