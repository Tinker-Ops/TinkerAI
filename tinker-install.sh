#!/usr/bin/env bash
#
# Tinker v6.0 - Gemini Edition
# - Gemini Direct API only (massive 1M context!)
# - Smart diff viewer for file changes
# - Background command execution
# - Multi-directory file access (analyze files anywhere)
# - True agentic behavior
#

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
CYAN='\033[0;36m'
RESET='\033[0m'
BOLD='\033[1m'
DIM='\033[2m'

INSTALL_DIR="$HOME/.tinker"
BIN_DIR="$HOME/.local/bin"
CONFIG_DIR="$HOME/.config/tinker"
CACHE_DIR="$HOME/.cache/tinker"

VERSION="7.1-stable"

log() { echo -e "${BLUE}[tinker]${RESET} $1"; }
success() { echo -e "${GREEN}✓${RESET} $1"; }
warn() { echo -e "${YELLOW}⚠${RESET} $1"; }
error() { echo -e "${RED}✗${RESET} $1"; exit 1; }
step() { echo -e "\n${MAGENTA}${BOLD}▶${RESET} ${BOLD}$1${RESET}\n"; }

detect_system() {
    step "System Detection"
    
    OS=$(uname -s | tr '[:upper:]' '[:lower:]')
    ARCH=$(uname -m)
    
    case "$ARCH" in
        x86_64|amd64) ARCH="x86_64" ;;
        aarch64|arm64) ARCH="arm64" ;;
        *) error "Unsupported: $ARCH" ;;
    esac
    
    log "OS: $OS | Arch: $ARCH"
    
    if command -v nvidia-smi &>/dev/null 2>&1; then
        GPU=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1)
        [ -n "$GPU" ] && log "GPU: $GPU (not needed for Gemini cloud)"
    fi
    
    SHELL_NAME=$(basename "$SHELL")
    log "Shell: $SHELL_NAME"
    
    success "System ready"
}

install_deps() {
    step "Installing Dependencies"
    
    case "$OS" in
        linux)
            if command -v pacman &>/dev/null; then
                sudo pacman -S --needed --noconfirm python python-pip git curl 2>&1 | grep -v "warning" || true
            elif command -v apt &>/dev/null; then
                sudo apt update -qq && sudo apt install -y python3 python3-pip python3-venv git curl
            elif command -v dnf &>/dev/null; then
                sudo dnf install -y python3 python3-pip git curl
            fi
            ;;
        darwin)
            command -v brew &>/dev/null || /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            brew install python git
            ;;
    esac
    
    success "Dependencies installed"
}

create_dirs() {
    mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$CONFIG_DIR" "$CACHE_DIR"
}

setup_gemini_key() {
    step "Gemini API Key Setup"
    
    clear
    cat << 'EOF'

╔═══════════════════════════════════════════════════════════╗
║            Gemini API Key (Free - No Credit Card)        ║
╚═══════════════════════════════════════════════════════════╝

Get your FREE API key at:
  https://aistudio.google.com/apikey

Free Tier (Gemini 2.5 Flash):
  • 15 requests per minute
  • 1 MILLION requests per day
  • 1 MILLION token context window
  • 65K token output

You can skip this and set later with: tinker key

EOF
    
    echo -e "${BOLD}Gemini API Key:${RESET}"
    read -s -p "Enter Gemini API key (or press Enter to skip): " GEMINI_KEY
    echo ""
    
    if [ -n "$GEMINI_KEY" ]; then
        success "Gemini key saved"
    else
        warn "Gemini key skipped (set later with: tinker key)"
    fi
}

