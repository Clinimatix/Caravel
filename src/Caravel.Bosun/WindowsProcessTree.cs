using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Caravel.Bosun;

internal static class WindowsProcessTree
{
    internal static void Capture(Process root, List<Process> descendants, CancellationToken token)
    {
        const uint snapshotProcesses = 2;
        const int noMoreFiles = 18;
        var started = DateTime.UtcNow;
        using var snapshot = CreateToolhelp32Snapshot(snapshotProcesses, 0);
        if (snapshot.IsInvalid) throw new Win32Exception(Marshal.GetLastPInvokeError());

        var children = new Dictionary<int, List<int>>();
        var entry = new ProcessEntry { Size = (uint)Marshal.SizeOf<ProcessEntry>() };
        if (!Process32FirstW(snapshot, ref entry)) throw new Win32Exception(Marshal.GetLastPInvokeError());
        do
        {
            token.ThrowIfCancellationRequested();
            if (!children.TryGetValue(entry.ParentId, out var ids)) children[entry.ParentId] = ids = [];
            ids.Add(entry.ProcessId);
        } while (Process32NextW(snapshot, ref entry));
        var error = Marshal.GetLastPInvokeError();
        if (error != noMoreFiles) throw new Win32Exception(error);

        var pending = new Queue<Process>();
        var seen = new HashSet<int> { root.Id };
        pending.Enqueue(root);
        while (pending.TryDequeue(out var parent))
        {
            if (!children.TryGetValue(parent.Id, out var ids)) continue;
            foreach (var id in ids)
            {
                token.ThrowIfCancellationRequested();
                if (!seen.Add(id)) continue;
                Process? child = null;
                try
                {
                    child = Process.GetProcessById(id);
                    // Pin the process object before checking creation time or waiting on exit.
                    // A stale parent PID or a reused child PID does not identify an owned process.
                    _ = child.SafeHandle;
                    var created = child.StartTime.ToUniversalTime();
                    if (created < parent.StartTime.ToUniversalTime() || created > started) continue;
                    descendants.Add(child);
                    pending.Enqueue(child);
                    child = null;
                }
                catch (ArgumentException) { } // Already exited.
                catch (InvalidOperationException) { } // Exited before the handle opened.
                finally { child?.Dispose(); }
            }
        }
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct ProcessEntry
    {
        public uint Size;
        public uint Usage;
        public int ProcessId;
        public nuint DefaultHeapId;
        public uint ModuleId;
        public uint ThreadCount;
        public int ParentId;
        public int Priority;
        public uint Flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string? Executable;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern SafeFileHandle CreateToolhelp32Snapshot(uint flags, uint processId);

    [DllImport("kernel32.dll", ExactSpelling = true, SetLastError = true)]
    private static extern bool Process32FirstW(SafeFileHandle snapshot, ref ProcessEntry entry);

    [DllImport("kernel32.dll", ExactSpelling = true, SetLastError = true)]
    private static extern bool Process32NextW(SafeFileHandle snapshot, ref ProcessEntry entry);
}
