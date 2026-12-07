# "Start-MicrophoneTranscription.ps1"
<#
.SYNOPSIS
    Runs a continuous microphone transcription session with periodic background publish and
    summary checkpoints.

.DESCRIPTION
    This is the script-level parameter block. It exists solely so that parameters can be passed on
    the command line when this file is executed directly (for example:
    ./Start-MicrophoneTranscription.ps1 -PublishIntervalMinutes 1). Every parameter here mirrors a
    parameter of Start-TranscriptionSession, defined further down in this file, and is forwarded to
    that function unchanged via splatting in the auto-start block at the bottom of this file. When
    this file is dot-sourced instead of executed directly, these script parameters are not bound and
    Start-TranscriptionSession is not called automatically.

.PARAMETER ModelPath
    Path to the whisper.cpp ggml model file used for transcription.

.PARAMETER OutputDirectory
    Directory where timestamped transcription files are created. Created
    automatically if it does not already exist.

.PARAMETER RecordingName
    An optional, human-entered name for the recording (for example, a talk or meeting title). It is
    sanitised — lowercased, with spaces and all punctuation replaced with hyphens — and used as a
    prefix placed in front of the existing "transcription-<timestamp>.txt" file name, for example
    "weekly-sync-transcription-20261207-090000.txt". When omitted or blank, the file name is left
    unchanged and contains only the timestamp, as before.

.PARAMETER PublishIntervalMinutes
    Number of minutes between background checkpoint jobs that publish, cleanse, and summarise the
    transcription file currently being written by whisper-stream.

.PARAMETER StepMilliseconds
    Audio step size, in milliseconds, passed to whisper-stream.

.PARAMETER LengthMilliseconds
    Audio length, in milliseconds, passed to whisper-stream.

.PARAMETER CaptureDeviceId
    Capture device ID passed to whisper-stream. A value of -1 selects the default device.

.PARAMETER Language
    Spoken language code passed to whisper-stream.

.PARAMETER RestartDelaySeconds
    Number of seconds to wait before starting a new session after whisper-stream exits unexpectedly on
    its own.

.PARAMETER CommitMessage
    Commit message used when publishing new transcription files to git.

.PARAMETER SummaryRepositoryPath
    The path to the Git repository used by the background recording summary workflow. Defaults to the
    current directory.

.PARAMETER SummaryModel
    The Claude model used by the background recording summary workflow. Defaults to "sonnet".

.PARAMETER SummaryCommitMessage
    Commit message used when the background recording summary workflow publishes its generated files.

.EXAMPLE
    # Start transcription with defaults. Press Ctrl+C when a talk ends.
    ./Start-MicrophoneTranscription.ps1

.EXAMPLE
    # Start transcription with a 1-minute publish checkpoint interval
    ./Start-MicrophoneTranscription.ps1 -PublishIntervalMinutes 1

.EXAMPLE
    # Start transcription with a human-readable recording name used as a file name prefix.
    # "My Talk: Part Two!" becomes the prefix "my-talk-part-two", producing a file such as
    # "my-talk-part-two-transcription-20261207-090000.txt".
    ./Start-MicrophoneTranscription.ps1 -RecordingName "My Talk: Part Two!"
#>
param(
    [Parameter(Mandatory = $false)]
    [ValidateScript({ Test-Path $_ })]
    [string]
    $ModelPath = "$HOME/code/huggingface/ggerganov/whisper.cpp/ggml-base.en.bin",

    [Parameter(Mandatory = $false)]
    [ValidateScript({ Test-Path (Split-Path -Path $_ -Parent) -PathType Container })]
    [string]
    $OutputDirectory = "./transcriptions",

    [Parameter(Mandatory = $false)]
    [AllowEmptyString()]
    [string]
    $RecordingName = "",

    [Parameter(Mandatory = $false)]
    [ValidateRange(1, [int]::MaxValue)]
    [int]
    $PublishIntervalMinutes = 5,

    [Parameter(Mandatory = $false)]
    [ValidateRange(0, [int]::MaxValue)]
    [int]
    $StepMilliseconds = 3000,

    [Parameter(Mandatory = $false)]
    [ValidateRange(1, [int]::MaxValue)]
    [int]
    $LengthMilliseconds = 10000,

    [Parameter(Mandatory = $false)]
    [int]
    $CaptureDeviceId = -1,

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]
    $Language = "en",

    [Parameter(Mandatory = $false)]
    [ValidateRange(0, [int]::MaxValue)]
    [int]
    $RestartDelaySeconds = 2,

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]
    $CommitMessage = "Add transcription recordings",

    [Parameter(Mandatory = $false)]
    [ValidateScript({ Test-Path $_ })]
    [string]
    $SummaryRepositoryPath = ".",

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]
    $SummaryModel = "sonnet",

    [Parameter(Mandatory = $false)]
    [ValidateNotNullOrEmpty()]
    [string]
    $SummaryCommitMessage = "Add recording summary"
)

<#
.SYNOPSIS
    Tests whether whisper-stream is available in the current session.

.DESCRIPTION
    Checks whether the whisper-stream executable can be resolved from PATH
    and returns a boolean indicating availability.

.EXAMPLE
    # Confirm whisper-stream is installed before starting a session
    Test-WhisperStreamAvailability
