#!/usr/bin/env bash

# Explanation: "set" changes Bash behavior.
# -e: stop the script immediately if a command fails.
# -u: stop if the script tries to use a variable that was never set.
# -o pipefail: make a pipeline fail if any command inside it fails.
set -euo pipefail

# Explanation: $BASH_SOURCE[0] is this script's path.
# dirname removes the filename, cd enters that folder, and pwd prints its
# absolute location. This makes every relative file path work from any folder.
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Explanation: change the shell's working directory to the project folder.
cd "$PROJECT_DIR"

print_error() {
    # Explanation: printf prints formatted text.
    # "$*" joins all arguments into one message.
    # >&2 sends the message to standard error instead of normal output.
    printf '\nError: %s\n' "$*" >&2
}

print_help() {
    # Explanation: cat prints text; <<'EOF' starts a here-document.
    # Bash prints every line until the final EOF, and quotes prevent expansion.
    cat <<'EOF'
Usage: ./Build.sh

Build and start DocPilot using Docker Compose.

The script checks the operating system and tools, creates missing .env files
from their examples, checks required ports and configuration, starts the
backend, frontend, and Redis containers, and verifies their health.
EOF
}

check_os() {
    local os_name
    os_name="$(uname -s)"

    case "$os_name" in
        Linux*)
            echo "Detected operating system: Linux"
            ;;
        Darwin*)
            echo "Detected operating system: macOS"
            ;;
        MINGW*|MSYS*|CYGWIN*)
            echo "Detected operating system: Windows"
            ;;
        *)
            print_error "Unsupported operating system: $os_name"
            exit 1
            ;;
    esac
}


check_dependencies() {
    # Caption: Make sure Docker, Docker Compose, and curl are available.
    local missing=0

    local tool

    # Explanation: for loops through docker and curl.
    for tool in docker curl; do
        # Explanation: command -v asks whether a program can be found.
        # >/dev/null discards normal output, and 2>&1 redirects errors too.
        # ! reverses the result, so this block runs when the tool is missing.
        if ! command -v "$tool" >/dev/null 2>&1; then
            print_error "Required command '$tool' is not installed."
            # Explanation: change the variable to 1 ("at least one tool is missing").
            missing=1
        fi
    done


    if (( missing != 0)); then
        echo "Install the missing tools, then run ./Build.sh again." >&2
        exit 1
    fi

    # Explanation: docker compose version confirms Docker Compose v2 exists.
    # ! means the block runs only if that command fails.
    if ! docker compose version >/dev/null 2>&1; then
        print_error "Docker Compose is not available. Install Docker Compose v2."
        exit 1
    fi

    echo "Required tools are available."
}

check_docker() {
    # Caption: Verify that the Docker Engine/daemon can accept commands.
    # Explanation: docker info tests communication with the Docker daemon.
    # >/dev/null suppresses normal output during this check.
    if ! docker info >/dev/null 2>&1; then
        print_error "Docker is installed but not running or not accessible."
        # Explanation: >&2 sends this instruction to standard error.
        echo "Start Docker Desktop or the Docker daemon, then try again." >&2
        exit 1
    fi

    echo "Docker daemon is running."
}

setup_environment() {
    # Caption: Create missing environment files without replacing existing secrets.
    # Explanation: [[ ]] is Bash's safer conditional syntax.
    # ! reverses the test, and -f means "the path is an existing file".
    if [[ ! -f backend/app/.env ]]; then
        # Explanation: cp copies the example file to the real environment file.
        cp backend/app/.env.example backend/app/.env
        echo "Created backend/app/.env from backend/app/.env.example."
    fi

    if [[ ! -f frontend/.env ]]; then
        cp frontend/.env.example frontend/.env
        echo "Created frontend/.env from frontend/.env.example."
    fi

    # Explanation: grep searches a file for text.
    # -q makes it silent and succeeds when the placeholder text is found.
    if grep -q 'GROQ_API=your_groq_api_key' backend/app/.env; then
        print_error "Set your real GROQ API key in backend/app/.env."
        exit 1
    fi

    if [[ ! -f serviceAccountKey.json ]]; then
        print_error "Missing serviceAccountKey.json in the repository root."
        echo "Download a Firebase service-account key and save it at:" >&2
        echo "  $PROJECT_DIR/serviceAccountKey.json" >&2
        exit 1
    fi

    echo "Environment configuration is present."
}

check_ports() {
    local port

    for port in 3000 8081; do
        if curl --silent --fail --max-time 1 "http://127.0.0.1:${port}/" >/dev/null 2>&1; then
            echo "Warning: port $port is already serving an application."
            echo "Docker Compose may reuse the existing containers or report a port conflict."
        else
            echo "Port $port is available (or not currently reachable)."
        fi
    done
}

start_services() {
    echo "Building and starting Docker Compose services..."
    docker compose up --build -d
}

initialize_database() {
    echo "Waiting for Redis to become ready..."
    
    local attempt

    for attempt in {1..15}; do
        # Explanation: exec runs redis-cli inside the running Redis container.
        # -T disables a pseudo-terminal, which is useful for script output.
        # 2>/dev/null hides connection errors during startup.
        # grep -q '^PONG$' succeeds only when redis-cli returns exactly PONG.
        if docker compose exec -T redis redis-cli ping 2>/dev/null | grep -q '^PONG$'; then
            echo "Redis is ready. No database migrations are required."
            return
        fi

        # Explanation: wait two seconds before the next retry.
        sleep 2
    done

    print_error "Redis did not become ready."
    docker compose logs redis
    exit 1
}

verify_health() {
    local attempt
    local url

    for url in "http://127.0.0.1:8081/" "http://127.0.0.1:3000/"; do
        # Explanation: try each URL up to 30 times.
        for attempt in {1..30}; do
            # Explanation: max-time 3 allows three seconds for each HTTP check.
            if curl --silent --fail --max-time 3 "$url" >/dev/null 2>&1; then
                echo "Healthy: $url"
                # Explanation: break exits only the inner retry loop.
                break
            fi

            # Explanation: if this was the final attempt, report an error.
            if (( attempt == 30)); then
                print_error "Health check failed: $url"
                docker compose ps
                docker compose logs --tail=50 backend doc-ui
                exit 1
            fi

            # Explanation: wait two seconds before checking the URL again.
            sleep 2
        done
    done

    echo ""
    echo "DocPilot is running."
    echo "Frontend: http://localhost:3000"
    echo "Backend:  http://localhost:8081"
    echo "API docs: http://localhost:8081/docs"
}

main() {
    # Explanation: ${1:-} means "argument 1, or an empty value if it is absent".
    # [[ ]] tests two possible help flags, and || means "or".
    if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
        print_help
        # Explanation: return ends main successfully instead of starting Docker.
        return
    fi

    # Explanation: $# is the number of arguments; > 0 means an argument was supplied.
    if (( $# > 0)); then
        print_error "Unknown argument: $1"
        print_help
        exit 1
    fi

    echo "Starting DocPilot setup..."
    check_os
    check_dependencies
    check_docker
    setup_environment
    check_ports
    start_services
    initialize_database
    verify_health
}

# Explanation: "$@" passes every command-line argument into main unchanged.
main "$@"