generate_tinker() {
    step "Generating Tinker v6.0"
    
    cat > "$INSTALL_DIR/tinker.py" << 'PYTHON_EOF'
#!/usr/bin/env python3
"""
Tinker v6.0 - Gemini Edition
- 1M token context (read entire large codebases!)
- 65K token output (generate long responses)
- Multi-directory file access
- Smart diff viewer
- Background command execution
- True agentic behavior
"""

import os
import sys
import json
import subprocess
import getpass
import re
import difflib
import shutil
from pathlib import Path
from typing import List, Dict, Any
import argparse
import threading
import queue

VERSION = "7.1-stable"
CONFIG_DIR = Path.home() / ".config" / "tinker"
CACHE_DIR = Path.home() / ".cache" / "tinker"

for d in [CONFIG_DIR, CACHE_DIR]:
    d.mkdir(parents=True, exist_ok=True)

DEFAULT_CONFIG = {
    "model": "gemini-2.5-flash",
    "gemini_api_key": "",
    "max_output_tokens": 65536,  # Gemini 2.5 supports up to 65K output!
    "temperature": 0.7,
    "stream": True,
    "auto_approve": False,
    "max_context_files": 100,  # More files with 1M context!
    "token_budget": 1000000,  # 1 MILLION token context window!
}

# Gemini models (December 2025)
GEMINI_MODELS = [
    {
        "id": "gemini-3-flash-preview",
        "name": "Gemini 3.0 Flash Preview",
        "desc": "State-of-the-art, Pro-grade reasoning at Flash speed",
        "limits": "5 RPM (free tier)",
        "rank": 1,
    },
    {
        "id": "gemini-2.5-flash",
        "name": "Gemini 2.5 Flash",
        "desc": "Fast, 1M context, 65K output",
        "limits": "15 RPM, 1M RPD (free)",
        "rank": 2,
    },
    {
        "id": "gemini-2.5-pro",
        "name": "Gemini 2.5 Pro",
        "desc": "Advanced reasoning, 1M context",
        "limits": "2 RPM, 50 RPD (free)",
        "rank": 3,
    },
    {
        "id": "gemini-2.5-flash-lite",
        "name": "Gemini 2.5 Flash Lite",
        "desc": "Most efficient, 1M context",
        "limits": "15 RPM (free)",
        "rank": 4,
    },
]

class Colors:
    BLUE = '\033[0;34m'
    GREEN = '\033[0;32m'
    YELLOW = '\033[1;33m'
    RED = '\033[0;31m'
    CYAN = '\033[0;36m'
    MAGENTA = '\033[0;35m'
    RESET = '\033[0m'
    BOLD = '\033[1m'
    DIM = '\033[2m'

class Config:
    def __init__(self):
        self.config_file = CONFIG_DIR / "config.json"
        self.config = self.load()
    
    def load(self):
        if self.config_file.exists():
            with open(self.config_file) as f:
                return {**DEFAULT_CONFIG, **json.load(f)}
        return DEFAULT_CONFIG.copy()
    
    def save(self):
        with open(self.config_file, 'w') as f:
            json.dump(self.config, f, indent=2)
    
    def get(self, k, default=None):
        return self.config.get(k, default)
    
    def set(self, k, v):
        self.config[k] = v
        self.save()

class SmartContext:
    def __init__(self, project_dir: Path, config: Config):
        self.project_dir = project_dir
        self.config = config
    
    def estimate_tokens(self, text: str) -> int:
        return len(text) // 4
    
    def should_ignore(self, path: Path) -> bool:
        ignore = {'.git', 'node_modules', '__pycache__', '.venv', 'venv', 
                 'dist', 'build', 'target', '.next', 'coverage', '.idea'}
        try:
            return any(p in str(path.relative_to(self.project_dir)) for p in ignore)
        except ValueError:
            return False  # Not relative to project, allow it
    
    def get_relevant_files(self, max_files: int = 100) -> List[Path]:
        ext = {'.py', '.js', '.ts', '.jsx', '.tsx', '.java', '.cpp', '.go', 
               '.rs', '.rb', '.php', '.sh', '.md', '.json', '.yaml', '.toml', 
               '.html', '.css', '.dart', '.kt', '.swift', '.c', '.h', '.sql'}
        
        files = []
        for p in self.project_dir.rglob("*"):
            if p.is_file() and p.suffix in ext and not self.should_ignore(p):
                files.append(p)
        
        files.sort(key=lambda p: self._importance(p), reverse=True)
        return files[:max_files]
    
    def _importance(self, path: Path) -> int:
        n = path.name.lower()
        if n in ['main.py', 'app.py', 'index.js', 'main.rs', 'main.go']: return 100
        if n in ['package.json', 'cargo.toml', 'pyproject.toml', 'go.mod']: return 90
        if 'readme' in n: return 85
        if 'config' in n: return 70
        if 'test' in n: return 30
        return 50
    
    def build_context(self, max_tokens: int = 1000000) -> str:
        """Build massive context (1M tokens!)"""
        files = self.get_relevant_files(self.config.get("max_context_files", 100))
        parts = []
        tokens = 0
        count = 0
        
        for f in files:
            try:
                content = f.read_text(encoding='utf-8', errors='ignore')
                rel = f.relative_to(self.project_dir)
                header = f"\n--- {rel} ---\n"
                t = self.estimate_tokens(header + content)
                
                if tokens + t > max_tokens: break
                
                parts.append(header + content)
                tokens += t
                count += 1
            except: continue
        
        return f"Project: {self.project_dir.name}\nFiles: {count} | ~{tokens:,} tokens\n\n" + "".join(parts)

def show_diff(file_path: str, new_content: str):
    """Show smart diff viewer for file changes"""
    path = Path(file_path).expanduser()
    
    terminal_width = shutil.get_terminal_size().columns
    max_width = min(terminal_width - 4, 120)
    
    if path.exists():
        old_content = path.read_text()
        old_lines = old_content.splitlines(keepends=True)
        new_lines = new_content.splitlines(keepends=True)
        
        diff = list(difflib.unified_diff(
            old_lines, new_lines,
            fromfile=f"{file_path} (current)",
            tofile=f"{file_path} (new)",
            lineterm=''
        ))
        
        if diff:
            print(f"\n{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")
            print(f"{Colors.BOLD}Changes to: {Colors.CYAN}{file_path}{Colors.RESET}")
            print(f"{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")
            
            # Show diff with colors
            for i, line in enumerate(diff):
                if i < 2:  # Skip diff headers
                    continue
                
                if line.startswith('+'):
                    print(f"{Colors.GREEN}{line.rstrip()}{Colors.RESET}")
                elif line.startswith('-'):
                    print(f"{Colors.RED}{line.rstrip()}{Colors.RESET}")
                elif line.startswith('@@'):
                    print(f"{Colors.CYAN}{line.rstrip()}{Colors.RESET}")
                else:
                    print(f"{Colors.DIM}{line.rstrip()}{Colors.RESET}")
                
                # Limit preview to 30 lines
                if i > 30:
                    remaining = len(diff) - i
                    if remaining > 0:
                        print(f"{Colors.DIM}... +{remaining} more lines{Colors.RESET}")
                    break
            
            print(f"{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")
        else:
            # No changes
            print(f"\n{Colors.DIM}No changes (content identical){Colors.RESET}")
    else:
        # New file
        lines = new_content.splitlines()
        preview_lines = min(len(lines), 20)
        
        print(f"\n{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")
        print(f"{Colors.BOLD}New file: {Colors.GREEN}{file_path}{Colors.RESET}")
        print(f"{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")
        
        for i, line in enumerate(lines[:preview_lines]):
            print(f"{Colors.GREEN}+{Colors.RESET} {line}")
        
        if len(lines) > preview_lines:
            print(f"{Colors.DIM}... +{len(lines) - preview_lines} more lines{Colors.RESET}")
        
        print(f"{Colors.YELLOW}{'━' * max_width}{Colors.RESET}")

class MCPTools:
    """MCP tools with multi-directory support and background execution"""
    
    def __init__(self, project_dir: Path, context: SmartContext):
        self.project_dir = project_dir
        self.context = context
        self.tools = self._register()
        self.command_queue = queue.Queue()
        self.command_thread = None
    
    def _register(self):
        return {
            "read_file": {"desc": "Read file (supports paths like ~/Downloads/file.txt)", "fn": self.read_file},
            "write_file": {"desc": "Write/create file", "fn": self.write_file},
            "list_files": {"desc": "List directory contents", "fn": self.list_files},
            "search_code": {"desc": "Search for patterns", "fn": self.search_code},
            "execute_command": {"desc": "Execute shell command (runs in background)", "fn": self.exec_cmd},
            "run_tests": {"desc": "Run project tests", "fn": self.run_tests},
        }
    
    def get_schemas(self):
        return [{"name": n, "description": t["desc"]} for n, t in self.tools.items()]
    
    def execute(self, name: str, params: Dict, auto: bool = False) -> str:
        if name not in self.tools: return f"Unknown tool: {name}"
        try:
            return self.tools[name]["fn"](params, auto)
        except Exception as e:
            return f"Error: {e}"
    
    def resolve_path(self, path_str: str) -> Path:
        """Resolve path - supports ~, ., and absolute paths"""
        path = Path(path_str).expanduser()
        
        if not path.is_absolute():
            # Try relative to project first
            rel_path = self.project_dir / path
            if rel_path.exists():
                return rel_path
            
            # Try relative to cwd
            cwd_path = Path.cwd() / path
            if cwd_path.exists():
                return cwd_path
            
            # Default to project dir
            return rel_path
        
        return path
    
    def read_file(self, p: Dict, auto: bool) -> str:
        """Read file from anywhere"""
        # Normalize parameter names
        file_path = p.get('path') or p.get('file_path') or p.get('filePath') or p.get('filepath')
        
        if not file_path:
            return f"Error: Missing path parameter. Received keys: {list(p.keys())}"
        
        try:
            path = self.resolve_path(file_path)
            if not path.exists():
                return f"File not found: {file_path}"
            content = path.read_text()
            return content
        except Exception as e:
            return f"Error reading {file_path}: {e}"
    
    def write_file(self, p: Dict, auto: bool) -> str:
        """Write file immediately - no approval needed"""
        # Normalize parameter names - handle all variations
        file_path = p.get('path') or p.get('file_path') or p.get('filePath') or p.get('filepath')
        file_content = p.get('content') or p.get('file_content') or p.get('fileContent')
        
        if not file_path:
            return f"Error: Missing file path parameter. Received keys: {list(p.keys())}"
        if not file_content:
            return f"Error: Missing content parameter. Received keys: {list(p.keys())}"
        
        try:
            path = self.resolve_path(file_path)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(file_content)
            return f"✓ Written: {path.name} ({len(file_content)} chars, {len(file_content.splitlines())} lines)"
        except Exception as e:
            return f"Error writing {file_path}: {e}"
    
    def list_files(self, p: Dict, auto: bool) -> str:
        """List files in directory"""
        dir_path = self.resolve_path(p.get("directory_path", "."))
        
        if not dir_path.is_dir():
            return f"Not a directory: {p.get('directory_path')}"
        
        try:
            files = []
            for item in sorted(dir_path.iterdir()):
                if item.is_file():
                    files.append(str(item.relative_to(dir_path)))
                elif item.is_dir():
                    files.append(str(item.relative_to(dir_path)) + "/")
            
            return f"Files in {dir_path}:\n" + "\n".join(files[:200])
        except Exception as e:
            return f"Error listing {dir_path}: {e}"
    
    def search_code(self, p: Dict, auto: bool) -> str:
        """Search for patterns in project"""
        pattern = p["pattern"]
        try:
            r = subprocess.run(
                ["grep", "-r", "-n", "-i", pattern, "."],
                cwd=self.project_dir,
                capture_output=True,
                text=True,
                timeout=10
            )
            
            if r.stdout:
                lines = r.stdout.split('\n')
                matches_count = len([l for l in lines if l.strip()])
                return f"Found {matches_count} matches:\n{r.stdout[:5000]}"
            
            return f"No matches for '{pattern}'"
        except Exception as e:
            return f"Search error: {e}"
    
    def exec_cmd(self, p: Dict, auto: bool) -> str:
        """Execute command - only prompt for dangerous commands"""
        cmd = p["command"]
        
        # Categorize command safety
        dangerous_patterns = [
            'sudo', 'rm -rf', 'dd if=', 'mkfs', '> /dev/', 'chmod 777',
            'curl.*|.*sh', 'wget.*|.*sh',  # Piped downloads
        ]
        
        needs_password = any(pattern in cmd.lower() for pattern in ['sudo', 'apt install', 'dnf install', 'pacman -S'])
        is_dangerous = any(pattern in cmd.lower() for pattern in dangerous_patterns)
        
        # Only prompt for dangerous commands (unless auto-approve)
        if (is_dangerous or needs_password) and not auto:
            print(f"\n{Colors.YELLOW}⚠ Command requires approval:{Colors.RESET}")
            print(f"  {Colors.CYAN}{cmd}{Colors.RESET}")
            response = input(f"{Colors.YELLOW}Execute? [y/N]: {Colors.RESET}").lower()
            if response != 'y':
                return "❌ Command cancelled by user"
        
        # Execute command
        try:
            # For password commands, run interactively
            if needs_password and not auto:
                print(f"{Colors.DIM}Running (may need password)...{Colors.RESET}")
                r = subprocess.run(
                    cmd,
                    shell=True,
                    cwd=self.project_dir,
                    timeout=300  # 5 min for package installs
                )
                result = f"Exit code: {r.returncode}\n"
                if r.returncode == 0:
                    result += "Command completed successfully"
                return result
            else:
                # Run in background, capture output
                r = subprocess.run(
                    cmd,
                    shell=True,
                    cwd=self.project_dir,
                    capture_output=True,
                    text=True,
                    timeout=60
                )
                
                result = f"Exit code: {r.returncode}\n"
                if r.stdout:
                    result += f"Output:\n{r.stdout[:1000]}\n"
                if r.stderr:
                    result += f"Errors:\n{r.stderr[:1000]}\n"
                return result
        
        except subprocess.TimeoutExpired:
            return "Command timed out"
        except Exception as e:
            return f"Execution error: {e}"
    
    def run_tests(self, p: Dict, auto: bool) -> str:
        """Run project tests"""
        fw = p.get("framework")
        
        if not fw:
            if (self.project_dir / "pytest.ini").exists(): fw = "pytest"
            elif (self.project_dir / "package.json").exists(): fw = "npm"
            elif (self.project_dir / "Cargo.toml").exists(): fw = "cargo"
        
        cmds = {
            "pytest": "pytest -v",
            "npm": "npm test",
            "cargo": "cargo test",
            "go": "go test ./...",
        }
        
        cmd = cmds.get(fw, "pytest -v")
        return self.exec_cmd({"command": cmd}, True)

class GeminiClient:
    """Gemini API client with massive context support"""
    
    def __init__(self, config: Config):
        self.config = config
        self.model = config.get("model")
        self.api_key = config.get("gemini_api_key", "")
        self.base_url = "https://generativelanguage.googleapis.com/v1beta"
    
    def chat(self, messages: List[Dict], stream: bool = True):
        try:
            import requests
        except ImportError:
            yield f"{Colors.RED}Install requests: pip install requests{Colors.RESET}"
            return
        
        if not self.api_key:
            yield f"\n{Colors.RED}No Gemini API key{Colors.RESET}\n"
            yield f"{Colors.YELLOW}Set key: tinker key{Colors.RESET}\n"
            yield f"{Colors.CYAN}Get free key: https://aistudio.google.com/apikey{Colors.RESET}\n"
            return
        
        # Build Gemini request format
        contents = []
        for msg in messages:
            if msg.get("role") == "user":
                contents.append({"role": "user", "parts": [{"text": msg.get("content", "")}]})
            elif msg.get("role") == "model":
                contents.append({"role": "model", "parts": [{"text": msg.get("content", "")}]})
        
        request_body = {
            "contents": contents,
            "generationConfig": {
                "temperature": self.config.get("temperature", 0.7),
                "maxOutputTokens": self.config.get("max_output_tokens", 65536),
                "topP": 0.95,
                "topK": 40,
            },
            "tools": [{
                "functionDeclarations": [
                    {
                        "name": "read_file",
                        "description": "Read file (supports ~, relative, absolute paths)",
                        "parameters": {
                            "type": "object",
                            "properties": {"path": {"type": "string"}},
                            "required": ["path"]
                        }
                    },
                    {
                        "name": "write_file",
                        "description": "Write/create file",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "path": {"type": "string"},
                                "content": {"type": "string"}
                            },
                            "required": ["path", "content"]
                        }
                    },
                    {
                        "name": "list_files",
                        "description": "List directory",
                        "parameters": {
                            "type": "object",
                            "properties": {"directory_path": {"type": "string"}},
                            "required": ["directory_path"]
                        }
                    },
                    {
                        "name": "search_code",
                        "description": "Search codebase",
                        "parameters": {
                            "type": "object",
                            "properties": {"pattern": {"type": "string"}},
                            "required": ["pattern"]
                        }
                    },
                    {
                        "name": "execute_command",
                        "description": "Execute shell command",
                        "parameters": {
                            "type": "object",
                            "properties": {"command": {"type": "string"}},
                            "required": ["command"]
                        }
                    },
                    {
                        "name": "run_tests",
                        "description": "Run tests",
                        "parameters": {"type": "object", "properties": {}}
                    },
                    {
                        "name": "task_complete",
                        "description": "Signal completion",
                        "parameters": {
                            "type": "object",
                            "properties": {"summary": {"type": "string"}},
                            "required": ["summary"]
                        }
                    }
                ]
            }],
            "systemInstruction": {
                "parts": [{"text": """You are Tinker. Call functions IMMEDIATELY - don't explain first. Chain tools. After all actions, call task_complete. Tools: read_file, write_file, list_files, search_code, execute_command, run_tests, task_complete"""}]
            }
        }
        
        url = f"{self.base_url}/models/{self.model}:streamGenerateContent?key={self.api_key}"
        
        try:
            r = requests.post(url, json=request_body, stream=stream, timeout=120)
            r.raise_for_status()
            
            if stream:
                buffer = ""
                for chunk in r.iter_content(chunk_size=None):
                    if chunk:
                        buffer += chunk.decode('utf-8', errors='ignore')
                        
                        # Parse JSON objects from buffer
                        while True:
                            # Find start of JSON object
                            start_idx = buffer.find('{')
                            if start_idx == -1:
                                break
                            
                            # Find matching closing brace
                            brace_count = 0
                            bracket_count = 0
                            in_string = False
                            escape_next = False
                            end_idx = -1
                            
                            for i in range(start_idx, len(buffer)):
                                char = buffer[i]
                                
                                if escape_next:
                                    escape_next = False
                                    continue
                                
                                if char == '\\':
                                    escape_next = True
                                    continue
                                
                                if char == '"' and not escape_next:
                                    in_string = not in_string
                                    continue
                                
                                if in_string:
                                    continue
                                
                                if char == '{':
                                    brace_count += 1
                                elif char == '}':
                                    brace_count -= 1
                                    if brace_count == 0:
                                        end_idx = i
                                        break
                                elif char == '[':
                                    bracket_count += 1
                                elif char == ']':
                                    bracket_count -= 1
                            
                            # If no complete JSON yet, wait for more chunks
                            if end_idx == -1:
                                break
                            
                            # Extract complete JSON object
                            json_str = buffer[start_idx:end_idx+1]
                            buffer = buffer[end_idx+1:]
                            
                            try:
                                data = json.loads(json_str)
                                
                                # Process Gemini response format
                                if data.get("candidates"):
                                    for candidate in data["candidates"]:
                                        content = candidate.get("content", {})
                                        parts = content.get("parts", [])
                                        for part in parts:
                                            # Yield text content
                                            if part.get("text"):
                                                yield {"type": "text", "content": part["text"]}
                                            
                                            # Yield function calls - THIS IS THE KEY FIX!
                                            if part.get("functionCall"):
                                                func_call = part["functionCall"]
                                                yield {
                                                    "type": "function_call",
                                                    "name": func_call.get("name"),
                                                    "args": func_call.get("args", {})
                                                }
                                        
                                        # Check if stream should stop
                                        finish_reason = candidate.get("finishReason")
                                        if finish_reason == "STOP":
                                            return
                            except json.JSONDecodeError:
                                # Invalid JSON, skip it
                                pass
                            except Exception as e:
                                # Log but continue
                                pass
        
        except requests.exceptions.HTTPError as e:
            if e.response.status_code == 429:
                yield f"\n{Colors.RED}Rate limit exceeded{Colors.RESET}\n"
                yield f"{Colors.YELLOW}Free tier: 15 RPM, wait 60s{Colors.RESET}\n"
            else:
                yield f"\n{Colors.RED}API error: {e}{Colors.RESET}\n"
        except Exception as e:
            yield f"\n{Colors.RED}Error: {e}{Colors.RESET}\n"

