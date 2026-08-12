param([switch]$ParseOnly)

$ErrorActionPreference = "Stop"

if ($ParseOnly) {
    $parseFiles = @(
        $PSCommandPath,
        (Join-Path (Split-Path $PSScriptRoot -Parent) "vim\deploy.ps1")
    )
    foreach ($parseFile in $parseFiles) {
        $tokens = $null
        $parseErrors = $null
        [System.Management.Automation.Language.Parser]::ParseFile(
            $parseFile,
            [ref]$tokens,
            [ref]$parseErrors
        ) | Out-Null
        if ($parseErrors.Count -gt 0) {
            throw "PowerShell parse failed for ${parseFile}: $($parseErrors -join '; ')"
        }
    }

    Write-Host "PowerShell parse checks passed"
    exit 0
}

$script:RepoRoot = Split-Path $PSScriptRoot -Parent
$script:DeployScript = Join-Path $script:RepoRoot "vim\deploy.ps1"
$script:Failures = New-Object System.Collections.Generic.List[string]
$script:StableTemp = [System.IO.Path]::GetTempPath()
$script:OriginalTemp = $env:TEMP
$script:OriginalTmp = $env:TMP
$script:OriginalComSpec = $env:COMSPEC
$script:OriginalEditor = $env:EDITOR
$script:SuiteRoot = Join-Path $script:StableTemp ("dotfiles-vim-deploy-" + [guid]::NewGuid().ToString("N"))
$script:FixtureTool = Join-Path $script:SuiteRoot "fixture-tool.exe"

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

function Assert-Equal {
    param(
        $Expected,
        $Actual,
        [string]$Message
    )

    if ($Expected -ne $Actual) {
        throw "$Message (expected: '$Expected'; actual: '$Actual')"
    }
}

function Assert-Contains {
    param(
        [AllowEmptyString()]
        [string]$Text,
        [string]$Expected,
        [string]$Message
    )

    if ($Text.IndexOf($Expected, [System.StringComparison]::Ordinal) -lt 0) {
        throw "$Message (missing: '$Expected')"
    }
}

function Assert-NotContains {
    param(
        [AllowEmptyString()]
        [string]$Text,
        [string]$Unexpected,
        [string]$Message
    )

    if ($Text.IndexOf($Unexpected, [System.StringComparison]::Ordinal) -ge 0) {
        throw "$Message (unexpected: '$Unexpected')"
    }
}

function Assert-FileExists {
    param(
        [string]$Path,
        [string]$Message
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Message (missing file: '$Path')"
    }
}

function Assert-PathMissing {
    param(
        [string]$Path,
        [string]$Message
    )

    if (Test-Path -LiteralPath $Path) {
        throw "$Message (unexpected path: '$Path')"
    }
}

function Assert-BytesEqual {
    param(
        [byte[]]$Expected,
        [byte[]]$Actual,
        [string]$Message
    )

    $expectedBase64 = [System.Convert]::ToBase64String($Expected)
    $actualBase64 = [System.Convert]::ToBase64String($Actual)
    if ($expectedBase64 -ne $actualBase64) {
        throw "$Message (expected bytes: '$expectedBase64'; actual bytes: '$actualBase64')"
    }
}

function Assert-NoProviderTemps {
    param(
        $Fixture,
        [string]$Message
    )

    $providerDirectory = Split-Path $Fixture.Provider -Parent
    $temps = @(
        Get-ChildItem -LiteralPath $providerDirectory -Filter ".dotfiles-providers.*" -Force -ErrorAction SilentlyContinue
    )
    if ($temps.Count -ne 0) {
        throw "$Message (residue: '$($temps.FullName -join "', '")')"
    }
}