#>
function Test-WhisperStreamAvailability {
    $commandInfo = Get-Command -Name "whisper-stream" -ErrorAction SilentlyContinue
    return ($null -ne $commandInfo)
}

<#
.SYNOPSIS
    Sanitises a free-form string into a lowercase, hyphen-delimited file name prefix.

.DESCRIPTION
    Lowercases the input, replaces every run of whitespace with a single hyphen, replaces every
    remaining punctuation or symbol character with a hyphen, then collapses any resulting run of
    consecutive hyphens into a single hyphen and trims leading and trailing hyphens. Letters, digits,
    and hyphens are the only characters preserved in the result. An empty or whitespace-only input
    returns an empty string, allowing callers to treat the result as "no prefix".

.PARAMETER InputString
    The free-form string to sanitise, such as a human-entered recording name. May be empty.

.EXAMPLE
    # Returns "my-talk-part-two"
    ConvertTo-SanitizedFileNamePrefix -InputString "My Talk: Part Two!"

.EXAMPLE
    # Returns "weekly-sync-2026-12-07"
    ConvertTo-SanitizedFileNamePrefix -InputString "Weekly Sync (2026/12/07)"
#>
function ConvertTo-SanitizedFileNamePrefix {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]
        $InputString
    )

    if ( [string]::IsNullOrWhiteSpace($InputString)) {
        return ""
    }

    # Lowercase everything first.
    $lowercasedValue = $InputString.ToLowerInvariant()

    # Replace spaces (and any other whitespace) with hyphens.
    $spacesReplacedValue = [regex]::Replace($lowercasedValue, '\s+', '-')

    # Replace all remaining punctuation and symbol characters with hyphens, keeping only letters,
    # digits, and hyphens.
    $punctuationReplacedValue = [regex]::Replace($spacesReplacedValue, '[^a-z0-9-]', '-')

    # Collapse consecutive hyphens produced by the substitutions above into a single hyphen, and trim
    # any leading or trailing hyphens so the result is a clean file name prefix.
    $collapsedValue = [regex]::Replace($punctuationReplacedValue, '-+', '-')
    $trimmedValue = $collapsedValue.Trim('-')

    return $trimmedValue
}

<#
.SYNOPSIS
    Builds a timestamped transcription output file path within a target directory.

.DESCRIPTION
    Ensures the given output directory exists, creating it if necessary, then generates a path for a
    new transcription text file using the current date and time. When a non-empty RecordingName is
    supplied, it is sanitised via ConvertTo-SanitizedFileNamePrefix and placed as a prefix in front of
    the existing "transcription-<timestamp>.txt" file name, separated by a hyphen. When RecordingName
    is omitted or sanitises to an empty string, the file name is unchanged from before.

.PARAMETER OutputDirectory
    Directory where the transcription file will be created. Created automatically
    if it does not already exist.

.PARAMETER RecordingName
    An optional, human-entered name for the recording. Sanitised — lowercased, with spaces and all
    punctuation replaced with hyphens — and used as a prefix in front of the generated file name. When
    omitted or blank, no prefix is added.

.EXAMPLE
    # Get a new timestamped file path in the default transcriptions folder
    New-TranscriptionFilePath -OutputDirectory "./transcriptions"

.EXAMPLE
    # Get a new timestamped file path with a sanitised recording name prefix, for example
    # "./transcriptions/weekly-sync-transcription-20261207-090000.txt"
    New-TranscriptionFilePath -OutputDirectory "./transcriptions" -RecordingName "Weekly Sync"
#>
function New-TranscriptionFilePath {
    param(
        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path (Split-Path -Path $_ -Parent) -PathType Container })]
        [string]
        $OutputDirectory = "./transcriptions",

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]
        $RecordingName = ""
    )

    if (-not (Test-Path -Path $OutputDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    }

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $trimmedDirectory = $OutputDirectory.TrimEnd('/')

    $sanitizedPrefix = ConvertTo-SanitizedFileNamePrefix -InputString $RecordingName

    if ( [string]::IsNullOrEmpty($sanitizedPrefix)) {
        return "$trimmedDirectory/transcription-$timestamp.txt"
    }

    return "$trimmedDirectory/$sanitizedPrefix-transcription-$timestamp.txt"
}

<#
.SYNOPSIS
    Publishes new or changed transcription files to the current git branch.

.DESCRIPTION
    Stages, commits, and pushes any new or modified files within the given output directory to the
    repository's current branch. If git is not available, the current directory is not inside a git
    repository, there are no changes to publish, or the commit or push (a remote command) fails for
    any reason, the function logs a warning or status message and returns without throwing, so the
    transcription session is never interrupted by a publishing failure.

.PARAMETER OutputDirectory
    Directory containing the transcription files to stage and publish.

.PARAMETER CommitMessage
    Commit message used when committing staged transcription changes.

.EXAMPLE
    # Publish any new transcription files after a session ends
    Publish-TranscriptionChanges -OutputDirectory "./transcriptions"

.EXAMPLE
    # Publish with a custom commit message
    Publish-TranscriptionChanges -OutputDirectory "./transcriptions" -CommitMessage "Add meeting transcriptions"