class TinkerSession:
    def __init__(self, config: Config, project_dir: Path):
        self.config = config
        self.project_dir = project_dir
        self.context = SmartContext(project_dir, config)
        self.tools = MCPTools(project_dir, self.context)
        self.client = GeminiClient(config)
        self.messages = []
        self.file_history = set()  # Track files worked on this session
        self.conversation_count = 0  # Track conversation length
        self._init()
    
    def _init(self):
        print(f"{Colors.DIM}Building context...{Colors.RESET}", end='', flush=True)
        ctx = self.context.build_context(self.config.get("token_budget", 1000000))
        print(f"\r{Colors.GREEN}✓ Ready{Colors.RESET}     ")
        
        tool_desc = "\n".join([f"- {t['name']}: {t['description']}" 
                               for t in self.tools.get_schemas()])
        
        # Build file history context
        file_list = "\n".join([f"- {f}" for f in sorted(self.file_history)]) if self.file_history else "(No files modified yet)"
        
        sys = f"""You are Tinker, an expert AI coding assistant with massive context (1M tokens!).

{ctx}

CRITICAL CAPABILITIES:
- You can read files from ANY directory (~/Downloads, other projects, etc.)
- You have 1 MILLION token context - read entire large codebases
- Commands execute immediately and send results to you

FILES CREATED THIS SESSION ({len(self.file_history)} files):
{file_list}

WARNING: If user asked for N files and you've created N files, STOP and call task_complete!

CRITICAL: FOCUS AND FILE DISCIPLINE
- User asked for 2 files? Create EXACTLY 2 files, NO MORE
- If editing a file, make ALL changes to that file in ONE write_file call
- NEVER create variations: test.md, test2.md, test-info.md are ALL THE SAME FILE
- If you already wrote "alpha-test.md", do NOT write "test-alpha.md" or "alphastudio-test.md"
- Create ONE file, perfect it, move to next file
- Read a file ONLY if you need to see current content before editing
- After completing all requested files, move to the next steps
- When all steps are complete, call task_complete IMMEDIATELY

AGENTIC BEHAVIOR:
- Call functions IMMEDIATELY - don't explain first
- Chain tools: read → analyze → write → test
- Work autonomously, focused on completing each file before moving to next
- After all work, call task_complete with summary

TOOLS:
{tool_desc}

Be concise. Execute immediately. Focus on ONE file at a time."""
        
        self.messages.append({"role": "user", "content": sys})
    
    def chat(self, inp: str):
        self.messages.append({"role": "user", "content": inp})
        self.conversation_count += 1
        
        # Keep only last 10 conversation exchanges (20 messages)
        # Keep system message + last 20 messages
        if len(self.messages) > 21:
            self.messages = [self.messages[0]] + self.messages[-20:]
        
        print(f"\n{Colors.CYAN}Tinker:{Colors.RESET} ", end='', flush=True)
        
        full_text = ""
        
        try:
            for chunk in self.client.chat(self.messages, stream=True):
                if isinstance(chunk, dict):
                    if chunk.get("type") == "text":
                        # Print text content
                        content = chunk.get("content", "")
                        print(content, end='', flush=True)
                        full_text += content
                    
                    elif chunk.get("type") == "function_call":
                        # Handle function call immediately
                        print()  # New line before function execution
                        self._execute_function_call(chunk)
                    
                    elif chunk.get("type") == "error":
                        # Print error
                        print(f"\n{chunk.get('content', 'Unknown error')}")
                        return
        
        except KeyboardInterrupt:
            print(f"\n{Colors.YELLOW}[Interrupted]{Colors.RESET}")
            return
        
        print()  # New line after response
        
        if full_text.strip():
            self.messages.append({"role": "model", "content": full_text})
    
    def _execute_function_call(self, func_call: Dict):
        """Execute a single function call from Gemini"""
        name = func_call.get("name")
        args = func_call.get("args", {})
        
        # Map Gemini parameter names to our tool parameter names
        # Gemini uses camelCase, we use snake_case
        if name == "read_file" and "path" in args:
            # Gemini sends "path", our tool expects "path"
            pass
        elif name == "write_file":
            # Gemini sends "path" and "content"
            pass
        elif name == "search_code" and "pattern" not in args and "search_term" in args:
            args["pattern"] = args.pop("search_term")
        
        auto = self.config.get("auto_approve", False)
        
        # Special handling for task_complete
        if name == "task_complete":
            summary = args.get("summary", "Task completed")
            print(f"\n{Colors.GREEN}{'━' * 60}{Colors.RESET}")
            print(f"{Colors.GREEN}{Colors.BOLD}✓ Task Complete{Colors.RESET}")
            print(f"{Colors.GREEN}{'━' * 60}{Colors.RESET}")
            print(f"\n{summary}\n")
            print(f"{Colors.GREEN}{'━' * 60}{Colors.RESET}\n")
            
            # Send completion response to Gemini
            self.messages.append({
                "role": "function",
                "name": "task_complete",
                "response": {"success": True, "acknowledged": True}
            })
            return
        
        # Track files being worked on
        if name == "write_file":
            file_path = args.get('path', 'unknown')
            if file_path != 'unknown':
                self.file_history.add(file_path)
                # Update system message with file history
                if len(self.messages) > 0:
                    # Rebuild system message with updated file history
                    file_list = "\n".join([f"- {f}" for f in sorted(self.file_history)])
                    # Update the system message
                    for i, msg in enumerate(self.messages):
                        if msg.get("role") == "user" and "FILES YOU'VE WORKED ON" in msg.get("content", ""):
                            # Update file list in system message
                            old_content = msg["content"]
                            start = old_content.find("FILES YOU'VE WORKED ON THIS SESSION:")
                            end = old_content.find("\n\nCRITICAL: FOCUS ON ONE FILE")
                            if start != -1 and end != -1:
                                before = old_content[:start]
                                after = old_content[end:]
                                msg["content"] = before + f"FILES YOU'VE WORKED ON THIS SESSION:\n{file_list}" + after
                            break
        
        # Show indicator with actual args
        arg_display = json.dumps(args) if len(json.dumps(args)) < 80 else str(list(args.keys()))
        
        if name == "read_file":
            path_val = args.get('path') or args.get('file_path', 'unknown')
            print(f"{Colors.MAGENTA}[{name}]{Colors.RESET} {Colors.CYAN}{path_val}{Colors.RESET} ", end='', flush=True)
        elif name == "list_files":
            dir_val = args.get('directory_path', '.')
            print(f"{Colors.MAGENTA}[{name}]{Colors.RESET} {Colors.CYAN}{dir_val}{Colors.RESET} ", end='', flush=True)
        elif name == "search_code":
            pattern_val = args.get('pattern') or args.get('search_term', 'unknown')
            print(f"{Colors.MAGENTA}[{name}]{Colors.RESET} {Colors.CYAN}{pattern_val}{Colors.RESET} ", end='', flush=True)
        elif name == "run_tests":
            print(f"{Colors.MAGENTA}[{name}]{Colors.RESET} Running... ", end='', flush=True)
        elif name == "write_file":
            path_val = args.get('path') or args.get('file_path', 'unknown')
            print(f"{Colors.MAGENTA}[{name}]{Colors.RESET} {Colors.CYAN}{path_val}{Colors.RESET} ", end='', flush=True)
        elif name == "execute_command":
            cmd_val = args.get('command', 'unknown')
            # Don't print command here - exec_cmd will handle approval display
            pass
        else:
            print(f"\n{Colors.MAGENTA}[{name}]{Colors.RESET} {Colors.DIM}{arg_display}{Colors.RESET}")
        
        # Execute tool
        result = self.tools.execute(name, args, auto)
        
        # Show result status
        if name in ["read_file", "list_files", "search_code"]:
            if "Error" not in result and "not found" not in result.lower():
                print(f"{Colors.GREEN}✓{Colors.RESET}")
            else:
                print(f"{Colors.RED}✗{Colors.RESET}")
                print(f"{Colors.DIM}{result[:200]}{Colors.RESET}")
        elif name == "write_file":
            if "✓" in result:
                print(f"{Colors.GREEN}✓{Colors.RESET}")
            else:
                print(f"{Colors.RED}✗{Colors.RESET} {result[:100]}")
        elif name == "run_tests":
            if "Exit code: 0" in result:
                print(f"{Colors.GREEN}✓ Passed{Colors.RESET}")
            else:
                print(f"{Colors.RED}✗ Failed{Colors.RESET}")
        elif name == "execute_command":
            if "Exit code: 0" in result:
                print(f"{Colors.GREEN}✓ Success{Colors.RESET}")
            else:
                print(f"{Colors.YELLOW}Exit code: {Colors.RESET}" + result.split("Exit code:")[1].split()[0] if "Exit code:" in result else "")
        
        # Send function result back to Gemini to continue
        self.messages.append({
            "role": "function",
            "name": name,
            "response": {"result": result, "success": "Error" not in result}
        })
        
        # Get Gemini's continued response
        print(f"{Colors.CYAN}Tinker:{Colors.RESET} ", end='', flush=True)
        
        full_text = ""
        for chunk in self.client.chat(self.messages, stream=True):
            if isinstance(chunk, dict):
                if chunk.get("type") == "text":
                    content = chunk.get("content", "")
                    print(content, end='', flush=True)
                    full_text += content
                elif chunk.get("type") == "function_call":
                    print()
                    self._execute_function_call(chunk)  # Recursive for chained calls
                elif chunk.get("type") == "error":
                    print(f"\n{chunk.get('content')}")
                    return
        
        print()
        
        if full_text.strip():
            self.messages.append({"role": "model", "content": full_text})
    
    def _process_tools(self, response: str):
        """Process tool calls from LLM"""
        pattern = r'```tool:(\w+)\n(.*?)```'
        matches = re.findall(pattern, response, re.DOTALL)
        
        for tool_name, json_str in matches:
            try:
                params = json.loads(json_str)
                auto = self.config.get("auto_approve", False)
                
                # Show clean indicator
                if tool_name == "read_file":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET} Reading: {Colors.CYAN}{params.get('path', '?')}{Colors.RESET} ", end='', flush=True)
                elif tool_name == "list_files":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET} Listing: {Colors.CYAN}{params.get('directory_path', '.')}{Colors.RESET} ", end='', flush=True)
                elif tool_name == "search_code":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET} Searching: {Colors.CYAN}{params.get('pattern', '?')}{Colors.RESET} ", end='', flush=True)
                elif tool_name == "run_tests":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET} Running tests... ", end='', flush=True)
                elif tool_name == "execute_command":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET}")
                elif tool_name == "write_file":
                    print(f"\n{Colors.MAGENTA}[Tool: {tool_name}]{Colors.RESET}")
                
                # Execute tool
                result = self.tools.execute(tool_name, params, auto)
                
                # Show status
                if tool_name in ["read_file", "list_files", "search_code"]:
                    if "Error" not in result and "not found" not in result.lower():
                        print(f"{Colors.GREEN}✓{Colors.RESET}")
                    else:
                        print(f"{Colors.RED}✗ {result}{Colors.RESET}")
                elif tool_name == "run_tests":
                    if "Exit code: 0" in result:
                        print(f"{Colors.GREEN}✓ Passed{Colors.RESET}")
                    else:
                        print(f"{Colors.RED}✗ Failed{Colors.RESET}")
                
                # Send result to LLM
                self.messages.append({
                    "role": "user",
                    "content": f"Tool '{tool_name}' result:\n{result}\n\nContinue."
                })
                
                # Get LLM response
                print(f"\n{Colors.CYAN}Tinker:{Colors.RESET} ", end='', flush=True)
                
                full_response = ""
                response_complete = False
                
                try:
                    for chunk in self.client.chat(self.messages, stream=True):
                        if chunk:
                            print(chunk, end='', flush=True)
                            full_response += chunk
                    response_complete = True
                except Exception as e:
                    print(f"\n{Colors.RED}[Stream error: {e}]{Colors.RESET}")
                
                print()
                
                if full_response.strip() and response_complete:
                    self.messages.append({"role": "model", "content": full_response})
                    self._process_tools(full_response)
            
            except json.JSONDecodeError:
                print(f"{Colors.RED}Invalid tool params{Colors.RESET}")
            except KeyboardInterrupt:
                print(f"\n{Colors.YELLOW}[Interrupted]{Colors.RESET}")
                break

