<#
.SYNOPSIS
    Entra ID and Azure RBAC administration helper.

.DESCRIPTION
    Actions:
      CreateGroup  - create a security group (idempotent)
      AddUser      - create a cloud user with a forced password change
      AddMember    - add an existing user to a group
      AssignRole   - assign an Azure RBAC role to a group at a scope
      Audit        - export role assignments and group membership to CSV

.PREREQUISITES
    Install-Module Microsoft.Graph -Scope CurrentUser
    Install-Module Az.Accounts, Az.Resources -Scope CurrentUser
    Caller needs Groups Administrator + User Administrator (Entra) and
    Owner or User Access Administrator on the target scope (Azure).

.EXAMPLE
    ./manage-entra-rbac.ps1 -Action CreateGroup -GroupName "grp-azops-admins"
    ./manage-entra-rbac.ps1 -Action AddUser -UserPrincipalName "jane@contoso.com" -DisplayName "Jane Doe"
    ./manage-entra-rbac.ps1 -Action AddMember -GroupName "grp-azops-admins" -UserPrincipalName "jane@contoso.com"
    ./manage-entra-rbac.ps1 -Action AssignRole -GroupName "grp-azops-admins" -RoleName "Virtual Machine Contributor" -Scope "/subscriptions/<id>/resourceGroups/rg-azops-dev"
    ./manage-entra-rbac.ps1 -Action Audit -Scope "/subscriptions/<id>"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('CreateGroup', 'AddUser', 'AddMember', 'AssignRole', 'Audit')]
    [string]$Action,

    [string]$GroupName,
    [string]$UserPrincipalName,
    [string]$DisplayName,
    [string]$RoleName = 'Reader',
    [string]$Scope,
    [string]$TenantId
)

$ErrorActionPreference = 'Stop'

function Connect-Services {
    $graphParams = @{ Scopes = @('Group.ReadWrite.All', 'User.ReadWrite.All', 'Directory.Read.All'); NoWelcome = $true }
    if ($TenantId) { $graphParams.TenantId = $TenantId }
    if (-not (Get-MgContext)) { Connect-MgGraph @graphParams | Out-Null }

    $azParams = @{}
    if ($TenantId) { $azParams.Tenant = $TenantId }
    if (-not (Get-AzContext)) { Connect-AzAccount @azParams | Out-Null }
}

function Get-GroupByName([string]$Name) {
    $g = Get-MgGroup -Filter "displayName eq '$Name'" -ErrorAction Stop
    if (-not $g) { throw "Group '$Name' not found." }
    return $g
}

function New-AdminGroup {
    if (-not $GroupName) { throw 'GroupName is required.' }
    $existing = Get-MgGroup -Filter "displayName eq '$GroupName'"
    if ($existing) {
        Write-Host "Group already exists. ObjectId: $($existing.Id)" -ForegroundColor Yellow
        return $existing
    }
    $group = New-MgGroup -DisplayName $GroupName `
        -MailEnabled:$false -SecurityEnabled:$true `
        -MailNickname ($GroupName -replace '[^a-zA-Z0-9]', '') `
        -Description 'Azure operations administrators (managed by manage-entra-rbac.ps1)'
    Write-Host "Created group '$GroupName'. ObjectId: $($group.Id)" -ForegroundColor Green
    return $group
}

function New-CloudUser {
    if (-not $UserPrincipalName -or -not $DisplayName) { throw 'UserPrincipalName and DisplayName are required.' }
    $tempPassword = -join ((33..126) | Get-Random -Count 24 | ForEach-Object { [char]$_ })
    $user = New-MgUser -DisplayName $DisplayName `
        -UserPrincipalName $UserPrincipalName `
        -MailNickname ($UserPrincipalName.Split('@')[0]) `
        -AccountEnabled `
        -PasswordProfile @{ ForceChangePasswordNextSignIn = $true; Password = $tempPassword }
    Write-Host "Created user $UserPrincipalName ($($user.Id))." -ForegroundColor Green
    Write-Warning "One-time temporary password (share securely, user must change it at first sign-in): $tempPassword"
    return $user
}

function Add-UserToGroup {
    if (-not $GroupName -or -not $UserPrincipalName) { throw 'GroupName and UserPrincipalName are required.' }
    $group = Get-GroupByName $GroupName
    $user = Get-MgUser -UserId $UserPrincipalName
    try {
        New-MgGroupMember -GroupId $group.Id -DirectoryObjectId $user.Id
        Write-Host "Added $UserPrincipalName to $GroupName." -ForegroundColor Green
    }
    catch {
        if ($_.Exception.Message -match 'already exist') {
            Write-Host "$UserPrincipalName is already a member of $GroupName." -ForegroundColor Yellow
        }
        else { throw }
    }
}

function Set-GroupRole {
    if (-not $GroupName -or -not $Scope) { throw 'GroupName and Scope are required.' }
    $group = Get-GroupByName $GroupName
    $existing = Get-AzRoleAssignment -ObjectId $group.Id -RoleDefinitionName $RoleName -Scope $Scope -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Host "Role '$RoleName' already assigned to '$GroupName' at $Scope." -ForegroundColor Yellow
        return
    }
    New-AzRoleAssignment -ObjectId $group.Id -RoleDefinitionName $RoleName -Scope $Scope | Out-Null
    Write-Host "Assigned '$RoleName' to '$GroupName' at $Scope." -ForegroundColor Green
}

function Export-AccessAudit {
    if (-not $Scope) { throw 'Scope is required for Audit.' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $rbacFile = "audit-rbac-$stamp.csv"
    $membersFile = "audit-group-members-$stamp.csv"

    Get-AzRoleAssignment -Scope $Scope |
        Select-Object DisplayName, SignInName, ObjectType, RoleDefinitionName, Scope |
        Export-Csv -Path $rbacFile -NoTypeInformation
    Write-Host "RBAC assignments written to $rbacFile" -ForegroundColor Green

    $rows = foreach ($g in Get-MgGroup -All -Filter "securityEnabled eq true" -Property Id, DisplayName) {
        foreach ($m in Get-MgGroupMember -GroupId $g.Id -All) {
            [pscustomobject]@{
                Group    = $g.DisplayName
                MemberId = $m.Id
                Type     = $m.AdditionalProperties['@odata.type']
            }
        }
    }
    $rows | Export-Csv -Path $membersFile -NoTypeInformation
    Write-Host "Group memberships written to $membersFile" -ForegroundColor Green
}

Connect-Services

switch ($Action) {
    'CreateGroup' { New-AdminGroup | Out-Null }
    'AddUser'     { New-CloudUser | Out-Null }
    'AddMember'   { Add-UserToGroup }
    'AssignRole'  { Set-GroupRole }
    'Audit'       { Export-AccessAudit }
}
