#!/usr/bin/env pwsh
<#
.SYNOPSIS
Automated tests for Phase 3 per-user data isolation.

.DESCRIPTION
Runs either a local fixed-owner smoke check or an authenticated two-user isolation check.
The default mode requires DisableAuth=true and does not verify authentication.

.PARAMETER ApiUrl
Base URL of the API. Defaults to http://localhost:3100.

.PARAMETER ExternalTenantId
The External ID tenant GUID.

.PARAMETER ApiClientId
The API application (client) ID.

.PARAMETER SpaClientId
The SPA (client) application ID.

.PARAMETER UseRealTokens
When set, runs only the authenticated checks. Requires DisableAuth=false and two different users.
#>

param(
    [string]$ApiUrl = "http://localhost:3100",
    [string]$ExternalTenantId = "926a8d02-2c45-4c39-b839-45119e587a4e",
    [string]$ApiClientId = "90d6932b-8575-42e2-8c06-de1e49788a25",
    [string]$SpaClientId = "b44a0d9e-76f9-4bb2-a98d-7def0c0afbfa",
    [switch]$UseRealTokens = $false
)

$ErrorActionPreference = "Continue"
$testsPassed = 0
$testsFailed = 0

function Write-TestHeader {
    param([string]$Title)
    Write-Host "`n================================" -ForegroundColor Cyan
    Write-Host $Title -ForegroundColor Cyan
    Write-Host "================================" -ForegroundColor Cyan
}

function Write-TestResult {
    param(
        [string]$Name,
        [bool]$Passed,
        [string]$Expected,
        [string]$Actual
    )
    if ($Passed) {
        Write-Host "OK $Name" -ForegroundColor Green
        $script:testsPassed++
    } else {
        Write-Host "FAIL $Name" -ForegroundColor Red
        Write-Host "   Expected: $Expected" -ForegroundColor Yellow
        Write-Host "   Actual:   $Actual" -ForegroundColor Yellow
        $script:testsFailed++
    }
}

function Invoke-Api {
    param(
        [string]$Method = "GET",
        [string]$Path,
        [string]$Token = $null,
        [object]$Body = $null
    )

    $url = "$ApiUrl$Path"
    $headers = @{ "Accept" = "application/json" }
    if ($Token) { $headers["Authorization"] = "Bearer $Token" }

    $invokeParams = @{
        Uri     = $url
        Method  = $Method
        Headers = $headers
        ErrorAction = "Stop"
    }

    if ($Body) {
        $invokeParams["Body"]        = ($Body | ConvertTo-Json -Compress)
        $invokeParams["ContentType"] = "application/json"
    }

    try {
        $response = Invoke-WebRequest @invokeParams
        return @{ StatusCode = [int]$response.StatusCode; Content = $response.Content }
    } catch [System.Net.WebException] {
        $statusCode = [int]$_.Exception.Response.StatusCode
        return @{ StatusCode = $statusCode; Content = $null }
    } catch {
        # .NET 6+ HttpClient throws HttpRequestException; read status from inner
        $statusCode = 0
        if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode }
        elseif ($_.Exception.Message -match '(\d{3})') { $statusCode = [int]$Matches[1] }
        return @{ StatusCode = $statusCode; Content = $null }
    }
}

Write-Host "Phase 3 Data Isolation Tests" -ForegroundColor Cyan
Write-Host "API URL: $ApiUrl`n"