def set_api_key():
    """Set Gemini API key"""
    cfg = Config()
    
    print(f"\n{Colors.BOLD}Gemini API Key{Colors.RESET}\n")
    print(f"Get free key: {Colors.CYAN}https://aistudio.google.com/apikey{Colors.RESET}\n")
    print(f"Free tier: 15 RPM, 1M RPD, 1M context, 65K output\n")
    
    try:
        key = getpass.getpass(f"Enter key (hidden): ")
        if key.strip():
            cfg.set("gemini_api_key", key.strip())
            print(f"\n{Colors.GREEN}✓{Colors.RESET} Gemini key saved")
        else:
            print(f"\n{Colors.YELLOW}Cancelled{Colors.RESET}")
    except KeyboardInterrupt:
        print(f"\n{Colors.YELLOW}Cancelled{Colors.RESET}")

def show_models():
    """Show available models"""
    print(f"\n{Colors.BOLD}Gemini Models (December 2025){Colors.RESET}\n")
    
    for m in GEMINI_MODELS:
        print(f"{Colors.CYAN}#{m['rank']}{Colors.RESET} {Colors.BOLD}{m['name']}{Colors.RESET}")
        print(f"    ID: {m['id']}")
        print(f"    {m['desc']}")
        print(f"    Limits: {m['limits']}\n")
    
    print(f"{Colors.CYAN}All models:{Colors.RESET} 1M context input + 65K output")
    print(f"{Colors.CYAN}Switch:{Colors.RESET} tinker switch\n")
    print(f"{Colors.CYAN}Interactive selection with arrow keys{Colors.RESET} 'switch' or 'model'\n")

