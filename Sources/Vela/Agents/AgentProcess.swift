import Darwin

extension AgentProcessIdentity {
    /// Le processus vivant qui porte ce numéro, s'il appartient à l'utilisateur. Un seul appel au noyau,
    /// sans lire ni son nom, ni ses arguments, ni son dossier.
    static func running(_ pid: Int32) -> AgentProcessIdentity? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard pid > 1, sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid,
              info.kp_eproc.e_ucred.cr_uid == getuid(), Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
        let t = info.kp_proc.p_starttime
        return AgentProcessIdentity(pid: pid, startedAt: Int64(t.tv_sec) * 1_000_000 + Int64(t.tv_usec))
    }
}