function ConvertTo-TestVimPath {
    param([string]$Path)

    return $Path.Replace('\', '/').Replace("'", "''")
}

function Compile-FixtureTool {
    $source = @'
using System;
using System.IO;
using System.Text;

public static class FixtureTool
{
    private static string Env(string name)
    {
        return Environment.GetEnvironmentVariable(name) ?? String.Empty;
    }

    private static int EnvInt(string name)
    {
        int value;
        return Int32.TryParse(Env(name), out value) ? value : 0;
    }

    private static bool SamePath(string first, string second)
    {
        if (String.IsNullOrEmpty(first) || String.IsNullOrEmpty(second))
        {
            return false;
        }

        return String.Equals(
            Path.GetFullPath(first),
            Path.GetFullPath(second),
            StringComparison.OrdinalIgnoreCase);
    }

    private static void Log(string tool, string executable, string[] args)
    {
        string log = Env("DOTFILES_WINDOWS_VIM_LOG");
        if (String.IsNullOrEmpty(log))
        {
            return;
        }

        string line = tool + "|" + Path.GetFullPath(executable) + "|" + String.Join(" ", args) + Environment.NewLine;
        File.AppendAllText(log, line, new UTF8Encoding(false));
    }

    private static void CopyTree(string source, string destination)
    {
        source = Path.GetFullPath(source.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        destination = Path.GetFullPath(destination.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        Directory.CreateDirectory(destination);

        foreach (string directory in Directory.GetDirectories(source, "*", SearchOption.AllDirectories))
        {
            string relative = directory.Substring(source.Length).TrimStart(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            Directory.CreateDirectory(Path.Combine(destination, relative));
        }

        foreach (string file in Directory.GetFiles(source, "*", SearchOption.AllDirectories))
        {
            string relative = file.Substring(source.Length).TrimStart(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            string target = Path.Combine(destination, relative);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.Copy(file, target, true);
        }
    }

    public static int Main(string[] args)
    {
        string executable = Environment.GetCommandLineArgs()[0];
        string tool = Path.GetFileNameWithoutExtension(executable).ToLowerInvariant();
        Log(tool, executable, args);

        if (tool == "powershell")
        {
            return EnvInt("DOTFILES_TEST_CORE_EXIT");
        }

        if (tool == "cmd")
        {
            return EnvInt("DOTFILES_TEST_CMD_EXIT");
        }

        if (tool == "uv")
        {
            if (args.Length > 0 && args[0] == "--version")
            {
                if (SamePath(executable, Env("DOTFILES_TEST_BROKEN_UV_PATH")))
                {
                    return EnvInt("DOTFILES_TEST_BROKEN_UV_EXIT") == 0 ? 23 : EnvInt("DOTFILES_TEST_BROKEN_UV_EXIT");
                }

                Console.WriteLine("uv 0.8.0");
                return 0;
            }

            if (args.Length > 1 && args[0] == "venv")
            {
                int failure = EnvInt("DOTFILES_TEST_UV_VENV_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                string scripts = Path.Combine(args[1], "Scripts");
                Directory.CreateDirectory(scripts);
                File.Copy(executable, Path.Combine(scripts, "python.exe"), true);
                return 0;
            }

            if (args.Length > 0 && args[0] == "pip")
            {
                return EnvInt("DOTFILES_TEST_UV_PIP_EXIT");
            }

            return 91;
        }

        if (tool == "python")
        {
            int failure = EnvInt("DOTFILES_TEST_PYTHON_EXIT");
            if (failure != 0)
            {
                return failure;
            }

            if (args.Length > 0 && args[0] == "-c")
            {
                Console.WriteLine(Env("DOTFILES_TEST_PYTHON_BASE"));
                return 0;
            }

            return 92;
        }

        if (tool == "node")
        {
            if (args.Length > 0 && args[0] == "--version")
            {
                int failure = EnvInt("DOTFILES_TEST_NODE_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                Console.WriteLine("v24.14.0");
                return 0;
            }

            if (args.Length == 2 &&
                SamePath(args[0], Env("DOTFILES_TEST_NODE_HOST_PATH")) &&
                args[1] == "--version")
            {
                int failure = EnvInt("DOTFILES_TEST_HOST_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                Console.WriteLine("5.3.0");
                return 0;
            }

            return 93;
        }

        if (tool == "npm")
        {
            if (args.Length > 0 && args[0] == "--version")
            {
                int failure = EnvInt("DOTFILES_TEST_NPM_PROBE_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                Console.WriteLine("11.4.2");
                return 0;
            }

            if (args.Length == 2 && args[0] == "root" && args[1] == "-g")
            {
                int failure = EnvInt("DOTFILES_TEST_NPM_ROOT_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                Console.WriteLine(Env("DOTFILES_TEST_NPM_ROOT"));
                return 0;
            }

            if (args.Length == 3 && args[0] == "install" && args[1] == "-g" && args[2] == "neovim")
            {
                int failure = EnvInt("DOTFILES_TEST_NPM_INSTALL_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                if (Env("DOTFILES_TEST_SKIP_HOST_CREATE") != "1")
                {
                    string host = Env("DOTFILES_TEST_NODE_HOST_PATH");
                    Directory.CreateDirectory(Path.GetDirectoryName(host));
                    File.WriteAllText(host, "// fixture neovim node-host JavaScript entrypoint\n", new UTF8Encoding(false));
                }

                return 0;
            }

            return 94;
        }

        if (tool == "nvim")
        {
            if (args.Length == 1 && args[0] == "--version")
            {
                int failure = EnvInt("DOTFILES_TEST_NVIM_PROBE_EXIT");
                if (failure != 0)
                {
                    return failure;
                }

                Console.WriteLine("NVIM v0.11.1");
                return 0;
            }

            return EnvInt("DOTFILES_TEST_NVIM_EXIT");
        }

        if (tool == "xcopy")
        {
            int failure = EnvInt("DOTFILES_TEST_XCOPY_EXIT");
            if (failure != 0)
            {
                return failure;
            }

            if (args.Length < 2)
            {
                return 96;
            }

            CopyTree(args[args.Length - 2], args[args.Length - 1]);
            return 0;
        }

        if (tool == "vim")
        {
            return 0;
        }

        if (tool == "scoop")
        {
            if (Env("DOTFILES_TEST_SCOOP_SUCCESS") == "1")
            {
                return 0;
            }

            return 97;
        }

        return 98;
    }
}
'@

    Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $script:FixtureTool -OutputType ConsoleApplication
}

function Copy-FixtureTool {
    param([string]$Destination)

    $parent = Split-Path $Destination -Parent
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $script:FixtureTool -Destination $Destination -Force
}

function New-VimDeployFixture {
    param(
        [string]$Name,
        [switch]$PathUv,
        [switch]$LocalUv,
        [switch]$PythonDll
    )

    $root = Join-Path $script:SuiteRoot ($Name + "-" + [guid]::NewGuid().ToString("N"))
    $fixtureHome = Join-Path $root "home"
    $bin = Join-Path $root "bin"
    $localAppData = Join-Path $root "local-app-data"
    $appData = Join-Path $root "app-data"
    $nodePrefix = Join-Path $root "npm-prefix"
    $npmRoot = Join-Path $nodePrefix "node_modules"
    $working = Join-Path $root "working"
    $temp = Join-Path $root "temp"
    $pythonBase = Join-Path $root "python-base"
    $log = Join-Path $root "deploy.log"
    $output = Join-Path $root "deploy.out"
    $localBin = Join-Path $fixtureHome ".local\bin"

    New-Item -ItemType Directory -Path @(
        $root,
        $fixtureHome,
        $bin,
        $localAppData,
        $appData,
        $nodePrefix,
        $working,
        $temp,
        $pythonBase,
        $localBin
    ) -Force | Out-Null
    New-Item -ItemType File -Path $log -Force | Out-Null

    foreach ($tool in @("powershell.exe", "vim.exe", "nvim.exe", "node.exe", "npm.exe", "xcopy.exe", "scoop.exe")) {
        Copy-FixtureTool -Destination (Join-Path $bin $tool)
    }

    $pathUvPath = Join-Path $bin "uv.exe"
    if ($PathUv) {
        Copy-FixtureTool -Destination $pathUvPath
    }

    $localUvPath = Join-Path $localBin "uv.exe"
    if ($LocalUv) {
        Copy-FixtureTool -Destination $localUvPath
    }

    if ($PythonDll) {
        New-Item -ItemType File -Path (Join-Path $pythonBase "python312.dll") -Force | Out-Null
    }

    return [pscustomobject]@{
        Root = $root
        Home = $fixtureHome
        Bin = $bin
        LocalBin = $localBin
        LocalAppData = $localAppData
        AppData = $appData
        NodePrefix = $nodePrefix
        NpmRoot = $npmRoot
        NodeHostJavaScript = Join-Path $npmRoot "neovim\bin\cli.js"
        Working = $working
        Temp = $temp
        PythonBase = $pythonBase
        Log = $log
        Output = $output
        PathUv = $pathUvPath
        LocalUv = $localUvPath
        Provider = Join-Path $fixtureHome ".vim\dotfiles-providers.vim"
        PythonHost = Join-Path $localAppData "dotfiles\nvim-python\Scripts\python.exe"
    }
}

function Install-ExistingNodeHostJavaScript {
    param($Fixture)

    $parent = Split-Path $Fixture.NodeHostJavaScript -Parent
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    [System.IO.File]::WriteAllText(
        $Fixture.NodeHostJavaScript,
        "// existing fixture neovim node-host JavaScript entrypoint`r`n",
        (New-Object System.Text.UTF8Encoding -ArgumentList $false)
    )
}

function Set-VimDeployFixtureEnvironment {
    param($Fixture)

    foreach ($name in @(
        "DOTFILES_TEST_BROKEN_UV_PATH",
        "DOTFILES_TEST_BROKEN_UV_EXIT",
        "DOTFILES_TEST_CMD_EXIT",
        "DOTFILES_TEST_CORE_EXIT",
        "DOTFILES_TEST_HOST_EXIT",
        "DOTFILES_TEST_NODE_EXIT",
        "DOTFILES_TEST_NPM_INSTALL_EXIT",
        "DOTFILES_TEST_NPM_PROBE_EXIT",
        "DOTFILES_TEST_NPM_ROOT_EXIT",
        "DOTFILES_TEST_NVIM_EXIT",
        "DOTFILES_TEST_NVIM_PROBE_EXIT",
        "DOTFILES_TEST_PYTHON_EXIT",
        "DOTFILES_TEST_SCOOP_SUCCESS",
        "DOTFILES_TEST_SKIP_HOST_CREATE",
        "DOTFILES_TEST_UV_PIP_EXIT",
        "DOTFILES_TEST_UV_VENV_EXIT",
        "DOTFILES_TEST_XCOPY_EXIT"
    )) {
        Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
    }

    Set-Variable -Name HOME -Value $Fixture.Home -Scope Global -Force
    $env:HOME = $Fixture.Home
    $env:USERPROFILE = $Fixture.Home
    $env:LOCALAPPDATA = $Fixture.LocalAppData
    $env:APPDATA = $Fixture.AppData
    $env:XDG_CONFIG_HOME = Join-Path $Fixture.Home ".config"
    $env:XDG_DATA_HOME = Join-Path $Fixture.Home ".local\share"
    $env:NPM_CONFIG_PREFIX = $Fixture.NodePrefix
    $env:TEMP = $Fixture.Temp
    $env:TMP = $Fixture.Temp
    $env:DOTFILES_WINDOWS_VIM_LOG = $Fixture.Log
    $env:DOTFILES_TEST_NODE_HOST_PATH = $Fixture.NodeHostJavaScript
    $env:DOTFILES_TEST_NPM_ROOT = $Fixture.NpmRoot
    $env:DOTFILES_TEST_PYTHON_BASE = $Fixture.PythonBase
    $env:COMSPEC = $script:OriginalComSpec
    $env:PATHEXT = ".COM;.EXE;.BAT;.CMD"
    $env:PATH = ($Fixture.Bin, $Fixture.LocalBin, $Fixture.NodePrefix, (Join-Path $env:SystemRoot "System32")) -join ";"
    Set-Location -LiteralPath $Fixture.Working
}

function Invoke-IsolatedVimDeploy {
    $records = New-Object System.Collections.Generic.List[string]
    $status = 0
    $caught = $null
    $global:LASTEXITCODE = 0

    function global:Invoke-WebRequest {
        [CmdletBinding()]
        param(
            [switch]$UseBasicParsing,
            [Parameter(Position = 0)]
            [string]$Uri,
            [string]$OutFile
        )

        Add-Content -LiteralPath $env:DOTFILES_WINDOWS_VIM_LOG -Value ("web|fixture|" + $Uri + "|" + $OutFile)
        if ([string]::IsNullOrWhiteSpace($OutFile)) {
            return "fixture plugin content"
        }

        [System.IO.File]::WriteAllText($OutFile, "fixture plugin content`r`n", (New-Object System.Text.UTF8Encoding -ArgumentList $false))
        return Get-Item -LiteralPath $OutFile
    }

    try {
        & $script:DeployScript -DotfilesSetupChild -EnvironmentTarget Process 2>&1 | ForEach-Object {
            [void]$records.Add($_.ToString())
        }
    } catch {
        $status = 1
        $caught = $_.Exception
        [void]$records.Add($_.ToString())
    } finally {
        Remove-Item -Path Function:\Invoke-WebRequest -Force -ErrorAction SilentlyContinue
    }

    return [pscustomobject]@{
        Status = $status
        Output = $records -join "`n"
        Exception = $caught
    }
}

function Get-FixtureLog {
    param($Fixture)

    return [System.IO.File]::ReadAllText($Fixture.Log)
}

function Get-ToolLogLines {
    param(
        $Fixture,
        [string]$Tool,
        [string]$Executable
    )

    $prefix = $Tool + "|" + $Executable + "|"
    return @(
        Get-Content -LiteralPath $Fixture.Log |
            Where-Object { $_.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) }
    )
}

function Assert-OnlyVersionProbe {
    param(
        $Fixture,
        [string]$Tool,
        [string]$Executable,
        [string]$Message
    )

    $lines = @(Get-ToolLogLines -Fixture $Fixture -Tool $Tool -Executable $Executable)
    Assert-Equal -Expected 1 -Actual $lines.Count -Message $Message
    Assert-True -Condition $lines[0].EndsWith("|--version", [System.StringComparison]::Ordinal) -Message $Message
}

function Remove-VimDeployFixture {
    param($Fixture)

    Set-Location -LiteralPath $script:SuiteRoot
    Remove-Item -LiteralPath $Fixture.Root -Recurse -Force -ErrorAction SilentlyContinue
}

function Run-Test {
    param(
        [string]$Name,
        [scriptblock]$Body
    )

    try {
        & $Body
        Write-Host "PASS: $Name"
    } catch {
        $message = $Name + ": " + $_.Exception.Message
        [void]$script:Failures.Add($message)
        Write-Host "FAIL: $message"
    }
}

New-Item -ItemType Directory -Path $script:SuiteRoot -Force | Out-Null

try {
    Compile-FixtureTool

    Run-Test "provider config uses a same-directory atomic commit" {
        $deploySource = [System.IO.File]::ReadAllText($script:DeployScript)

        Assert-NotContains -Text $deploySource -Unexpected '[System.IO.File]::WriteAllLines($providerConfig' -Message "provider config still writes directly to the destination"
        Assert-Contains -Text $deploySource -Expected '$providerDirectory = Split-Path $providerConfig -Parent' -Message "provider temp directory is not derived from the destination"
        Assert-Contains -Text $deploySource -Expected '$providerTemp = Join-Path $providerDirectory (".dotfiles-providers." + [guid]::NewGuid().ToString("N"))' -Message "provider temp name is not unique and same-directory"
        Assert-Contains -Text $deploySource -Expected '[System.IO.File]::WriteAllLines($providerTemp, $providerLines, $utf8NoBom)' -Message "provider content is not written to the UTF-8 temp file"
        Assert-Contains -Text $deploySource -Expected '$providerBackup = [System.Management.Automation.Language.NullString]::Value' -Message "provider replacement does not pass a true null backup path on PowerShell 5.1"
        Assert-Contains -Text $deploySource -Expected '[System.IO.File]::Replace($providerTemp, $providerConfig, $providerBackup)' -Message "existing provider config is not atomically replaced"
        Assert-Contains -Text $deploySource -Expected '[System.IO.File]::Move($providerTemp, $providerConfig)' -Message "new provider config is not atomically moved into place"
    }

    Run-Test "environment target defaults to User and rejects unsupported scopes" {
        $deployCommand = Get-Command $script:DeployScript
        $targetParameter = $deployCommand.Parameters["EnvironmentTarget"]
        $validateSet = $targetParameter.Attributes |
            Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } |
            Select-Object -First 1

        Assert-True -Condition ($null -ne $validateSet) -Message "EnvironmentTarget does not declare a ValidateSet"
        Assert-Equal -Expected "User,Process" -Actual ($validateSet.ValidValues -join ",") -Message "EnvironmentTarget accepts the wrong scopes"
        Assert-Contains -Text ([System.IO.File]::ReadAllText($script:DeployScript)) -Expected '[string]$EnvironmentTarget = "User"' -Message "EnvironmentTarget does not default to User"

        $caught = $null
        try {
            & $script:DeployScript -DotfilesSetupChild -EnvironmentTarget Machine
        } catch {
            $caught = $_
        }
        Assert-True -Condition ($null -ne $caught) -Message "unsupported EnvironmentTarget was accepted"
        Assert-Contains -Text $caught.ToString() -Expected "EnvironmentTarget" -Message "unsupported target failure did not identify EnvironmentTarget"
    }

    Run-Test "fresh isolated HOME deploys all proven providers" {
        $fixture = New-VimDeployFixture -Name "fresh" -PathUv -PythonDll
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:EDITOR = "emacs"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-NotContains -Text $log -Unexpected "powershell|$($fixture.Bin)\powershell.exe|" -Message "Vim invoked a sibling PowerShell deployer"
            Assert-Equal -Expected 0 -Actual $result.Status -Message "fresh deployment failed: $($result.Output)"
            Assert-Equal -Expected "nvim" -Actual $env:EDITOR -Message "fresh deployment did not force Neovim as the process editor"
            Assert-Contains -Text $log -Expected "uv|$($fixture.PathUv)|--version" -Message "uv was not proven"
            Assert-Contains -Text $log -Expected "uv|$($fixture.PathUv)|venv $($fixture.LocalAppData)\dotfiles\nvim-python" -Message "uv did not create the provider environment"
            Assert-Contains -Text $log -Expected "uv|$($fixture.PathUv)|pip install --python $($fixture.PythonHost) -r " -Message "requirements were not reconciled through proven uv"
            Assert-Contains -Text $log -Expected "node|$($fixture.Bin)\node.exe|--version" -Message "Node was not proven"
            Assert-Contains -Text $log -Expected "npm|$($fixture.Bin)\npm.exe|--version" -Message "npm was not proven"
            Assert-Contains -Text $log -Expected "npm|$($fixture.Bin)\npm.exe|root -g" -Message "global npm root was not queried"
            Assert-Contains -Text $log -Expected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "missing Node-host JavaScript was not installed"
            Assert-Contains -Text $log -Expected "node|$($fixture.Bin)\node.exe|$($fixture.NodeHostJavaScript) --version" -Message "Node-host JavaScript was not proven through the proven Node command"
            Assert-Contains -Text $log -Expected "nvim|$($fixture.Bin)\nvim.exe|--headless +PlugInstall +qall" -Message "Neovim plugins were not installed"

            Assert-FileExists -Path (Join-Path $fixture.Home "_vimrc") -Message "Vim config was not copied"
            Assert-PathMissing -Path (Join-Path $fixture.Home "_ideavimrc") -Message "fresh deployment installed retired IdeaVim config"
            Assert-FileExists -Path (Join-Path $fixture.LocalAppData "nvim\init.vim") -Message "Neovim config was not copied"
            Assert-FileExists -Path (Join-Path $fixture.Home ".vim\autoload\plug.vim") -Message "plugin manager was not downloaded into the fixture"
            Assert-FileExists -Path (Join-Path $fixture.Home ".vim\Usnippets\snippets.snippets") -Message "the real batch helper did not copy the fixture-owned Vim directory"
            Assert-FileExists -Path $fixture.Provider -Message "provider config was not generated"
            Assert-FileExists -Path $fixture.NodeHostJavaScript -Message "npm did not create the Node-host JavaScript entrypoint"

            $provider = Get-Content -LiteralPath $fixture.Provider -Raw
            Assert-Contains -Text $provider -Expected "let g:python3_host_prog = '$(ConvertTo-TestVimPath $fixture.PythonHost)'" -Message "provider omitted the proven Python path"
            Assert-Contains -Text $provider -Expected "let g:coc_node_path = '$(ConvertTo-TestVimPath (Join-Path $fixture.Bin 'node.exe'))'" -Message "provider omitted the proven Node path"
            Assert-Contains -Text $provider -Expected "let `$PATH = '$(ConvertTo-TestVimPath $fixture.Bin);' . `$PATH" -Message "provider did not prepend the proven Node directory with a Windows path separator"
            Assert-Contains -Text $provider -Expected "let g:node_host_prog = '$(ConvertTo-TestVimPath $fixture.NodeHostJavaScript)'" -Message "provider omitted the proven Node-host JavaScript path"
            Assert-Contains -Text $provider -Expected "let &pythonthreedll = '$(ConvertTo-TestVimPath (Join-Path $fixture.PythonBase 'python312.dll'))'" -Message "classic Vim DLL setting was not derived from the fixture Python base"
            Assert-Contains -Text $provider -Expected "let &pythonthreehome = '$(ConvertTo-TestVimPath $fixture.PythonBase)'" -Message "classic Vim home setting was not derived from the fixture Python base"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "deployment preserves a retired user-side IdeaVim config" {
        $fixture = New-VimDeployFixture -Name "retired-ideavim" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $ideaVimPath = Join-Path $fixture.Home "_ideavimrc"
            $expectedBytes = [System.Text.Encoding]::UTF8.GetBytes("user-owned IdeaVim remnant`r`n")
            [System.IO.File]::WriteAllBytes($ideaVimPath, $expectedBytes)

            $result = Invoke-IsolatedVimDeploy

            Assert-Equal -Expected 0 -Actual $result.Status -Message "deployment failed: $($result.Output)"
            Assert-BytesEqual -Expected $expectedBytes -Actual ([System.IO.File]::ReadAllBytes($ideaVimPath)) -Message "deployment changed the retired user-side IdeaVim config"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "failed Neovim resolution preserves the inherited editor" {
        $fixture = New-VimDeployFixture -Name "nvim-resolution-failure" -PathUv
        try {
            Remove-Item -LiteralPath (Join-Path $fixture.Bin "nvim.exe") -Force
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:EDITOR = "emacs"
            $env:DOTFILES_TEST_SCOOP_SUCCESS = "1"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-Contains -Text $log -Expected "scoop|$($fixture.Bin)\scoop.exe|install main/neovim" -Message "missing Neovim did not reach the fixture installation boundary"
            Assert-True -Condition ($result.Status -ne 0) -Message "deployment succeeded without resolving Neovim"
            Assert-Contains -Text $result.Output -Expected "Neovim installation completed, but nvim could not be resolved" -Message "failed Neovim resolution was not explicit"
            Assert-Equal -Expected "emacs" -Actual $env:EDITOR -Message "failed Neovim resolution changed the inherited editor"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "failed Neovim executable proof preserves the inherited editor" {
        $fixture = New-VimDeployFixture -Name "nvim-proof-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:EDITOR = "emacs"
            $env:DOTFILES_TEST_NVIM_PROBE_EXIT = "68"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-Contains -Text $log -Expected "nvim|$($fixture.Bin)\nvim.exe|--version" -Message "resolved Neovim was not proven before editor persistence"
            Assert-True -Condition ($result.Status -ne 0) -Message "deployment succeeded with an unusable Neovim command"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 68" -Message "Neovim proof failure did not report the checked native error"
            Assert-Equal -Expected "emacs" -Actual $env:EDITOR -Message "failed Neovim proof changed the inherited editor"
            Assert-NotContains -Text $log -Unexpected "powershell|$($fixture.Bin)\powershell.exe|" -Message "core deployment started after Neovim proof failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "repeat deployment reuses environments and reconciles mutable state" {
        $fixture = New-VimDeployFixture -Name "repeat" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $first = Invoke-IsolatedVimDeploy
            Assert-Equal -Expected 0 -Actual $first.Status -Message "repeat fixture setup deployment failed: $($first.Output)"
            [System.IO.File]::WriteAllText($fixture.Log, "", (New-Object System.Text.UTF8Encoding -ArgumentList $false))

            $second = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture
            Assert-Equal -Expected 0 -Actual $second.Status -Message "second deployment failed: $($second.Output)"
            $coreLines = @(Get-ToolLogLines -Fixture $fixture -Tool "powershell" -Executable (Join-Path $fixture.Bin "powershell.exe"))
            Assert-Equal -Expected 0 -Actual $coreLines.Count -Message "repeat Vim deployment invoked a sibling deployer"
            Assert-NotContains -Text $log -Unexpected "uv|$($fixture.PathUv)|venv " -Message "existing Python environment was recreated"
            Assert-NotContains -Text $log -Unexpected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "existing Node-host JavaScript was reinstalled"
            Assert-Contains -Text $log -Expected "npm|$($fixture.Bin)\npm.exe|root -g" -Message "global npm root was not reconciled on repeat"
            Assert-Contains -Text $log -Expected "node|$($fixture.Bin)\node.exe|$($fixture.NodeHostJavaScript) --version" -Message "Node-host JavaScript was not reproven on repeat"
            Assert-Contains -Text $log -Expected "uv|$($fixture.PathUv)|pip install --python $($fixture.PythonHost) -r " -Message "requirements were not reconciled on repeat"
            Assert-Contains -Text $log -Expected "nvim|$($fixture.Bin)\nvim.exe|--headless +PlugInstall +qall" -Message "plugins were not reconciled on repeat"

            $provider = Get-Content -LiteralPath $fixture.Provider -Raw
            Assert-NotContains -Text $provider -Unexpected "pythonthreedll" -Message "classic Vim DLL was emitted without a matching fixture DLL"
            Assert-NotContains -Text $provider -Unexpected "pythonthreehome" -Message "classic Vim home was emitted without a matching fixture DLL"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "broken PATH uv falls back to proven local uv" {
        $fixture = New-VimDeployFixture -Name "uv-fallback" -PathUv -LocalUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_BROKEN_UV_PATH = $fixture.PathUv
            $env:DOTFILES_TEST_BROKEN_UV_EXIT = "23"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-OnlyVersionProbe -Fixture $fixture -Tool "uv" -Executable $fixture.PathUv -Message "broken PATH uv was accepted or used after its failed proof"
            Assert-Equal -Expected 0 -Actual $result.Status -Message "local uv fallback deployment failed: $($result.Output)"
            Assert-Contains -Text $log -Expected "uv|$($fixture.LocalUv)|--version" -Message "local uv was not proven"
            Assert-Contains -Text $log -Expected "uv|$($fixture.LocalUv)|venv $($fixture.LocalAppData)\dotfiles\nvim-python" -Message "venv did not use proven local uv"
            Assert-Contains -Text $log -Expected "uv|$($fixture.LocalUv)|pip install --python $($fixture.PythonHost) -r " -Message "pip did not use proven local uv"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "missing uv stops without invoking a sibling deployer" {
        $fixture = New-VimDeployFixture -Name "uv-missing"
        try {
            New-Item -ItemType Directory -Path (Split-Path $fixture.Provider -Parent) -Force | Out-Null
            [System.IO.File]::WriteAllText($fixture.Provider, "existing provider`r`n")
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-True -Condition ($result.Status -ne 0) -Message "Vim deployment succeeded without uv"
            $expectedSetup = "Run: & `"$(Join-Path $script:RepoRoot 'setup.ps1')`" vim"
            Assert-Contains -Text $result.Output -Expected $expectedSetup -Message "missing-uv failure omitted the exact setup replacement"
            Assert-NotContains -Text $log -Unexpected "powershell|$($fixture.Bin)\powershell.exe|" -Message "Vim invoked a sibling uv deployer"
            Assert-NotContains -Text $log -Unexpected "nvim|$($fixture.Bin)\nvim.exe|--headless" -Message "plugin installation ran after uv proof failure"
            Assert-Equal -Expected "existing provider`r`n" -Actual ([System.IO.File]::ReadAllText($fixture.Provider)) -Message "provider changed after uv proof failure"
            Assert-PathMissing -Path (Join-Path $fixture.Home "_vimrc") -Message "config mutation continued after uv proof failure"
            Assert-PathMissing -Path (Join-Path $fixture.LocalAppData "nvim\init.vim") -Message "Neovim config mutation continued after uv proof failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    foreach ($probe in @("node", "npm")) {
        Run-Test "$probe probe failure stops before provider generation" {
            $fixture = New-VimDeployFixture -Name ($probe + "-probe-failure") -PathUv
            try {
                Set-VimDeployFixtureEnvironment -Fixture $fixture
                if ($probe -eq "node") {
                    $env:DOTFILES_TEST_NODE_EXIT = "51"
                    $expectedProbeExit = 51
                } else {
                    $env:DOTFILES_TEST_NPM_PROBE_EXIT = "52"
                    $expectedProbeExit = 52
                }
                $result = Invoke-IsolatedVimDeploy
                $log = Get-FixtureLog -Fixture $fixture

                Assert-Contains -Text $log -Expected "$probe|$($fixture.Bin)\$probe.exe|--version" -Message "$probe was not probed"
                Assert-True -Condition ($result.Status -ne 0) -Message "$probe probe failure was reported as success"
                Assert-Contains -Text $result.Output -Expected "Native command failed with exit code ${expectedProbeExit}:" -Message "$probe probe failure did not report its exact checked native error"
                Assert-PathMissing -Path $fixture.Provider -Message "provider was generated from an unproven runtime"
                Assert-PathMissing -Path (Join-Path $fixture.Home "_vimrc") -Message "configuration mutation started after $probe probe failure"
                Assert-NotContains -Text $log -Unexpected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "provider install ran after $probe probe failure"
            } finally {
                Remove-VimDeployFixture -Fixture $fixture
            }
        }
    }

    Run-Test "npm outside the proven Node directory is rejected" {
        $fixture = New-VimDeployFixture -Name "unrelated-npm" -PathUv
        try {
            $unrelatedBin = Join-Path $fixture.Root "unrelated-bin"
            New-Item -ItemType Directory -Path $unrelatedBin -Force | Out-Null
            Move-Item -LiteralPath (Join-Path $fixture.Bin "npm.exe") -Destination (Join-Path $unrelatedBin "npm.exe")
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:PATH = ($fixture.Bin, $unrelatedBin, $fixture.LocalBin, $fixture.NodePrefix, (Join-Path $env:SystemRoot "System32")) -join ";"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-True -Condition ($result.Status -ne 0) -Message "npm from an unrelated directory was paired with the proven Node command"
            Assert-Contains -Text $result.Output -Expected "npm could not be resolved alongside the proven Node command" -Message "unrelated npm rejection was not explicit"
            Assert-NotContains -Text $log -Unexpected "npm|$unrelatedBin\npm.exe|--version" -Message "unrelated npm was probed as part of the Node runtime"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated from unrelated Node and npm commands"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "npm root command failure stops before provider generation" {
        $fixture = New-VimDeployFixture -Name "npm-root-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_NPM_ROOT_EXIT = "53"
            $result = Invoke-IsolatedVimDeploy

            Assert-True -Condition ($result.Status -ne 0) -Message "npm root nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 53:" -Message "npm root failure did not report the checked native error"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated after npm root failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    foreach ($invalidRoot in @("", "relative\node_modules")) {
        Run-Test "invalid npm global root '$invalidRoot' is rejected" {
            $fixture = New-VimDeployFixture -Name "invalid-npm-root" -PathUv
            try {
                Set-VimDeployFixtureEnvironment -Fixture $fixture
                $env:DOTFILES_TEST_NPM_ROOT = $invalidRoot
                $result = Invoke-IsolatedVimDeploy
                $log = Get-FixtureLog -Fixture $fixture

                Assert-True -Condition ($result.Status -ne 0) -Message "invalid npm global root '$invalidRoot' was accepted"
                Assert-Contains -Text $result.Output -Expected "npm global root is not an absolute path" -Message "invalid npm root rejection was not explicit"
                Assert-NotContains -Text $log -Unexpected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "npm install ran for an invalid global root"
                Assert-PathMissing -Path $fixture.Provider -Message "provider was generated from an invalid npm root"
            } finally {
                Remove-VimDeployFixture -Fixture $fixture
            }
        }
    }

    Run-Test "npm success without Node-host JavaScript fails" {
        $fixture = New-VimDeployFixture -Name "missing-host" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_SKIP_HOST_CREATE = "1"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-True -Condition ($result.Status -ne 0) -Message "npm success without Node-host JavaScript was accepted"
            Assert-Contains -Text $log -Expected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "npm Node-host install was not attempted"
            Assert-Contains -Text $result.Output -Expected "Neovim Node-provider JavaScript was not found after npm installation: $($fixture.NodeHostJavaScript)" -Message "missing Node-host JavaScript failure was not explicit"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated without Node-host JavaScript"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "existing Node-host JavaScript probe failure stops deployment" {
        $fixture = New-VimDeployFixture -Name "host-probe-failure" -PathUv
        try {
            Install-ExistingNodeHostJavaScript -Fixture $fixture
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_HOST_EXIT = "55"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-Contains -Text $log -Expected "node|$($fixture.Bin)\node.exe|$($fixture.NodeHostJavaScript) --version" -Message "existing Node-host JavaScript was not probed through Node"
            Assert-True -Condition ($result.Status -ne 0) -Message "broken Node-host JavaScript was accepted"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 55" -Message "Node-host JavaScript probe failure did not report the checked native error"
            Assert-NotContains -Text $log -Unexpected "npm|$($fixture.Bin)\npm.exe|install -g neovim" -Message "existing Node-host JavaScript was silently replaced instead of rejected"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated with unproven Node-host JavaScript"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "provider commit failure preserves the existing file and cleans its temp" {
        $fixture = New-VimDeployFixture -Name "provider-commit-failure" -PathUv
        try {
            $providerDirectory = Split-Path $fixture.Provider -Parent
            New-Item -ItemType Directory -Path $providerDirectory -Force | Out-Null
            $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
            $sentinelBytes = $utf8NoBom.GetBytes('" existing valid provider' + "`r`n" + "let g:python3_host_prog = 'sentinel'`r`n")
            [System.IO.File]::WriteAllBytes($fixture.Provider, $sentinelBytes)
            Set-VimDeployFixtureEnvironment -Fixture $fixture

            $exclusiveHandle = [System.IO.File]::Open(
                $fixture.Provider,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::None
            )
            try {
                $result = Invoke-IsolatedVimDeploy
            } finally {
                $exclusiveHandle.Dispose()
            }
            $log = Get-FixtureLog -Fixture $fixture

            Assert-True -Condition ($result.Status -ne 0) -Message "provider commit against an exclusively held destination was reported as success"
            Assert-FileExists -Path (Join-Path $fixture.Home "_vimrc") -Message "deployment did not reach configuration copy before the provider commit failure"
            Assert-BytesEqual -Expected $sentinelBytes -Actual ([System.IO.File]::ReadAllBytes($fixture.Provider)) -Message "provider commit failure changed the existing provider bytes"
            Assert-NotContains -Text $log -Unexpected "nvim|$($fixture.Bin)\nvim.exe|--headless" -Message "plugin installation ran after provider commit failure"
            Assert-NoProviderTemps -Fixture $fixture -Message "provider commit failure left a temporary file"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "nvim plugin failure is checked" {
        $fixture = New-VimDeployFixture -Name "nvim-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_NVIM_EXIT = "63"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-Contains -Text $log -Expected "nvim|$($fixture.Bin)\nvim.exe|--headless +PlugInstall +qall" -Message "nvim plugin installation was not invoked"
            Assert-True -Condition ($result.Status -ne 0) -Message "nvim plugin-install nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 63" -Message "nvim failure did not report the checked native error"
            Assert-Contains -Text $result.Output -Expected "$($fixture.Bin)\nvim.exe" -Message "nvim failure omitted the proven command path"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "uv pip failure stops before configuration" {
        $fixture = New-VimDeployFixture -Name "uv-pip-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_UV_PIP_EXIT = "64"
            $result = Invoke-IsolatedVimDeploy

            Assert-True -Condition ($result.Status -ne 0) -Message "uv pip nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 64" -Message "uv pip failure did not report the checked native error"
            Assert-PathMissing -Path (Join-Path $fixture.Home "_vimrc") -Message "configuration mutation started after uv pip failure"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated after uv pip failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "npm install failure stops before provider generation" {
        $fixture = New-VimDeployFixture -Name "npm-install-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_NPM_INSTALL_EXIT = "65"
            $result = Invoke-IsolatedVimDeploy

            Assert-True -Condition ($result.Status -ne 0) -Message "npm install nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 65" -Message "npm install failure did not report the checked native error"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated after npm install failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "Python base query failure stops before configuration" {
        $fixture = New-VimDeployFixture -Name "python-query-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $env:DOTFILES_TEST_PYTHON_EXIT = "66"
            $result = Invoke-IsolatedVimDeploy

            Assert-True -Condition ($result.Status -ne 0) -Message "Python base query nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 66" -Message "Python base query failure did not report the checked native error"
            Assert-PathMissing -Path (Join-Path $fixture.Home "_vimrc") -Message "configuration mutation started after Python query failure"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated after Python query failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    Run-Test "batch helper failure stops before provider and plugins" {
        $fixture = New-VimDeployFixture -Name "batch-failure" -PathUv
        try {
            Set-VimDeployFixtureEnvironment -Fixture $fixture
            $fixtureCmd = Join-Path $fixture.Bin "cmd.exe"
            Copy-FixtureTool -Destination $fixtureCmd
            $env:COMSPEC = $fixtureCmd
            $env:DOTFILES_TEST_CMD_EXIT = "67"
            $result = Invoke-IsolatedVimDeploy
            $log = Get-FixtureLog -Fixture $fixture

            Assert-Contains -Text $log -Expected "cmd|$fixtureCmd|" -Message "batch helper did not reach the fixture command-process boundary"
            Assert-True -Condition ($result.Status -ne 0) -Message "batch helper nonzero was reported as success"
            Assert-Contains -Text $result.Output -Expected "Native command failed with exit code 67" -Message "batch helper failure did not report the checked native error"
            Assert-PathMissing -Path $fixture.Provider -Message "provider was generated after batch failure"
            Assert-NotContains -Text $log -Unexpected "nvim|$($fixture.Bin)\nvim.exe|--headless" -Message "plugin installation ran after batch failure"
        } finally {
            Remove-VimDeployFixture -Fixture $fixture
        }
    }

    if ($script:Failures.Count -gt 0) {
        throw ("Windows Vim deployment tests failed:`n" + ($script:Failures -join "`n"))
    }

    Write-Host "Windows Vim deployment tests passed"
} finally {
    $env:TEMP = $script:OriginalTemp
    $env:TMP = $script:OriginalTmp
    $env:COMSPEC = $script:OriginalComSpec
    $env:EDITOR = $script:OriginalEditor
    Set-Location -LiteralPath $script:StableTemp
    Remove-Item -LiteralPath $script:SuiteRoot -Recurse -Force -ErrorAction SilentlyContinue
}