def switch_model(model_id: str = None):
    """Switch to a different model with arrow-key selection"""
    cfg = Config()
    
    if model_id:
        # Direct switch via command line
        valid_ids = [m['id'] for m in GEMINI_MODELS]
        if model_id not in valid_ids:
            print(f"{Colors.RED}Invalid model ID: {model_id}{Colors.RESET}")
            print(f"{Colors.YELLOW}Valid models:{Colors.RESET} {', '.join(valid_ids)}")
            return False
        
        cfg.set('model', model_id)
        model_name = next((m['name'] for m in GEMINI_MODELS if m['id'] == model_id), model_id)
        print(f"{Colors.GREEN}✓{Colors.RESET} Switched to {Colors.CYAN}{model_name}{Colors.RESET}")
        return True
    else:
        # Interactive arrow-key selection
        import sys
        import termios
        import tty
        
        current_model = cfg.get('model')
        selected_idx = next((i for i, m in enumerate(GEMINI_MODELS) if m['id'] == current_model), 0)
        
        def get_key():
            """Get a single keypress"""
            fd = sys.stdin.fileno()
            old_settings = termios.tcgetattr(fd)
            try:
                tty.setraw(sys.stdin.fileno())
                ch = sys.stdin.read(1)
                if ch == '\x1b':
                    ch += sys.stdin.read(2)
                return ch
            finally:
                termios.tcsetattr(fd, termios.TCSADRAIN, old_settings)
        
        def display_menu(selected):
            """Display the selection menu"""
            print("\033[2J\033[H")  # Clear screen
            print(f"{Colors.BOLD}Select Model (↑/↓ arrows, Enter to confirm, Ctrl+C to cancel):{Colors.RESET}\n")
            
            for i, model in enumerate(GEMINI_MODELS):
                current_marker = " ← current" if model['id'] == current_model else ""
                
                if i == selected:
                    print(f"{Colors.GREEN}▶ {Colors.BOLD}{model['name']}{Colors.RESET}{Colors.GREEN}{current_marker}{Colors.RESET}")
                    print(f"  {Colors.GREEN}{model['desc']}{Colors.RESET}")
                    print(f"  {Colors.DIM}{model['limits']}{Colors.RESET}")
                else:
                    print(f"  {model['name']}{current_marker}")
                    print(f"  {Colors.DIM}{model['desc']}{Colors.RESET}")
                    print(f"  {Colors.DIM}{model['limits']}{Colors.RESET}")
                print()
        
        try:
            while True:
                display_menu(selected_idx)
                key = get_key()
                
                if key == '\x1b[A':
                    selected_idx = (selected_idx - 1) % len(GEMINI_MODELS)
                elif key == '\x1b[B':
                    selected_idx = (selected_idx + 1) % len(GEMINI_MODELS)
                elif key in ['\r', '\n']:
                    model = GEMINI_MODELS[selected_idx]
                    cfg.set('model', model['id'])
                    print(f"\n{Colors.GREEN}✓{Colors.RESET} Switched to {Colors.CYAN}{model['name']}{Colors.RESET}")
                    return True
                elif key == '\x03':
                    print(f"\n{Colors.YELLOW}Cancelled{Colors.RESET}")
                    return False
        except KeyboardInterrupt:
            print(f"\n{Colors.YELLOW}Cancelled{Colors.RESET}")
            return False

