import AgentBridge
import Darwin
import Foundation

// notchloft-hook claude-code | codex
//
// Lancé par l'agent à chaque événement, lu sur l'entrée standard. Retient ce qui dit l'état de la session (AgentHook),
// le remplace par des empreintes et le dépose sur le socket local de NotchLoft.
// N'écrit rien, ne répond rien, n'ouvre aucune connexion réseau, et se termine toujours par 0 : quoi qu'il arrive ici,
// ou si NotchLoft est absent, l'agent continue comme si de rien n'était.

let date = Date()
signal(SIGPIPE, SIG_IGN)
signal(SIGALRM) { _ in _exit(0) }
alarm(2)

let arguments = CommandLine.arguments.dropFirst()

// `--check` : NotchLoft vérifie que ce programme démarre et que son socket répond.
if arguments.first == "--check" { _exit(AgentSocketClient.send(Data()) ? 0 : 1) }

guard let provider = arguments.first.flatMap(AgentProviderID.init), isatty(STDIN_FILENO) == 0 else { _exit(0) }

// Toujours lu jusqu'au bout : l'agent ne doit pas trouver porte close en écrivant.
var reader = AgentHook.Reader()
withUnsafeTemporaryAllocation(byteCount: 65_536, alignment: 16) { buffer in
    while true {
        let n = read(STDIN_FILENO, buffer.baseAddress, buffer.count)
        if n < 0, errno == EINTR { continue }
        guard n > 0 else { return }
        reader.read(UnsafeRawBufferPointer(rebasing: buffer[..<n]))
    }
}

if let hook = reader.finish(), let message = provider.adapter.message(from: hook, at: date, pid: AgentCaller.pid()) {
    AgentSocketClient.send(message.encoded())
}
_exit(0)