#>
function Publish-TranscriptionChanges {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $OutputDirectory,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CommitMessage = "Add transcription recordings"
    )

    try {
        if (-not (Get-Command -Name "git" -ErrorAction SilentlyContinue)) {
            Write-Warning -Message "Git was not found in PATH. Skipping publish of transcription changes."
            return
        }

        $insideWorkTree = git rev-parse --is-inside-work-tree 2> $null

        if ($insideWorkTree -ne "true") {
            Write-Warning -Message "Current directory is not inside a git repository. Skipping publish of transcription changes."
            return
        }

        $statusOutput = git status --porcelain -- $OutputDirectory

        if ( [string]::IsNullOrWhiteSpace($statusOutput)) {
            Write-Host -Object "No transcription changes to publish." -ForegroundColor Yellow
            return
        }

        git add -- $OutputDirectory

        git commit --message $CommitMessage | Out-Null

        if ($LASTEXITCODE -ne 0) {
            Write-Warning -Message "Git commit failed. Skipping push."
            return
        }

        $currentBranch = (git rev-parse --abbrev-ref HEAD).Trim()

        # git push is a remote command: a failure here is logged as a warning only, never thrown, so
        # that it can never interrupt the active recording session.
        git push origin $currentBranch

        if ($LASTEXITCODE -eq 0) {
            Write-Host -Object "Published transcription changes to branch: $currentBranch" -ForegroundColor Green
        }
        else {
            Write-Warning -Message "Git push to branch '$currentBranch' failed."
        }
    }
    catch {
        # Any unexpected error while publishing (git or otherwise) is logged as a warning and
        # swallowed here so that it can never escape into, or interrupt, the caller.
        Write-Warning -Message "Publishing transcription changes failed unexpectedly: $_"
    }
}

<#
.SYNOPSIS
    Pushes the current Git repository, cleanses a recording transcript with Claude, summarises the
    cleansed transcript as Markdown, and publishes both results back to the repository.

.DESCRIPTION
    This function performs the following steps in order:
    1. Runs `git push` against the repository at RepositoryPath. This is a remote command, so a
       failure here (non-zero exit code or a thrown error) is logged as a warning only, and the
       function continues on to cleansing and summarising, since those steps do not require the push
       to have succeeded.
    2. Loads the Claude cleanse prompt template from CleansePromptTemplatePath and renders it by
       substituting `{{handlebars}}`-style placeholders, including the current date and time with
       timezone offset and the recording path, then invokes the Claude CLI with the specified model to
       clean up transcription artefacts. The cleansed result is written, unmodified, to a new file with
       the same base name as RecordingPath, a `-cleansed` suffix, and the same extension. Invoking
       Claude is treated as a remote command: if it throws, exits with a non-zero code, or returns no
       usable output, a warning is logged and the function returns early without throwing.
    3. Loads the Claude summary prompt template from SummaryPromptTemplatePath and renders it the same
       way, pointing at the cleansed transcript file, then invokes the Claude CLI to produce a Markdown
       summary. The entire Claude response is treated as the summary and written, unmodified, to a file
       with the same base name as RecordingPath and a `.md` extension. As with the cleanse step, a
       failure here is logged as a warning and the function returns early (with the cleansed transcript
       already written) rather than throwing.
    4. Stages the cleansed transcript file and the generated Markdown file, commits them, and pushes the
       commit to the current branch. If git is not available, the repository path is not inside a git
       repository, there is nothing to commit, or the commit or push fails, a warning or status message
       is logged and the function returns without throwing.

    Because every remote command (git push/commit, Claude invocations) is individually guarded, a
    failure in any one step is logged and the function degrades gracefully instead of throwing, so that
    this function can safely be run from a background job without ever surfacing an unhandled,
    terminating error.

.PARAMETER RecordingPath
    The path to the recording transcript file to cleanse and summarise. The file must exist. Note that
    while a transcription session is still in progress, whisper-stream may still be writing to this
    file; this function reads whatever content is present at the time it runs.

.PARAMETER RepositoryPath
    The path to the Git repository to push before processing, and to commit the generated files into
    afterwards. Defaults to the current directory.

.PARAMETER Model
    The Claude model to use for both the cleanse and summarise steps. Defaults to "sonnet".

.PARAMETER CommitMessage
    Commit message used when committing the generated cleansed transcript and Markdown summary.

.PARAMETER CleansePromptTemplatePath
    Path to the text file containing the Claude cleanse prompt template. The template may contain
    `{{currentDateTime}}` and `{{recordingPath}}` placeholders, which are substituted before the prompt
    is sent to Claude. Defaults to a file named "recording-cleanse-prompt.txt" in a "prompts" folder
    alongside this script.

.PARAMETER SummaryPromptTemplatePath
    Path to the text file containing the Claude summary prompt template. The template may contain
    `{{currentDateTime}}` and `{{recordingPath}}` placeholders, which are substituted before the prompt
    is sent to Claude. Defaults to a file named "recording-summary-prompt.txt" in a "prompts" folder
    alongside this script.

.EXAMPLE
    # Push the repository, cleanse and summarise a recording, and save both outputs
    Invoke-RecordingSummaryWorkflow -RecordingPath "./transcriptions/transcription-20261206-195522.txt"

