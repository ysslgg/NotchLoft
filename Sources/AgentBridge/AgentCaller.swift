import Darwin

/// Le processus de l'agent qui a lancé ce programme, pour que NotchLoft remarque sa disparition.
/// L'agent passe parfois par un interpréteur de commandes : on remonte jusqu'au premier ancêtre qui n'en est pas un.
package enum AgentCaller {
    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish", "tcsh", "csh", "env"]

    package static func pid() -> Int32? {
        var pid = getppid()
        for _ in 0..<5 {
            guard pid > 1, let p = parent(of: pid) else { return nil }
            guard shells.contains(p.name) else { return pid }
            pid = p.parent
        }
        return nil
    }

    private static func parent(of pid: Int32) -> (name: String, parent: Int32)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        var comm = info.kp_proc.p_comm
        let name = withUnsafeBytes(of: &comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        // Un interpréteur de connexion porte un tiret : « -zsh ».
        return (name.hasPrefix("-") ? String(name.dropFirst()) : name, info.kp_eproc.e_ppid)
    }
}
