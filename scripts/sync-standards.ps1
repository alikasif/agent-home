# Copies the shared coding standards into agent-foundry. Edit them here, re-run, then commit there.
param([string]$Target = (Join-Path $PSScriptRoot '..\..\agent-foundry'))
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot '..'
$Target = Resolve-Path $Target
$files = '.claude/rules/coding.md', 'docs/coding-workflow.md', 'docs/coding-standards.md', 'rules/project-structure.md'
foreach ($file in $files) {
    $dest = Join-Path $Target $file
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Copy-Item (Join-Path $source $file) $dest -Force
}
Write-Host "Synced $($files.Count) files to $Target"