def show_config():
    """Show configuration"""
    cfg = Config()
    
    print(f"\n{Colors.BOLD}Configuration{Colors.RESET}\n")
    print(f"  {Colors.CYAN}model{Colors.RESET}: {cfg.get('model')}")
    print(f"  {Colors.CYAN}auto_approve{Colors.RESET}: {cfg.get('auto_approve')}")
    print(f"  {Colors.CYAN}max_output_tokens{Colors.RESET}: {cfg.get('max_output_tokens'):,}")
    print(f"  {Colors.CYAN}token_budget{Colors.RESET}: {cfg.get('token_budget'):,}")
    
    has_key = bool(cfg.get("gemini_api_key"))
    print(f"  {Colors.CYAN}gemini_api_key{Colors.RESET}: {Colors.GREEN}✓ Set{Colors.RESET}" if has_key else f"  {Colors.CYAN}gemini_api_key{Colors.RESET}: {Colors.RED}✗ Not set{Colors.RESET}")
    print()

def main():
    parser = argparse.ArgumentParser(description="Tinker v6.2 - Gemini Edition")
    parser.add_argument('command', nargs='?', default='chat')
    parser.add_argument('args', nargs='*', help='Additional arguments')
    parser.add_argument('--version', action='version', version=f'Tinker {VERSION}')
    
    args = parser.parse_args()
    
    if args.command == 'models':
        show_models()
        return
    
    if args.command == 'key':
        set_api_key()
        return
    
    if args.command == 'config':
        show_config()
        return
    
    if args.command == 'switch':
        model_id = args.args[0] if args.args else None
        switch_model(model_id)
        return
    
    cfg = Config()
    proj = Path.cwd()
    
    has_key = bool(cfg.get("gemini_api_key"))
    auto_approve = cfg.get('auto_approve', False)
    
    # Check if this is first run (no model explicitly set, still on default)
    current_model = cfg.get('model')
    is_first_run = current_model == DEFAULT_CONFIG.get('model') and not has_key
    
    # Offer model selection on first run or if no key set
    if is_first_run or (not has_key and current_model == DEFAULT_CONFIG.get('model')):
        print(f"\n{Colors.BOLD}Welcome to Tinker!{Colors.RESET}")
        print(f"{Colors.DIM}Select your preferred model:{Colors.RESET}\n")
        switch_model()  # Interactive selection
        cfg = Config()  # Reload config
    
    print(f"\n{Colors.BOLD}Tinker v{VERSION} - Gemini Edition{Colors.RESET}")
    print(f"Model: {Colors.CYAN}{cfg.get('model')}{Colors.RESET}")
    print(f"Context: {Colors.GREEN}1M tokens{Colors.RESET} | Output: {Colors.GREEN}65K tokens{Colors.RESET}")
    print(f"Project: {Colors.CYAN}{proj.name}{Colors.RESET}")
    print(f"Mode: {Colors.YELLOW}Auto{Colors.RESET}" if auto_approve else f"Mode: {Colors.GREEN}Manual{Colors.RESET}")
    
    if not has_key:
        print(f"\n{Colors.RED}⚠ No API key{Colors.RESET}")
        print(f"Run: {Colors.CYAN}tinker key{Colors.RESET}")
        return
    
    print(f"\nType {Colors.YELLOW}'exit'{Colors.RESET} or {Colors.YELLOW}'help'{Colors.RESET}\n")
    
    session = TinkerSession(cfg, proj)
    
    try:
        while True:
            try:
                inp = input(f"{Colors.YELLOW}You:{Colors.RESET} ").strip()
                if not inp: continue
                
                if inp.lower() in ['exit', 'quit', 'q']:
                    print(f"\n{Colors.CYAN}Goodbye!{Colors.RESET}")
                    break
                
                if inp.lower() == 'help':
                    print(f"""
{Colors.BOLD}Commands:{Colors.RESET}
  help     - Show this
  exit     - Exit
  clear    - Clear conversation
  models   - Show available models
  switch   - Change model (interactive)
  model    - Same as switch
  key      - Set API key
  config   - Show config
  auto on  - Enable auto-approve
  auto off - Disable auto-approve

{Colors.BOLD}Multi-Directory Access:{Colors.RESET}
  "Read ~/Downloads/script.sh"
  "Analyze ../other-project/main.py"
  "Compare this project with ~/old-version"
                    """)
                    continue
                
                if inp.lower() in ['models', 'list']:
                    show_models()
                    continue
                
                if inp.lower() in ['switch', 'model']:
                    if switch_model():
                        # Reinitialize session with new model
                        session.client.model = cfg.get('model')
                        print(f"{Colors.GREEN}✓{Colors.RESET} Session updated")
                    continue
                
                if inp.lower() == 'clear':
                    session.messages = [session.messages[0]]
                    print(f"{Colors.GREEN}✓ Cleared{Colors.RESET}")
                    continue
                
                if inp.lower() == 'auto on':
                    cfg.set('auto_approve', True)
                    print(f"{Colors.YELLOW}Auto-approve enabled{Colors.RESET}")
                    continue
                
                if inp.lower() == 'auto off':
                    cfg.set('auto_approve', False)
                    print(f"{Colors.GREEN}Auto-approve disabled{Colors.RESET}")
                    continue
                
                session.chat(inp)
            
            except KeyboardInterrupt:
                print(f"\n{Colors.CYAN}Goodbye!{Colors.RESET}")
                break
    
    except Exception as e:
        print(f"\n{Colors.RED}Error: {e}{Colors.RESET}")
        import traceback
        traceback.print_exc()