.EXAMPLE
    # Specify a different repository location, model, commit message, and prompt templates
    Invoke-RecordingSummaryWorkflow -RecordingPath "./call.txt" -RepositoryPath "./project" -Model "sonnet" -CommitMessage "Add call summary" -CleansePromptTemplatePath "./prompts/custom-cleanse-prompt.txt" -SummaryPromptTemplatePath "./prompts/custom-summary-prompt.txt"
#>
function Invoke-RecordingSummaryWorkflow {
    param (
        [Parameter(Mandatory = $true)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $RecordingPath,

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $RepositoryPath = ".",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Model = "sonnet",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CommitMessage = "Add recording summary",

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $CleansePromptTemplatePath = "$PSScriptRoot/prompts/recording-cleanse-prompt.txt",

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $SummaryPromptTemplatePath = "$PSScriptRoot/prompts/recording-summary-prompt.txt"
    )

    # Step 1: push the repository before doing anything else. git push is a remote command, so a
    # failure here is logged as a warning only and does not abort the rest of the workflow, since
    # cleansing and summarising the recording do not depend on the push having succeeded.
    Push-Location -Path $RepositoryPath
    try {
        Write-Output -InputObject "Pushing repository at $RepositoryPath ..."
        git push
        if ($LASTEXITCODE -ne 0) {
            Write-Warning -Message "git push failed with exit code $LASTEXITCODE for repository at $RepositoryPath. Continuing without pushing."
        }
    }
    catch {
        Write-Warning -Message "git push failed unexpectedly for repository at ${RepositoryPath}: $_. Continuing without pushing."
    }
    finally {
        Pop-Location
    }

    # Build the current date and time value, with timezone offset and name, shared by both prompts.
    $currentDateTime = Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"
    $currentTimeZoneName = [System.TimeZoneInfo]::Local.DisplayName
    $renderedCurrentDateTime = "$currentDateTime ($currentTimeZoneName)"

    # Step 2: render the cleanse prompt template and invoke Claude to clean up transcription artefacts
    # in the raw recording transcript.
    $cleanseTemplateVariables = @{
        currentDateTime = $renderedCurrentDateTime
        recordingPath = $RecordingPath
    }

    $renderedCleansePrompt = Get-Content -Path $CleansePromptTemplatePath -Raw

    foreach ($variableName in $cleanseTemplateVariables.Keys) {
        $placeholder = "{{$variableName}}"
        $renderedCleansePrompt = $renderedCleansePrompt.Replace($placeholder, $cleanseTemplateVariables[$variableName])
    }

    Write-Output -InputObject "Cleansing $RecordingPath with Claude ($Model model) ..."

    # Invoking Claude is treated as a remote command: any exception it raises, any non-zero exit code,
    # or any empty response is logged as a warning, and the function returns early (producing no
    # cleansed transcript or summary for this checkpoint) rather than throwing.
    try {
        $cleansedText = & claude --model $Model $renderedCleansePrompt
    }
    catch {
        Write-Warning -Message "Claude cleanse invocation failed unexpectedly for ${RecordingPath}: $_. Skipping cleanse and summary for this checkpoint."
        return
    }

    if ($LASTEXITCODE -ne 0) {
        Write-Warning -Message "Claude cleanse invocation exited with code $LASTEXITCODE for $RecordingPath. Skipping cleanse and summary for this checkpoint."
        return
    }

    if ( [string]::IsNullOrWhiteSpace($cleansedText)) {
        Write-Warning -Message "Claude returned an empty cleansed transcript for $RecordingPath. Skipping cleanse and summary for this checkpoint."
        return
    }

    # Build the cleansed transcript file path, sharing the recording's directory and extension, with a
    # "-cleansed" suffix appended to the base name.
    $recordingDirectory = Split-Path -Path $RecordingPath -Parent
    $recordingBaseName = [System.IO.Path]::GetFileNameWithoutExtension($RecordingPath)
    $recordingExtension = [System.IO.Path]::GetExtension($RecordingPath)

    if ( [string]::IsNullOrEmpty($recordingDirectory)) {
        $cleansedPath = "$recordingBaseName-cleansed$recordingExtension"
    }
    else {
        $cleansedPath = "$recordingDirectory/$recordingBaseName-cleansed$recordingExtension"
    }

    Set-Content -Path $cleansedPath -Value $cleansedText -Encoding utf8

    Write-Output -InputObject "Cleansed transcript written to $cleansedPath"

    # Step 3: render the summary prompt template, pointing at the cleansed transcript, and invoke
    # Claude to produce a Markdown summary. As in step 2, a remote command failure here is logged as a
    # warning and the function returns early (with the cleansed transcript already written) rather
    # than throwing.
    $summaryTemplateVariables = @{
        currentDateTime = $renderedCurrentDateTime
        recordingPath = $cleansedPath
    }

    $renderedSummaryPrompt = Get-Content -Path $SummaryPromptTemplatePath -Raw

    foreach ($variableName in $summaryTemplateVariables.Keys) {
        $placeholder = "{{$variableName}}"
        $renderedSummaryPrompt = $renderedSummaryPrompt.Replace($placeholder, $summaryTemplateVariables[$variableName])
    }

    Write-Output -InputObject "Summarising $cleansedPath with Claude ($Model model) ..."

    try {
        $summaryText = & claude --model $Model $renderedSummaryPrompt
    }
    catch {
        Write-Warning -Message "Claude summary invocation failed unexpectedly for ${cleansedPath}: $_. Skipping summary for this checkpoint."
        return $cleansedPath
    }

    if ($LASTEXITCODE -ne 0) {
        Write-Warning -Message "Claude summary invocation exited with code $LASTEXITCODE for $cleansedPath. Skipping summary for this checkpoint."
        return $cleansedPath
    }

    if ( [string]::IsNullOrWhiteSpace($summaryText)) {
        Write-Warning -Message "Claude returned an empty summary for $cleansedPath. Skipping summary for this checkpoint."
        return $cleansedPath
    }

    # Write the summary content to a file sharing the original recording's base name. The entire
    # Claude response is treated as the summary, with no additional processing.
    $markdownPath = [System.IO.Path]::ChangeExtension($RecordingPath, "md")
    Set-Content -Path $markdownPath -Value $summaryText -Encoding utf8

    Write-Output -InputObject "Markdown summary written to $markdownPath"

    # Step 4: stage, commit, and push the cleansed transcript and the generated Markdown summary.
    # Every operation here, including the final git push (a remote command), is already guarded so
    # that failures are logged as warnings rather than thrown.
    try {
        Push-Location -Path $RepositoryPath
        try {
            if (-not (Get-Command -Name "git" -ErrorAction SilentlyContinue)) {
                Write-Warning -Message "Git was not found in PATH. Skipping publish of the generated files."
                return $markdownPath
            }

            $insideWorkTree = git rev-parse --is-inside-work-tree 2> $null

            if ($insideWorkTree -ne "true") {
                Write-Warning -Message "Repository path is not inside a git repository. Skipping publish of the generated files."
                return $markdownPath
            }

            git add -- $cleansedPath $markdownPath

            $statusOutput = git status --porcelain -- $cleansedPath $markdownPath

            if ( [string]::IsNullOrWhiteSpace($statusOutput)) {
                Write-Host -Object "No generated file changes to publish." -ForegroundColor Yellow
                return $markdownPath
            }

            git commit --message $CommitMessage | Out-Null

            if ($LASTEXITCODE -ne 0) {
                Write-Warning -Message "Git commit of the generated files failed. Skipping push."
                return $markdownPath
            }

            $currentBranch = (git rev-parse --abbrev-ref HEAD).Trim()

            git push origin $currentBranch

            if ($LASTEXITCODE -eq 0) {
                Write-Host -Object "Published generated files to branch: $currentBranch" -ForegroundColor Green
            }
            else {
                Write-Warning -Message "Git push of the generated files to branch '$currentBranch' failed."
            }
        }
        finally {
            Pop-Location
        }
    }
    catch {
        Write-Warning -Message "Publishing the generated files failed unexpectedly: $_"
    }

    return $markdownPath
}

<#
.SYNOPSIS
    Receives output from completed background publish and summary jobs and removes them from
    tracking.

.DESCRIPTION
    Inspects the supplied list of background jobs for any that have finished running (Completed,
    Failed, or Stopped) — these may be publish-only jobs or combined publish-and-summary jobs started
    by Start-TranscriptionPublishJob — writes their output or errors to the host, removes them from
    the PowerShell job repository, and removes them from the supplied job list so resources are not
    leaked over a long-running transcription session. JobList is allowed to be an empty collection,
    since this function may be called before any background job has been started yet. Any unexpected
    error while receiving or removing a job is logged as a warning and does not stop the rest of the
    cleanup, since problems with background job bookkeeping must never be allowed to affect the active
    recording session.

.PARAMETER JobList
    A generic list of Job objects to inspect for completed background publish and summary jobs. May be
    empty.

.EXAMPLE
    # Clean up any finished background jobs before starting a new transcription session
    Receive-CompletedBackgroundJob -JobList $backgroundPublishJobs
#>
function Receive-CompletedBackgroundJob {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[System.Management.Automation.Job]]
        $JobList
    )

    $finishedJobs = $JobList | Where-Object -FilterScript { $_.State -in @("Completed", "Failed", "Stopped") }

    foreach ($finishedJob in $finishedJobs) {
        try {
            Receive-Job -Job $finishedJob -ErrorAction SilentlyContinue | Write-Host
            Remove-Job -Job $finishedJob -Force
            $JobList.Remove($finishedJob) | Out-Null
        }
        catch {
            Write-Warning -Message "Failed to receive or clean up a completed background job: $_"
        }
    }
}

