# Veloq private development service, Windows. No installs, admin rights or account needed.
[CmdletBinding()]
param(
    [ValidateRange(1,65535)][int]$Port = 8765,
    [string]$Database,
    [string]$HttpsHost,
    [switch]$Check
)
$ErrorActionPreference = 'Stop'
$candidates = @()
foreach ($name in @('py.exe', 'python3.exe', 'python.exe')) {
    $exe = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exe -and $exe.Source -notlike '*\Microsoft\WindowsApps\*') {
        $candidates += [pscustomobject]@{ Path = $exe.Source; Args = @(if ($name -eq 'py.exe') { '-3' }) }
    }
}
foreach ($pattern in @(
    "$env:LOCALAPPDATA\Programs\Python\Python*\python.exe",
    "$env:ProgramFiles\Python*\python.exe",
    "$env:ProgramFiles\Blender Foundation\Blender*\*\python\bin\python.exe"
)) {
    foreach ($exe in (Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue | Sort-Object FullName -Descending)) {
        $candidates += [pscustomobject]@{ Path = $exe.FullName; Args = @() }
    }
}
foreach ($candidate in $candidates) {
    $prefix = $candidate.Args
    & $candidate.Path @prefix -c 'import sys,sqlite3,hashlib; sys.exit(0 if sys.version_info >= (3,11) and hasattr(hashlib,''scrypt'') else 2)'
    if ($LASTEXITCODE -ne 0) { continue }
    if ($Check) {
        & $candidate.Path @prefix -m unittest discover -s $PSScriptRoot -v
    } else {
        $params = @((Join-Path $PSScriptRoot 'veloq_server.py'),'--port',"$Port")
        if ($Database) { $params += @('--db',$Database) }
        if ($HttpsHost) { $params += @('--https-host',$HttpsHost) }
        & $candidate.Path @prefix @params
    }
    exit $LASTEXITCODE
}
throw 'Veloq needs Python 3.11+ with sqlite3 and scrypt. Install Python or run the service with an existing compatible interpreter.'