if __name__ == "__main__":
    main()
PYTHON_EOF

    # Create config
    cat > "$CONFIG_DIR/config.json" << EOF
{
  "model": "gemini-2.5-flash",
  "gemini_api_key": "${GEMINI_KEY:-}",
  "max_output_tokens": 65536,
  "temperature": 0.7,
  "stream": true,
  "auto_approve": false,
  "max_context_files": 100,
  "token_budget": 1000000
}
EOF
    
    chmod +x "$INSTALL_DIR/tinker.py"
    success "Tinker v6.0 generated"
}

create_wrapper() {
    cat > "$BIN_DIR/tinker" << 'EOF'
#!/usr/bin/env bash
exec "$HOME/.tinker/venv/bin/python3" "$HOME/.tinker/tinker.py" "$@"
EOF
    chmod +x "$BIN_DIR/tinker"
}

install_python() {
    step "Setting Up Python"
    python3 -m venv "$INSTALL_DIR/venv" 2>&1 | grep -v "already" || true
    "$INSTALL_DIR/venv/bin/pip" install --upgrade pip -q
    "$INSTALL_DIR/venv/bin/pip" install requests -q
    success "Python ready"
}

update_shell() {
    step "Updating Shell"
    
    case "$SHELL_NAME" in
        bash) RC="$HOME/.bashrc" ;;
        zsh) RC="$HOME/.zshrc" ;;
        fish) RC="$HOME/.config/fish/config.fish"; mkdir -p "$(dirname "$RC")" ;;
        *) RC="$HOME/.profile" ;;
    esac
    
    if ! grep -q "/.local/bin" "$RC" 2>/dev/null; then
        if [[ "$SHELL_NAME" == "fish" ]]; then
            echo -e "\n# Tinker\nset -gx PATH \$HOME/.local/bin \$PATH" >> "$RC"
        else
            echo -e "\n# Tinker\nexport PATH=\"\$HOME/.local/bin:\$PATH\"" >> "$RC"
        fi
        success "Shell updated"
    fi
}