<#
.SYNOPSIS
    Starts a background job that publishes transcription changes and, optionally, runs the recording
    summary workflow for a specific transcription file.

.DESCRIPTION
    Runs Publish-TranscriptionChanges and, when RecordingPath is supplied, the
    Invoke-RecordingSummaryWorkflow function, inside a single background job so that publishing the raw
    transcription file and the Claude cleanse, summarise, and publish work for a completed or
    in-progress recording both happen without blocking the caller. The two steps are deliberately run
    one after another inside the same job, rather than as two separate background jobs, so that two
    jobs never attempt to commit or push to the same git repository at the same time, which would
    otherwise risk a git "index.lock" failure. Each step inside the job is individually wrapped so that
    an error in one is logged as a warning and never prevents the other step from still being
    attempted, and never leaves the job in a state that would require attention from, or otherwise
    affect, the active recording session. This function never starts, stops, or otherwise interacts
    with the whisper-stream process; it only reads and publishes the files whisper-stream produces.

.PARAMETER ScriptPath
    Path to this script file. Dot-sourced inside the background job so that
    Publish-TranscriptionChanges and Invoke-RecordingSummaryWorkflow are available to it.

.PARAMETER OutputDirectory
    Directory containing the transcription files to stage and publish.

.PARAMETER PublishCommitMessage
    Commit message used when committing staged transcription changes.

