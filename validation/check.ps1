param([switch]$RequireDart)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $pin = '75150302d75ea8c3c8048495f9ed3d5352c6402d'
    $target = '.cache/epubcfi.mjs'
    if (!(Test-Path -LiteralPath $target)) {
        New-Item -ItemType Directory -Force -Path .cache | Out-Null
        Invoke-WebRequest -Uri "https://raw.githubusercontent.com/Anxcye/anx-reader/$pin/assets/foliate-js/src/epubcfi.js" -OutFile $target
    }
    python -c "import pathlib,hashlib,sys; sys.exit(hashlib.sha256(pathlib.Path('.cache/epubcfi.mjs').read_bytes().replace(b'\r\n',b'\n').strip()).hexdigest()!='b0a5cae24a0aa7ffb6257161cf95b80214d508b10908093b23dc2ffc12f155a6')"
    if ($LASTEXITCODE) { throw 'Unexpected upstream CFI source' }
    node validation/formats.mjs
    if ($LASTEXITCODE) { throw 'TXT/CFI failed' }
    python validation/pdf.py
    if ($LASTEXITCODE) { throw 'PDF failed' }
    node validation/transfer.mjs
    if ($LASTEXITCODE) { throw 'Transfer failed' }
    if (Get-Command dart -ErrorAction SilentlyContinue) {
        dart app/test/progress.dart
        if ($LASTEXITCODE) { throw 'Dart progress tests failed' }
    } elseif ($RequireDart) { throw 'Dart SDK required' }
    else { Write-Warning 'SKIP Dart progress tests: SDK unavailable' }
} finally { Pop-Location }
