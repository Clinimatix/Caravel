using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Caravel.Bosun;

internal static class WindowsProcessTree
{
    internal static void Capture(Process root, List<OwnedProcess> descendants, CancellationToken token)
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

        var pending = new Queue<(int Id, DateTime Created)>();
        var seen = new HashSet<int> { root.Id };
        pending.Enqueue((root.Id, root.StartTime.ToUniversalTime()));
        while (pending.TryDequeue(out var parent))
        {
            if (!children.TryGetValue(parent.Id, out var ids)) continue;
            foreach (var id in ids)
            {
                token.ThrowIfCancellationRequested();
                if (!seen.Add(id)) continue;
                var handle = OpenProcess(Synchronize | QueryLimitedInformation, false, id);
                if (handle.IsInvalid)
                {
                    var openError = Marshal.GetLastPInvokeError();
                    handle.Dispose();
                    if (openError == 87) continue; // The process exited after the snapshot.
                    throw new Win32Exception(openError, $"Could not open process {id} for a shutdown wait (error {openError}).");
                }
                var child = new OwnedProcess(id, handle);
                try
                {
                    if (!GetProcessTimes(handle, out var creation, out _, out _, out _))
                        throw new Win32Exception(Marshal.GetLastPInvokeError());
                    var created = DateTime.FromFileTimeUtc(creation);
                    if (created < parent.Created || created > started) continue;
                    descendants.Add(child);
                    pending.Enqueue((id, created));
                    child = null;
                }
                finally { child?.Dispose(); }
            }
        }
    }

    private const uint Synchronize = 0x00100000;
    private const uint QueryLimitedInformation = 0x1000;

    internal sealed class OwnedProcess(int id, SafeProcessHandle handle) : IDisposable
    {
        internal int Id => id;
        internal async Task WaitForExitAsync(CancellationToken token)
        {
            while (true)
            {
                var result = WaitForSingleObject(handle, 0);
                if (result == 0) return;
                if (result != 258) throw new Win32Exception(Marshal.GetLastPInvokeError());
                await Task.Delay(10, token);
            }
        }
        public void Dispose() => handle.Dispose();
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern SafeProcessHandle OpenProcess(uint access, bool inherit, int id);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetProcessTimes(SafeProcessHandle handle, out long creation,
        out long exit, out long kernel, out long user);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(SafeProcessHandle handle, uint milliseconds);

    // Winsock may still expose an owned listener while a terminated process is being
    // cleaned up. Keep the process handles open until the TCP owner tables clear.
    internal static async Task WaitForListenersAsync(HashSet<int> owners, CancellationToken token)
    {
        while (HasListener(owners, ipv6: false) || HasListener(owners, ipv6: true))
            await Task.Delay(10, token);
    }

    internal static bool HasListener(HashSet<int> owners, bool ipv6)
    {
        const uint insufficientBuffer = 122;
        const int ownerPidListeners = 3;
        var family = ipv6 ? 23 : 2; // AF_INET6 or AF_INET
        uint size = 0;
        var status = GetExtendedTcpTable(null, ref size, false, family, ownerPidListeners, 0);
        while (status == insufficientBuffer)
        {
            var table = new byte[size];
            status = GetExtendedTcpTable(table, ref size, false, family, ownerPidListeners, 0);
            if (status == insufficientBuffer) continue;
            if (status != 0) throw new Win32Exception((int)status);
            var count = BitConverter.ToUInt32(table);
            // MIB_TCPROW_OWNER_PID and MIB_TCP6ROW_OWNER_PID end with the owner PID.
            var stride = ipv6 ? 56 : 24;
            for (var row = 0; row < count; row++)
                if (owners.Contains(BitConverter.ToInt32(table, checked((row + 1) * stride))))
                    return true;
        }
        if (status != 0) throw new Win32Exception((int)status);
        return false;
    }

    [DllImport("iphlpapi.dll", ExactSpelling = true)]
    private static extern uint GetExtendedTcpTable([Out] byte[]? table, ref uint size, bool order,
        int family, int tableClass, uint reserved);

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