.PARAMETER RecordingPath
    Optional path to a transcription file to cleanse and summarise after publishing. May point at a
    file that whisper-stream is still actively writing to, in which case whatever content is present at
    the time the job runs is cleansed and summarised as a checkpoint. When omitted, only
    Publish-TranscriptionChanges is run inside the background job.

.PARAMETER RepositoryPath
    The path to the Git repository used by the recording summary workflow. Defaults to the current
    directory.

.PARAMETER Model
    The Claude model used by the recording summary workflow. Defaults to "sonnet".

.PARAMETER SummaryCommitMessage
    Commit message used when the recording summary workflow publishes its generated files.

.EXAMPLE
    # Publish any outstanding transcription changes only, with no recording to summarise
    Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory "./transcriptions" -PublishCommitMessage "Add transcription recordings"

.EXAMPLE
    # Publish transcription changes and then cleanse and summarise a recording as a checkpoint
    Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory "./transcriptions" -PublishCommitMessage "Add transcription recordings" -RecordingPath "./transcriptions/transcription-20261207-090000.txt" -RepositoryPath "." -Model "sonnet" -SummaryCommitMessage "Add recording summary"
#>
function Start-TranscriptionPublishJob {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $ScriptPath,

        [Parameter(Mandatory = $true)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $OutputDirectory,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $PublishCommitMessage = "Add transcription recordings",

        [Parameter(Mandatory = $false)]
        [ValidateScript({ [string]::IsNullOrEmpty($_) -or (Test-Path $_) })]
        [string]
        $RecordingPath,

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $RepositoryPath = ".",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Model = "sonnet",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SummaryCommitMessage = "Add recording summary"
    )

    $backgroundJob = Start-Job -ScriptBlock {
        param($scriptPath, $outputDirectory, $publishCommitMessage, $recordingPath, $repositoryPath, $model, $summaryCommitMessage)

        . $scriptPath

        # Each step is wrapped independently so that a failure in one (however unexpected) is logged
        # as a warning and never prevents the other from running, and never causes this background job
        # to surface an unhandled, terminating error that could require attention elsewhere.
        try {
            Publish-TranscriptionChanges -OutputDirectory $outputDirectory -CommitMessage $publishCommitMessage
        }
        catch {
            Write-Warning -Message "Publishing transcription changes failed unexpectedly: $_"
        }

        if (-not [string]::IsNullOrEmpty($recordingPath)) {
            try {
                Invoke-RecordingSummaryWorkflow -RecordingPath $recordingPath -RepositoryPath $repositoryPath -Model $model -CommitMessage $summaryCommitMessage
            }
            catch {
                Write-Warning -Message "Recording summary workflow failed unexpectedly for ${recordingPath}: $_"
            }
        }
    } -ArgumentList $ScriptPath, $OutputDirectory, $PublishCommitMessage, $RecordingPath, $RepositoryPath, $Model, $SummaryCommitMessage

    return $backgroundJob
}

<#
.SYNOPSIS
    Runs whisper-stream against the microphone for the duration of a session, publishing and
    summarising checkpoints in the background on a schedule, until the user interrupts with Ctrl+C.

.DESCRIPTION
    Starts whisper-stream against the microphone, writing transcribed text to a single timestamped file
    in the specified output directory for as long as the session runs. When RecordingName is supplied,
    the transcription file name is prefixed with a sanitised version of it. This script never stops,
    restarts for rotation, or otherwise interrupts the whisper-stream process itself; the user is
    expected to press Ctrl+C when a talk or recording ends. While whisper-stream is running, a
    background job is started every PublishIntervalMinutes that commits and pushes any new or changed
    transcription files to the current git branch and runs Invoke-RecordingSummaryWorkflow against the
    transcription file whisper-stream is still writing to, producing a cleansed transcript and Markdown
    summary checkpoint of the content captured so far. Publishing and summarising are run one after
    another inside the same background job, rather than as two separate background jobs, so that two
    jobs never attempt to commit or push to the same git repository at the same time. Starting a
    background job and receiving the results of previously completed background jobs are both
    themselves wrapped so that any unexpected error there is logged as a warning and never interrupts
    the loop that is monitoring the whisper-stream process; errors in this parallel, best-effort
    publishing and summarising work must never be allowed to affect the active recording. If
    whisper-stream exits unexpectedly on its own (for example, if it crashes), the script waits
    RestartDelaySeconds, publishes and summarises the file from that session as a final checkpoint, and
    then starts a new session with a new timestamped file. When the user interrupts the script with
    Ctrl+C, whisper-stream is expected to receive the same interrupt and exit on its own; this script
    does not attempt to stop it. A final background publish and summary job is started for the
    transcription file from the interrupted session, and the script waits for all outstanding
    background jobs (including that final one) to finish before the function exits, so the user
    receives a complete summary of the last recording as well.

