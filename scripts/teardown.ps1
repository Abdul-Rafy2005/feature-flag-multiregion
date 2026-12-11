# Destroys every stack in reverse order, then lists anything tagged with the project
# that still exists in either region.
#   ./scripts/teardown.ps1            (uses AWS profile "flags")
param([string] $AwsProfile = 'flags')

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Remove-Stack([string] $Dir, [string[]] $ExtraArgs = @()) {
    $path = Join-Path $root $Dir
    if (-not (Test-Path (Join-Path $path 'terraform.tfstate'))) { "skip $Dir (no state)"; return }
    "== destroy $Dir"
    # Terraform writes warnings to stderr; Windows PowerShell 5.1 turns those into errors under
    # 'Stop', so judge success by the exit code instead.
    $ErrorActionPreference = 'Continue'
    # init repairs a missing or copied provider cache before destroying.
    & terraform "-chdir=$path" init -input=false -no-color 2>&1 |
        Select-String 'successfully initialized|Error' | ForEach-Object { "   $_" }
    if ($LASTEXITCODE -ne 0) { throw "terraform init failed in $Dir" }
    & terraform "-chdir=$path" destroy -auto-approve -input=false -no-color @ExtraArgs 2>&1 |
        ForEach-Object { "$_" } | Where-Object { $_ -match 'Destroy complete|Error' } |
        ForEach-Object { "   $_" }
    if ($LASTEXITCODE -ne 0) { throw "terraform destroy failed in $Dir" }
}

Remove-Stack 'infra/loadtest'
Remove-Stack 'infra/route53'
Remove-Stack 'infra/envs/secondary'
# The replica must be removed with the primary table; keep the same variables used to apply.
# Passed as an environment variable: Windows PowerShell 5.1 strips the inner quotes from a
# -var argument like replica_regions=["us-west-2"].
$env:TF_VAR_replica_regions = '["us-west-2"]'
Remove-Stack 'infra/envs/primary'
Remove-Item Env:TF_VAR_replica_regions

"== leftovers tagged Project=feature-flag-multiregion"
foreach ($region in 'us-east-1', 'us-west-2') {
    $arns = aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=feature-flag-multiregion `
        --profile $AwsProfile --region $region --query 'ResourceTagMappingList[].ResourceARN' --output text
    if ($arns) { "   $region :"; $arns -split "\s+" | ForEach-Object { "     $_" } } else { "   $region : none" }
}
$zones = aws route53 list-hosted-zones --profile $AwsProfile --query "HostedZones[?Name=='flagsdemo-failover.com.'].Id" --output text
"   route53 zones: $(if ($zones) { $zones } else { 'none' })"
