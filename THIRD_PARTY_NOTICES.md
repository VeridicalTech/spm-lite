# Third-party notices

The Community Edition ships these components. Their licences apply to them;
the SPM runtime itself is covered by [LICENSE-COMMUNITY.md](LICENSE-COMMUNITY.md).

| Component | Licence |
| --- | --- |
| PostgreSQL 17 (`pgvector/pgvector:pg17` image) | PostgreSQL Licence |
| pgvector | PostgreSQL Licence |
| ONNX Runtime | MIT |
| fastembed | Apache-2.0 |
| `BAAI/bge-small-zh-v1.5` model weights | MIT |
| Python packages pinned in the image (FastAPI, uvicorn, httpx, psycopg, pydantic, …) | as declared by each package |
| `@spmos/spm-mcp` shim (separate npm package) | MIT |

The bundled provider catalogue snapshot is derived from models.dev (MIT).
Full package manifests are inside the images; `pip freeze` and the npm
lockfile of the shim are the authoritative lists.