function Test-FixedOwnerSmoke {
    Write-TestHeader "Local smoke only: authentication disabled, fixed test owner"

    # Create a project
    $createBody = @{ name = "Phase3 Test Project"; description = "Created by automated test"; brand = "TestBrand"; type = "Restaurant" }
    $result = Invoke-Api -Method POST -Path "/projects" -Body $createBody
    $passed = $result.StatusCode -eq 201
    Write-TestResult "POST /projects returns 201" $passed "201 Created" $result.StatusCode

    $createdProject = $null
    $createdId = $null
    if ($result.Content) {
        try {
            $createdProject = $result.Content | ConvertFrom-Json
            $createdId = $createdProject.id
        } catch { }
    }

    $passed = $null -ne $createdId -and $createdId -ne ""
    Write-TestResult "Created project has an id" $passed "non-empty id" ($createdId ?? "null")

    $storedOwnerId = $createdProject.ownerId ?? $createdProject.OwnerId
    $passed = $storedOwnerId -eq "local-test-user"
    Write-TestResult "Created project has ownerId = 'local-test-user'" $passed "local-test-user" ($storedOwnerId ?? "null/missing")

    if ($createdId) {
        # GET the created project
        $result = Invoke-Api -Method GET -Path "/projects/$createdId"
        $passed = $result.StatusCode -eq 200
        Write-TestResult "GET /projects/$createdId returns 200" $passed "200 OK" $result.StatusCode

        # GET /projects list contains the created project
        $result = Invoke-Api -Method GET -Path "/projects"
        $passed = $result.StatusCode -eq 200
        Write-TestResult "GET /projects returns 200" $passed "200 OK" $result.StatusCode

        $projectInList = $false
        if ($result.Content) {
            try {
                $projects = $result.Content | ConvertFrom-Json
                $projectInList = ($projects | Where-Object { $_.id -eq $createdId }).Count -gt 0
            } catch { }
        }
        Write-TestResult "GET /projects contains created project" $projectInList "project id found" "not found"

        # UPDATE the project
        $updateBody = @{ name = "Phase3 Test Project (Updated)"; description = "Updated by test"; brand = "UpdatedBrand"; type = "Bar" }
        $result = Invoke-Api -Method PUT -Path "/projects/$createdId" -Body $updateBody
        $passed = $result.StatusCode -eq 200
        Write-TestResult "PUT /projects/$createdId returns 200" $passed "200 OK" $result.StatusCode

        # DELETE the project
        $result = Invoke-Api -Method DELETE -Path "/projects/$createdId"
        $passed = $result.StatusCode -eq 204
        Write-TestResult "DELETE /projects/$createdId returns 204" $passed "204 No Content" $result.StatusCode

        # Confirm deletion
        $result = Invoke-Api -Method GET -Path "/projects/$createdId"
        $passed = $result.StatusCode -eq 404
        Write-TestResult "GET /projects/$createdId after delete returns 404" $passed "404 Not Found" $result.StatusCode
    }

    # Spoofed ownerId in POST body should be ignored (DisableAuth uses "local-test-user")
    $spoofBody = @{ name = "Spoofed Owner Project"; ownerId = "spoofed-attacker-id" }
    $result = Invoke-Api -Method POST -Path "/projects" -Body $spoofBody
    $passed = $result.StatusCode -eq 201
    Write-TestResult "POST /projects with spoofed ownerId returns 201" $passed "201 Created" $result.StatusCode

    $spoofedProject = $null
    $spoofedId = $null
    if ($result.Content) {
        try {
            $spoofedProject = $result.Content | ConvertFrom-Json
            $spoofedId = $spoofedProject.id
        } catch { }
    }

    $storedSpoofedOwner = $spoofedProject.ownerId ?? $spoofedProject.OwnerId
    $passed = $storedSpoofedOwner -eq "local-test-user" -and $storedSpoofedOwner -ne "spoofed-attacker-id"
    Write-TestResult "Spoofed ownerId ignored; stored as 'local-test-user'" $passed "local-test-user" ($storedSpoofedOwner ?? "null/missing")

    # Clean up the spoofed test project
    if ($spoofedId) {
        Invoke-Api -Method DELETE -Path "/projects/$spoofedId" | Out-Null
    }
}