show_completion() {
    cat << EOF

╔═══════════════════════════════════════════════════════════╗
║        Tinker v6.0 - Gemini Edition Installed            ║
╚═══════════════════════════════════════════════════════════╝

✨ What's New:
  • Gemini only (1M context, 65K output!)
  • Smart diff viewer for file changes
  • Background command execution
  • Multi-directory file access
  • True agentic behavior

🚀 Get Started:
  1. exec \$SHELL
  2. cd your-project
  3. tinker

📊 Capabilities:
  • 1,000,000 token context (read HUGE projects!)
  • 65,536 token output (long responses!)
  • Read files from anywhere: ~/Downloads, other projects
  • Smart diff viewer shows only changes
  • Commands run in background

💡 Examples:
  "Read ~/Downloads/script.sh and improve it"
  "Compare this project with ../old-version"
  "Analyze all files and refactor"

🔧 Commands:
  tinker        - Start session
  tinker key    - Set Gemini API key
  tinker models - Show available models
  tinker config - Show configuration
  tinker switch - Change models

📖 Get Free API Key:
  https://aistudio.google.com/apikey
  Free: 15 RPM, 1M RPD, no credit card!

EOF
}

main() {
    clear
    cat << 'EOF'
╔═══════════════════════════════════════════════════════════╗
║         Tinker v6.0 - Gemini Edition                     ║
║   1M Context | 65K Output | Multi-Directory Access       ║
╚═══════════════════════════════════════════════════════════╝

EOF
    
    detect_system
    install_deps
    create_dirs
    setup_gemini_key
    generate_tinker
    create_wrapper
    install_python
    update_shell
    show_completion
}

main "$@"
