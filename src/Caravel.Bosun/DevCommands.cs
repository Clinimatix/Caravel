using System.CommandLine;
using System.ComponentModel;
using System.Diagnostics;

namespace Caravel.Bosun;

internal static class DevCommands
{
    internal static void AddTo(RootCommand root)
    {
        var project = new Option<string?>("--project") { Description = "Web application .csproj or directory (defaults to the current directory)." };
        var worker = new Option<string?>("--worker") { Description = "Optional worker .csproj or directory; the application owns its worker and scheduler registration." };
        var command = new Command("dev", "Watch a web application and optionally supervise one explicit worker; stop with Ctrl+C.") { project, worker };
        command.SetAction((result, token) => RunAsync(CreateStartInfos(result.GetValue(project), result.GetValue(worker)), token));
        root.Add(command);
    }

    internal static IReadOnlyList<ProcessStartInfo> CreateStartInfos(string? project, string? worker)
    {
        // Resolve every project before starting any application code.
        var webProject = Program.ResolveProject(project);
        var workerProject = worker is null ? null : Program.ResolveProject(worker);
        if (string.Equals(webProject, workerProject, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            throw new ArgumentException("Select a separate worker project; the web project is already running under dotnet watch.");
        var processes = new List<ProcessStartInfo>
        {
            Start(webProject, ["watch", "--non-interactive", "--project", webProject, "run"])
        };
        if (workerProject is not null) processes.Add(Start(workerProject, ["run", "--project", workerProject]));
        return processes;

        static ProcessStartInfo Start(string path, string[] arguments)
        {
            var info = Program.StartInfo("dotnet", arguments, capture: false);
            info.WorkingDirectory = Path.GetDirectoryName(path)!;
            info.CreateNoWindow = true;
            return info;
        }
    }

    internal static async Task<int> RunAsync(IReadOnlyList<ProcessStartInfo> startInfos, CancellationToken token)
    {
        if (startInfos.Count is < 1 or > 2) throw new ArgumentException("A development session needs one web watcher and at most one worker.", nameof(startInfos));
        var processes = new List<Process>();
        var exitCode = 1;
        try
        {
            foreach (var info in startInfos)
            {
                token.ThrowIfCancellationRequested();
                var process = Process.Start(info) ?? throw new InvalidOperationException($"Could not start {info.FileName}.");
                processes.Add(process);
                Console.WriteLine($"caravel dev: started {(processes.Count == 1 ? "web watcher" : "worker")} (PID {process.Id}).");
            }

            var exited = await Task.WhenAny(processes.Select(async process =>
            {
                await process.WaitForExitAsync();
                return process;
            })).WaitAsync(token);
            var stopped = await exited;
            Console.Error.WriteLine($"caravel dev: process {stopped.Id} exited with code {stopped.ExitCode}; stopping the development session.");
            // Every configured component is required for this long-running session.
            exitCode = stopped.ExitCode == 0 ? 1 : stopped.ExitCode;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            exitCode = 130;
        }
        finally
        {
            using var shutdown = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var stopped = await Task.WhenAll(processes.Select(process => StopAsync(process, shutdown.Token)));
            if (stopped.Any(success => !success)) exitCode = 1;
            foreach (var process in processes) process.Dispose();
        }
        return exitCode;
    }

    // A tree kill requests termination, but waiting on dotnet watch only joins the root.
    // Capture descendants before reparenting. Never send signals to snapshot PIDs.
    internal static HashSet<int> Descendants(int root, CancellationToken token)
    {
        var pending = new Queue<int>();
        pending.Enqueue(root);
        var descendants = new HashSet<int>();
        while (pending.TryDequeue(out var parent))
        {
            token.ThrowIfCancellationRequested();
            if (OperatingSystem.IsLinux())
            {
                // A child may have been started by any thread in the watcher.
                foreach (var tid in ThreadDirectories(parent))
                {
                    token.ThrowIfCancellationRequested();
                    string ids;
                    try { ids = File.ReadAllText(Path.Combine(tid, "children")); }
                    catch (FileNotFoundException) when (!Directory.Exists(tid)) { continue; }
                    catch (DirectoryNotFoundException) { continue; }
                    foreach (var id in ids.Split(' ', StringSplitOptions.RemoveEmptyEntries))
                        if (int.TryParse(id, out var pid) && pid > 0 && descendants.Add(pid)) pending.Enqueue(pid);
                }
                continue;
            }
            var children = new int[32];
            int count;
            while ((count = ListChildren(parent, children, children.Length * sizeof(int))) >= children.Length)
            {
                token.ThrowIfCancellationRequested();
                children = new int[checked(children.Length * 2)];
            }
            if (count < 0) throw new Win32Exception();
            for (int i = 0; i < count; i++)
                if (children[i] > 0 && descendants.Add(children[i])) pending.Enqueue(children[i]);
        }
        return descendants;

        static string[] ThreadDirectories(int pid)
        {
            try { return Directory.GetDirectories($"/proc/{pid}/task"); }
            catch (DirectoryNotFoundException) { return []; }
        }
    }

    [System.Runtime.InteropServices.DllImport("/usr/lib/libproc.dylib", EntryPoint = "proc_listchildpids", SetLastError = true)]
    private static extern int ListChildren(int parent, [System.Runtime.InteropServices.Out] int[] children, int size);

    private static bool Running(int pid)
    {
        try { using var process = Process.GetProcessById(pid); return !process.HasExited; }
        catch (ArgumentException) { return false; }
    }

    internal static async Task WaitForDescendantsAsync(HashSet<int> descendants, CancellationToken token)
    {
        while (descendants.Any(Running)) await Task.Delay(10, token);
    }

    private static async Task<bool> StopAsync(Process process, CancellationToken token)
    {
        var windowsDescendants = new List<WindowsProcessTree.OwnedProcess>();
        try
        {
            HashSet<int> descendants = [];
            var discovered = true;
            try
            {
                if (OperatingSystem.IsWindows() && !process.HasExited)
                    WindowsProcessTree.Capture(process, windowsDescendants, token);
                else if ((OperatingSystem.IsMacOS() || OperatingSystem.IsLinux()) && !process.HasExited)
                    descendants = Descendants(process.Id, token);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or Win32Exception or DllNotFoundException or EntryPointNotFoundException or OperationCanceledException)
            {
                Console.Error.WriteLine($"caravel dev: could not enumerate descendants of {process.Id}: {error.Message}");
                discovered = false;
            }
            finally
            {
                try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
                catch (InvalidOperationException) when (process.HasExited) { }
            }
            await process.WaitForExitAsync(token);
            await Task.WhenAll(windowsDescendants.Select(child => child.WaitForExitAsync(token)));
            if (OperatingSystem.IsWindows())
                await WindowsProcessTree.WaitForListenersAsync([process.Id, .. windowsDescendants.Select(child => child.Id)], token);
            await WaitForDescendantsAsync(descendants, token);
            return discovered;
        }
        catch (Exception exception) when (exception is Win32Exception or InvalidOperationException or AggregateException or OperationCanceledException)
        {
            Console.Error.WriteLine($"caravel dev: could not confirm shutdown of process {process.Id} within the shutdown window: {exception.Message}");
            return false;
        }
        finally
        {
            foreach (var child in windowsDescendants) child.Dispose();
        }
    }
}
