# Starts the SOAR lab after the PC or the VM was shut down.
#   .\start-lab.ps1            asks which part to start
#   .\start-lab.ps1 n8n        scenarios 1 and 2
#   .\start-lab.ps1 tracecat   scenario 3 (AI and approval)
#   .\start-lab.ps1 both       everything, too slow for a demo (an alert was lost in a test)
param([ValidateSet('n8n', 'tracecat', 'both')][string]$Mode)
$ip = '192.168.175.10'
$vmx = Join-Path $PSScriptRoot 'Soar.vmx'
$vmrun = "${env:ProgramFiles(x86)}\VMware\VMware Workstation\vmrun.exe"

if (-not $Mode) {
    Write-Host "What do you want to start?"
    Write-Host "  1  n8n       scenarios 1 and 2"
    Write-Host "  2  Tracecat  scenario 3, AI and approval"
    Write-Host "  3  both      only to look around: alerts can be lost"
    $Mode = switch (Read-Host "Type 1, 2 or 3") { '1' { 'n8n' } '2' { 'tracecat' } '3' { 'both' } default { Write-Host 'Nothing started.'; exit 2 } }
}

if ((& $vmrun -T ws list) -notcontains $vmx) {
    Write-Host "Starting the virtual machine..."
    & $vmrun -T ws start $vmx nogui
    if ($LASTEXITCODE) { Write-Host "VMware could not start the VM."; exit 1 }
}

Write-Host "Waiting for the virtual machine..."
$deadline = (Get-Date).AddMinutes(5)
while ($true) {
    $c = New-Object Net.Sockets.TcpClient
    try { if ($c.ConnectAsync($ip, 22).Wait(2000)) { break } } catch {} finally { $c.Close() }
    if ((Get-Date) -gt $deadline) { Write-Host "The VM does not answer on $ip."; exit 1 }
    Start-Sleep 2
}

# With the lab key no password is needed. Without it, ssh asks for the password of the user soar.
$key = Join-Path $HOME '.ssh\soar_lab'
$sshArgs = @('-o', 'ServerAliveInterval=15')
if (Test-Path $key) { $sshArgs += @('-i', $key) }
ssh @sshArgs "soar@$ip" "bash ~/soar-mini-project/scripts/start.sh $Mode"
if ($LASTEXITCODE) { Write-Host "Something did not start. Read the lines above."; exit 1 }
Write-Host "The lab is ready. It stays slow for the first minutes: run one test attack before a demo."