.PARAMETER ModelPath
    Path to the whisper.cpp ggml model file used for transcription.

.PARAMETER OutputDirectory
    Directory where timestamped transcription files are created. Created
    automatically if it does not already exist.

.PARAMETER RecordingName
    An optional, human-entered name for the recording. Sanitised — lowercased, with spaces and all
    punctuation replaced with hyphens — and used as a prefix in front of the generated
    "transcription-<timestamp>.txt" file name. When omitted or blank, no prefix is added.

.PARAMETER PublishIntervalMinutes
    Number of minutes between background checkpoint jobs that publish, cleanse, and summarise the
    transcription file currently being written by whisper-stream. This does not stop or restart
    whisper-stream; it only triggers a background job that reads, publishes, cleanses, and summarises
    the file whisper-stream is still writing to.

.PARAMETER StepMilliseconds
    Audio step size, in milliseconds, passed to whisper-stream.

.PARAMETER LengthMilliseconds
    Audio length, in milliseconds, passed to whisper-stream.

.PARAMETER CaptureDeviceId
    Capture device ID passed to whisper-stream. A value of -1 selects the default device.

.PARAMETER Language
    Spoken language code passed to whisper-stream.

.PARAMETER RestartDelaySeconds
    Number of seconds to wait before starting a new session after whisper-stream exits unexpectedly on
    its own.

.PARAMETER CommitMessage
    Commit message used when publishing new transcription files to git.

.PARAMETER SummaryRepositoryPath
    The path to the Git repository used by the background recording summary workflow. Defaults to the
    current directory.

.PARAMETER SummaryModel
    The Claude model used by the background recording summary workflow. Defaults to "sonnet".

.PARAMETER SummaryCommitMessage
    Commit message used when the background recording summary workflow publishes its generated files.

.EXAMPLE
    # Start transcription with defaults, saving to ./transcriptions, checkpointing every 5 minutes.
    # Press Ctrl+C when a talk ends.
    Start-TranscriptionSession

.EXAMPLE
    # Start transcription saving to a custom folder, checkpointing every 10 minutes, with a
    # recording name prefix on the generated file
    Start-TranscriptionSession -OutputDirectory "./meeting-notes" -PublishIntervalMinutes 10 -RecordingName "Weekly Sync"
