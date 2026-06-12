# Stage 1: builder — install deps into an isolated venv
FROM python:3.11-slim AS builder
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1
RUN apt-get update && \
    apt-get install -y --no-install-recommends build-essential gcc && \
    rm -rf /var/lib/apt/lists/*
WORKDIR /app
RUN python3 -m venv ./venv
COPY requirements.txt .
# Install into the venv, not the system Python
RUN ./venv/bin/pip install --no-cache-dir -r requirements.txt gunicorn

# Stage 2: production — minimal image, non-root user, health check
FROM python:3.11-slim AS prod
ENV PYTHONUNBUFFERED=1 \
    PATH=/app/venv/bin:$PATH

# curl is only needed for the HEALTHCHECK
RUN apt-get update && \
    apt-get install -y --no-install-recommends curl && \
    rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --uid 10001 nonroot

WORKDIR /app
COPY --from=builder --chown=nonroot:nonroot /app/venv ./venv
COPY --chown=nonroot:nonroot app.py .

USER nonroot

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD curl -fsS http://127.0.0.1:5000/health

CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "3", "--log-file", "-", "app:app"]
