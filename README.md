# Overview

**DocPilot** is an AI‑powered tool that automatically generates a high‑quality `README.md` for a GitHub repository. It inspects the codebase, selects the most relevant files, drafts a README with a large language model, and lets you review or refine the draft before it is opened as a pull request.

The workflow is fully containerised and consists of a FastAPI backend, a React/Vite frontend, and a Redis cache for session state.

---

# Quick Start

```bash
# Build and start all services (backend, frontend, Redis)
docker compose up --build
```

- Frontend UI: <http://localhost:3000>
- Backend API (with OpenAPI docs): <http://localhost:8081/docs>

When you’re done, stop the stack with:

```bash
docker compose down
```

---

# Tech Stack

| Layer | Technology |
|-------|------------|
| **Backend** | FastAPI, Python 3.11, Uvicorn, LangGraph, LangChain, Groq, Redis, Firebase Admin |
| **Frontend** | React 19, Vite, TypeScript, Tailwind CSS, Radix UI, Firebase SDK |
| **Containerisation** | Docker, Docker Compose |
| **Version Control** | GitHub (OAuth for auth, token for repo access) |

---

# Project Structure

```
.
├─ backend/                     # FastAPI service
│   ├─ app/
│   │   ├─ Agent/               # LangGraph workflows (judge & README generation)
│   │   ├─ gitfetch/            # GitHub interaction helpers
│   │   ├─ core/                # Shared services (e.g., Redis client)
│   │   └─ main.py              # API entry point
│   ├─ Dockerfile
│   └─ requirement.txt
├─ frontend/                    # React UI
│   ├─ src/                     # Application source code
│   ├─ .env.example
│   ├─ Dockerfile
│   └─ package.json
├─ docker-compose.yml           # Orchestrates backend, frontend, Redis
└─ serviceAccountKey.json      # Firebase service‑account (mounted at runtime)
```

---

# Configuration

## Backend (`backend/app/.env`)

```env
GROQ_API=your_groq_api_key
# Add any additional environment variables required by Firebase or your own extensions
```

The backend also expects a Firebase service‑account JSON file. Place it at the repository root as `serviceAccountKey.json`; Docker Compose mounts it into the container at `/app/app/serviceAccountKey.json` (read‑only).

## Frontend (`frontend/.env`)

Create a copy of `frontend/.env.example` and adjust the API URL if you are not using the default Docker ports:

```env
VITE_API_URL=http://localhost:8081
VITE_FIREBASE_API_KEY=
VITE_FIREBASE_AUTH_DOMAIN=
VITE_FIREBASE_PROJECT_ID=
VITE_FIREBASE_APP_ID=
```

---

# Running the Project

## With Docker Compose (recommended for production‑like testing)

```bash
# Build images and start containers
docker compose up --build
```

The services are exposed as:
- **Frontend** – `http://localhost:3000`
- **Backend API** – `http://localhost:8081`
- **Redis** – internal only (used for session state)

To stop and clean up:

```bash
docker compose down
```

## Locally (development mode)

### Backend

```bash
cd backend
python -m venv .venv
source .venv/bin/activate
pip install -r requirement.txt
uvicorn app.main:app --reload --port 8081
```

Make sure `backend/app/.env` and `serviceAccountKey.json` are present before starting.

### Frontend

```bash
cd frontend
npm ci
npm run dev   # Vite dev server (default http://localhost:5173)
```

If the dev server runs on a different port, update `VITE_API_URL` accordingly.

---

# Key Dependencies

## Backend (`backend/requirement.txt`)

- **fastapi** – API framework
- **uvicorn** – ASGI server
- **requests** – HTTP client
- **python-dotenv** – .env loading
- **PyGithub** – GitHub API wrapper
- **langgraph** – Workflow orchestration
- **langchain**, **langchain-groq** – LLM integration
- **pydantic** – Data validation
- **redis** – Session storage
- **firebase-admin** – Firebase authentication

## Frontend (`frontend/package.json`)

- **react**, **react-dom** – UI library
- **vite** – Build tool & dev server
- **typescript** – Type safety
- **tailwindcss**, **@tailwindcss/vite** – Styling
- **firebase** – Auth & token handling
- **radix-ui**, **lucide-react**, **react-markdown**, **remark-gfm** – UI components & markdown rendering
- **eslint**, **prettier** (via ESLint plugins) – Linting

---

# Contributing

Contributions are welcome! Typical areas where help is valuable:

- Extending `repository_analyzer.py` to recognise additional build or config files.
- Refining prompts used by the LangGraph workflows for better factual grounding.
- Adding unit/integration tests for file selection, workflow transitions, and auth handling.
- Improving error handling and UI feedback in the frontend.
- Enhancing the GitHub PR creation flow while keeping credentials secure.

**Guidelines**

1. Fork the repository and create a feature branch.
2. Keep changes focused and include a clear description of the problem and solution.
3. Do **not** commit any secrets (Firebase keys, GitHub tokens, etc.).
4. Update the documentation if you modify the public interface or required configuration.
5. Submit a pull request; reviewers will provide feedback before merging.

---

# API Overview

All endpoints require a Firebase bearer token. Repository‑related calls also need an `X-GitHub-Token` header.

| Method | Endpoint | Description |
|--------|----------|-------------|
| `GET` | `/` | Health check – returns a simple JSON message |
| `POST` | `/fetchrepo` | Pulls a repo, runs the file‑selection graph, and returns the first README draft |
| `POST` | `/review` | Sends feedback or marks the draft as approved; continues the revision loop |
| `POST` | `/pullrequest` | Creates a new branch and opens a PR containing the final README |

Typical request body for **/fetchrepo**:

```json
{ "repo_url": "https://github.com/owner/repository" }
```

Responses include `status`, `session_id`, `readme`, and `revision`. Keep the `session_id` for subsequent `/review` calls.