# ============================================================================
# Run exactly one mode
# ============================================================================
if ($UseRealTokens) {
    Write-TestHeader "Real token isolation tests (two users)"
    $anonymous = Invoke-Api -Path "/projects"
    if ($anonymous.StatusCode -ne 401) {
        Write-Error "Authenticated isolation requires anonymous GET /projects to return 401; got $($anonymous.StatusCode)."
        exit 1
    }

    Write-Host "You need access tokens for TWO different test users." -ForegroundColor Yellow
    Write-Host "Attempting to acquire tokens via az CLI..." -ForegroundColor Yellow

    $tokenA = $null
    $tokenB = $null

    try {
        $authority = "https://restoplan.ciamlogin.com/$ExternalTenantId"
        Write-Host "  Tenant: $authority"

        # Try to get first token
        $tokenA = az account get-access-token `
            --resource "api://$ApiClientId" `
            --tenant $ExternalTenantId `
            --query accessToken -o tsv 2>$null

        if ($LASTEXITCODE -ne 0 -or -not $tokenA) {
            Write-Host "Could not acquire token A automatically. Paste token A manually:" -ForegroundColor Yellow
            $tokenA = Read-Host "Token A (User A)"
        }

        Write-Host "Token A acquired. Now provide a DIFFERENT user's token for User B." -ForegroundColor Yellow
        $tokenB = Read-Host "Token B (User B - paste a token for a different test user)"
    } catch {
        Write-Host "Error during token acquisition: $($_.Exception.Message)" -ForegroundColor Red
    }

    if ($tokenA -and $tokenB -and $tokenA -cne $tokenB) {
        # Create a project as User B
        $createBBody = @{ name = "User B's Private Project"; description = "Owned by User B" }
        $resultB = Invoke-Api -Method POST -Path "/projects" -Token $tokenB -Body $createBBody
        $passed = $resultB.StatusCode -eq 201
        Write-TestResult "User B: POST /projects returns 201" $passed "201 Created" $resultB.StatusCode

        $projectB = $null
        $projectBId = $null
        if ($resultB.Content) {
            try {
                $projectB = $resultB.Content | ConvertFrom-Json
                $projectBId = $projectB.id
                $ownerB = $projectB.ownerId ?? $projectB.OwnerId
            } catch { }
        }

        # Create a project as User A
        $createABody = @{ name = "User A's Private Project"; description = "Owned by User A" }
        $resultA = Invoke-Api -Method POST -Path "/projects" -Token $tokenA -Body $createABody
        $passed = $resultA.StatusCode -eq 201
        Write-TestResult "User A: POST /projects returns 201" $passed "201 Created" $resultA.StatusCode

        $projectA = $null
        $projectAId = $null
        if ($resultA.Content) {
            try {
                $projectA = $resultA.Content | ConvertFrom-Json
                $projectAId = $projectA.id
            } catch { }
        }
        $ownerA = $projectA.ownerId ?? $projectA.OwnerId
        $ownersAreDistinct = $ownerA -and $ownerB -and $ownerA -ne $ownerB -and
            $ownerA -ne "local-test-user" -and $ownerB -ne "local-test-user"
        Write-TestResult "Projects have two distinct authenticated owners" $ownersAreDistinct "distinct, non-fixed owners" "$ownerA / $ownerB"

        # Isolation: GET /projects as User A should NOT contain User B's project
        $listA = Invoke-Api -Method GET -Path "/projects" -Token $tokenA
        $passed = $listA.StatusCode -eq 200
        Write-TestResult "User A: GET /projects returns 200" $passed "200 OK" $listA.StatusCode

        $containsB = $false
        if ($listA.Content -and $projectBId) {
            try {
                $projectsA = $listA.Content | ConvertFrom-Json
                $containsB = ($projectsA | Where-Object { $_.id -eq $projectBId }).Count -gt 0
            } catch { }
        }
        Write-TestResult "User A's project list does NOT contain User B's project" (-not $containsB) "not present" $(if ($containsB) { "found (LEAK!)" } else { "not found" })

        # Cross-user GET: User B cannot see User A's project (404, not 403)
        if ($projectAId) {
            $crossGet = Invoke-Api -Method GET -Path "/projects/$projectAId" -Token $tokenB
            $passed = $crossGet.StatusCode -eq 404
            Write-TestResult "User B: GET /projects/<UserA's id> returns 404" $passed "404 Not Found" $crossGet.StatusCode

            # Cross-user PUT
            $crossPut = Invoke-Api -Method PUT -Path "/projects/$projectAId" -Token $tokenB -Body @{ name = "Hijacked" }
            $passed = $crossPut.StatusCode -eq 404
            Write-TestResult "User B: PUT /projects/<UserA's id> returns 404" $passed "404 Not Found" $crossPut.StatusCode

            # Verify User A's project is unchanged after User B's PUT attempt
            $verifyA = Invoke-Api -Method GET -Path "/projects/$projectAId" -Token $tokenA
            $intactName = $null
            if ($verifyA.Content) {
                try { $intactName = ($verifyA.Content | ConvertFrom-Json).name } catch { }
            }
            $passed = $intactName -eq "User A's Private Project"
            Write-TestResult "User A's project unchanged after cross-user PUT attempt" $passed "User A's Private Project" ($intactName ?? "null")

            # Cross-user DELETE
            $crossDelete = Invoke-Api -Method DELETE -Path "/projects/$projectAId" -Token $tokenB
            $passed = $crossDelete.StatusCode -eq 404
            Write-TestResult "User B: DELETE /projects/<UserA's id> returns 404" $passed "404 Not Found" $crossDelete.StatusCode

            # Verify User A's project still exists
            $verifyAfterDelete = Invoke-Api -Method GET -Path "/projects/$projectAId" -Token $tokenA
            $passed = $verifyAfterDelete.StatusCode -eq 200
            Write-TestResult "User A's project still exists after cross-user DELETE attempt" $passed "200 OK" $verifyAfterDelete.StatusCode
        }

        # Spoofed ownerId in POST body should be ignored (stored oid from token)
        if ($projectB -and $ownerB) {
            $spoofTokenA = @{ name = "Spoof Test"; ownerId = $ownerB }
            $spoofResult = Invoke-Api -Method POST -Path "/projects" -Token $tokenA -Body $spoofTokenA
            $passed = $spoofResult.StatusCode -eq 201
            Write-TestResult "User A: POST with spoofed ownerId returns 201" $passed "201 Created" $spoofResult.StatusCode

            $spoofCreated = $null
            if ($spoofResult.Content) {
                try { $spoofCreated = $spoofResult.Content | ConvertFrom-Json } catch { }
            }
            $storedOwner = $spoofCreated.ownerId ?? $spoofCreated.OwnerId
            $passed = $ownersAreDistinct -and $storedOwner -eq $ownerA
            Write-TestResult "Spoofed ownerId ignored; stored oid matches User A's token" $passed "User A oid (not User B oid)" ($storedOwner ?? "null")

            # Clean up spoof project
            $spoofCreatedId = $spoofCreated.id
            if ($spoofCreatedId) {
                Invoke-Api -Method DELETE -Path "/projects/$spoofCreatedId" -Token $tokenA | Out-Null
            }
        }

        # Clean up test projects
        if ($projectAId) { Invoke-Api -Method DELETE -Path "/projects/$projectAId" -Token $tokenA | Out-Null }
        if ($projectBId) { Invoke-Api -Method DELETE -Path "/projects/$projectBId" -Token $tokenB | Out-Null }

    } else {
        Write-TestResult "Acquire two different user tokens" $false "two distinct tokens" "missing or identical tokens"
    }
} else {
    Test-FixedOwnerSmoke
}

# ============================================================================
# Summary
# ============================================================================
Write-Host "`n================================" -ForegroundColor Cyan
Write-Host "Test Summary" -ForegroundColor Cyan
Write-Host "================================" -ForegroundColor Cyan
Write-Host "Passed: $testsPassed" -ForegroundColor Green
Write-Host "Failed: $testsFailed" -ForegroundColor $(if ($testsFailed -gt 0) { "Red" } else { "Green" })

if ($testsFailed -eq 0) {
    if ($UseRealTokens) {
        Write-Host "`nAuthenticated isolation tests passed for two distinct owners." -ForegroundColor Green
    } else {
        Write-Host "`nLocal fixed-owner smoke passed. Authentication was not tested." -ForegroundColor Green
    }
    exit 0
} else {
    Write-Host "`nSome tests failed. Review the results above." -ForegroundColor Yellow
    exit 1
}