#>
function Start-TranscriptionSession {
    param(
        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $ModelPath = "$HOME/code/huggingface/ggerganov/whisper.cpp/ggml-base.en.bin",

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path (Split-Path -Path $_ -Parent) -PathType Container })]
        [string]
        $OutputDirectory = "./transcriptions",

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]
        $RecordingName = "",

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]
        $PublishIntervalMinutes = 5,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]
        $StepMilliseconds = 3000,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]
        $LengthMilliseconds = 10000,

        [Parameter(Mandatory = $false)]
        [int]
        $CaptureDeviceId = -1,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Language = "en",

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, [int]::MaxValue)]
        [int]
        $RestartDelaySeconds = 2,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CommitMessage = "Add transcription recordings",

        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path $_ })]
        [string]
        $SummaryRepositoryPath = ".",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SummaryModel = "sonnet",

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SummaryCommitMessage = "Add recording summary"
    )

    if (-not (Test-WhisperStreamAvailability)) {
        Write-Error -Message "Required tool 'whisper-stream' was not found in PATH. Build whisper.cpp with SDL2 support and add it to PATH."
        return
    }

    if (-not (Test-Path -Path $OutputDirectory -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    }

    Write-Host -Object "Starting continuous transcription. Saving to: $OutputDirectory. Publishing a checkpoint every $PublishIntervalMinutes minute(s). Press Ctrl+C to stop." -ForegroundColor Cyan

    $currentProcess = $null
    $transcriptionFile = $null
    $backgroundPublishJobs = New-Object -TypeName System.Collections.Generic.List[System.Management.Automation.Job]

    try {
        while ($true) {
            $transcriptionFile = New-TranscriptionFilePath -OutputDirectory $OutputDirectory -RecordingName $RecordingName

            $argumentList = @(
                "--model", $ModelPath,
                "--file", $transcriptionFile,
                "--step", $StepMilliseconds,
                "--length", $LengthMilliseconds,
                "--capture", $CaptureDeviceId,
                "--language", $Language
            )

            Write-Host -Object "Session started. Writing to: $transcriptionFile" -ForegroundColor Green

            $currentProcess = Start-Process -FilePath "whisper-stream" -ArgumentList $argumentList -NoNewWindow -PassThru

            $nextPublishDeadline = (Get-Date).AddMinutes($PublishIntervalMinutes)

            # Wait for whisper-stream to exit on its own. whisper-stream is never stopped or interrupted
            # by this script; the user presses Ctrl+C when a talk ends. While waiting, a background
            # publish-and-summary checkpoint is started every PublishIntervalMinutes against the
            # transcription file that whisper-stream is still writing to. Both background-job calls
            # below are wrapped in try/catch: any error in this parallel, best-effort work is logged as
            # a warning and never interrupts this monitoring loop or the whisper-stream recording itself.
            while (-not $currentProcess.HasExited) {
                if ((Get-Date) -ge $nextPublishDeadline) {
                    try {
                        Receive-CompletedBackgroundJob -JobList $backgroundPublishJobs
                    }
                    catch {
                        Write-Warning -Message "Failed to receive completed background jobs: $_"
                    }

                    Write-Host -Object "Starting background checkpoint publish and summary workflow for: $transcriptionFile" -ForegroundColor Cyan

                    try {
                        $checkpointJob = Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory $OutputDirectory -PublishCommitMessage $CommitMessage -RecordingPath $transcriptionFile -RepositoryPath $SummaryRepositoryPath -Model $SummaryModel -SummaryCommitMessage $SummaryCommitMessage

                        $backgroundPublishJobs.Add($checkpointJob)
                    }
                    catch {
                        Write-Warning -Message "Failed to start background checkpoint publish and summary job: $_"
                    }

                    $nextPublishDeadline = (Get-Date).AddMinutes($PublishIntervalMinutes)
                }

                Start-Sleep -Seconds 1
            }

            Write-Warning -Message "whisper-stream exited unexpectedly with exit code $( $currentProcess.ExitCode ). Starting a new session after $RestartDelaySeconds second(s)."

            try {
                Receive-CompletedBackgroundJob -JobList $backgroundPublishJobs
            }
            catch {
                Write-Warning -Message "Failed to receive completed background jobs: $_"
            }

            Write-Host -Object "Starting background publish and summary workflow for: $transcriptionFile" -ForegroundColor Cyan

            try {
                $crashPublishJob = Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory $OutputDirectory -PublishCommitMessage $CommitMessage -RecordingPath $transcriptionFile -RepositoryPath $SummaryRepositoryPath -Model $SummaryModel -SummaryCommitMessage $SummaryCommitMessage

                $backgroundPublishJobs.Add($crashPublishJob)
            }
            catch {
                Write-Warning -Message "Failed to start background publish and summary job after unexpected exit: $_"
            }

            Start-Sleep -Seconds $RestartDelaySeconds
        }
    }
    finally {
        # whisper-stream is never stopped by this script. When the user presses Ctrl+C, whisper-stream
        # is expected to receive the same interrupt and exit on its own; this block only reports its
        # state and performs a final publish and summary of the transcription file. As above, starting
        # and waiting on background jobs here is wrapped so that any failure is logged as a warning and
        # does not prevent this block from completing cleanly.
        if (($null -ne $currentProcess) -and (-not $currentProcess.HasExited)) {
            Write-Host -Object "Ctrl+C detected. whisper-stream was not stopped by this script and should exit on its own." -ForegroundColor Yellow
        }

        $finalPublishJob = $null

        if (($null -ne $transcriptionFile) -and (Test-Path -Path $transcriptionFile -PathType Leaf)) {
            Write-Host -Object "Starting background publish and summary workflow for the final transcription: $transcriptionFile" -ForegroundColor Cyan

            try {
                $finalPublishJob = Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory $OutputDirectory -PublishCommitMessage $CommitMessage -RecordingPath $transcriptionFile -RepositoryPath $SummaryRepositoryPath -Model $SummaryModel -SummaryCommitMessage $SummaryCommitMessage
            }
            catch {
                Write-Warning -Message "Failed to start final background publish and summary job: $_"
            }
        }
        else {
            Write-Host -Object "Starting background publish job for any outstanding transcription changes..." -ForegroundColor Cyan

            try {
                $finalPublishJob = Start-TranscriptionPublishJob -ScriptPath $PSCommandPath -OutputDirectory $OutputDirectory -PublishCommitMessage $CommitMessage
            }
            catch {
                Write-Warning -Message "Failed to start final background publish job: $_"
            }
        }

        if ($null -ne $finalPublishJob) {
            $backgroundPublishJobs.Add($finalPublishJob)
        }

        if ($backgroundPublishJobs.Count -gt 0) {
            Write-Host -Object "Waiting for background publish and summary workflows to finish..." -ForegroundColor Cyan
            try {
                Wait-Job -Job $backgroundPublishJobs | Out-Null
                Receive-CompletedBackgroundJob -JobList $backgroundPublishJobs
            }
            catch {
                Write-Warning -Message "Failed while waiting for background publish and summary workflows to finish: $_"
            }
        }

        Write-Host -Object "Transcription session ended." -ForegroundColor Cyan
    }
}

# Only auto-start the session when this file is executed directly (not when it is dot-sourced, such
# as from within a background publish or summary job started by Start-TranscriptionSession).
# PSBoundParameters forwards every script-level parameter that was actually supplied on the command
# line (for example, -RecordingName "Weekly Sync") through to Start-TranscriptionSession, so that
# ./Start-MicrophoneTranscription.ps1 -RecordingName "Weekly Sync" behaves the same as calling
# Start-TranscriptionSession -RecordingName "Weekly Sync" directly.
if ($MyInvocation.InvocationName -ne ".") {
    Start-TranscriptionSession @PSBoundParameters
}
