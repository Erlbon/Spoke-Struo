# Builds the files of a release into .\release: the zip, and SHA256SUMS with its checksum. Needs the .NET 10 SDK,
# PowerShell 7, and Spoke-Quadrum in the folder beside this one.
# The zip holds the window and the background scripts. Roda's Spokes page unpacks it into <Roda folder>\Spokes\Struo, and Roda
# starts dispatcher\install.ps1 from there: keep both names.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$version = "$(@(([xml](Get-Content Directory.Build.props)).Project.PropertyGroup)[0].Version)".Trim()
$name = "Spoke-Struo-$version-win-x64"
if (Test-Path release) { Remove-Item release -Recurse -Force }
$dir = "$PSScriptRoot\release\$name"
dotnet publish src\Struo\Struo.csproj -c Release -r win-x64 --self-contained false -o $dir -p:DebugType=none
if ($LASTEXITCODE -ne 0) { throw 'Building Struo failed.' }
Remove-Item "$dir\*.pdb"
# The scripts that jobs need: not their tests, nor the one that was made for a measurement.
New-Item -ItemType Directory "$dir\dispatcher\adapters", "$dir\dispatcher\browsers" | Out-Null
Copy-Item dispatcher\*.ps1 "$dir\dispatcher" -Exclude statusline-dump.ps1
Copy-Item dispatcher\adapters\*.ps1 "$dir\dispatcher\adapters"
Copy-Item dispatcher\browsers\*.ps1 "$dir\dispatcher\browsers"
Copy-Item README.md, LICENSE, THIRD-PARTY-NOTICES.md $dir
Copy-Item ..\Spoke-Quadrum\src\Roda.TerminalCore\Upstream\THIRD-PARTY-NOTICES.txt "$dir\THIRD-PARTY-NOTICES-terminal.txt"
Compress-Archive $dir "release\$name.zip"
Remove-Item $dir -Recurse

# The form sha256sum writes: hash, two spaces, name, and a plain line feed.
$sums = Get-ChildItem release -File | ForEach-Object { "$((Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant())  $($_.Name)`n" }
[IO.File]::WriteAllText("$PSScriptRoot\release\SHA256SUMS", -join $sums)
Get-ChildItem release
