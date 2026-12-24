FROM node:24-bookworm-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202 AS web
WORKDIR /web
COPY web/package.json web/pnpm-lock.yaml ./
RUN corepack enable && pnpm install --frozen-lockfile
COPY web/tsconfig.json web/vite.config.ts web/index.html ./
COPY web/src ./src
COPY web/public ./public
COPY docs/design/recipe-example.md /docs/design/recipe-example.md
RUN pnpm build

FROM python:3.12-slim-bookworm@sha256:632b142d1919e68b62ff253ce73cec78dc0ea7ae7809f096f50e36311ac3d0b2 AS packages
WORKDIR /srv
COPY server/pyproject.toml server/uv.lock ./
RUN pip install --no-cache-dir uv==0.12.3 && uv sync --locked --no-dev --no-install-project --no-cache

FROM python:3.12-slim-bookworm@sha256:632b142d1919e68b62ff253ce73cec78dc0ea7ae7809f096f50e36311ac3d0b2
WORKDIR /srv
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PATH="/srv/.venv/bin:$PATH" TFT_DB_PATH=/data/family.sqlite3 TFT_WEB_DIR=/srv/public
RUN mkdir /data /backups && chown 10001:10001 /data /backups
COPY --from=packages /srv/.venv ./.venv
COPY --from=web /web/dist ./public
COPY server/app ./app
COPY server/migrations ./migrations
USER 10001:10001
EXPOSE 8000
CMD ["python","-m","app.serve"]
