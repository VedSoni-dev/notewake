use std::io::{BufRead, Write};

fn main() {
    let server = notewake_kit::mcp::McpServer { library: Default::default() };
    let (stdin, mut out) = (std::io::stdin().lock(), std::io::stdout());
    for line in stdin.lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() { continue; }
        if let Some(answer) = server.handle(line.trim_start_matches('\u{feff}')) {
            if writeln!(out, "{answer}").and_then(|_| out.flush()).is_err() { break; }
        }
    }
}
