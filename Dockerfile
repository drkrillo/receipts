FROM astral/uv:0.14.0@sha256:63f073253f2826c7776cfd6072c08003422c4ada0ed87c7edc734ad2358f2c7f \
    AS uv
FROM python:3.13-slim-trixie@sha256:8ecf205d1da0963036b80808e1d91b2a92c6eb305ecf9e663b5b4934e33d0f1f \
    AS base

FROM base AS builder
COPY --from=uv /uv /usr/local/bin/uv
ENV UV_PROJECT_ENVIRONMENT=/opt/receipts \
    UV_PYTHON=/usr/local/bin/python3.13 \
    UV_PYTHON_DOWNLOADS=never \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy
WORKDIR /src
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --no-install-project
COPY README.md LICENSE ./
COPY receipts/ receipts/
# No cache mount: uv would reuse its cached build of receipts and miss code changes.
RUN uv sync --locked --no-editable 

FROM base AS runtime-base
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends git libmagic1t64 \
    && rm -rf /var/lib/apt/lists/* \
    && ln -s "/usr/lib/$(uname -m)-linux-gnu/libmagic.so.1" /usr/local/lib/libmagic.so.1
RUN useradd --uid 10001 --user-group --no-log-init --create-home receipts \
    && install -d -o receipts -g receipts /work /scratch
ENV PATH=/opt/receipts/bin:$PATH \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    TMPDIR=/scratch \
    SCANCODE_CACHE=/scratch/scancode-cache \
    TYPECODE_LIBMAGIC_PATH=/usr/local/lib/libmagic.so.1 \
    TYPECODE_LIBMAGIC_DB_PATH=/usr/share/misc/magic.mgc

FROM runtime-base AS test
COPY --from=uv /uv /usr/local/bin/uv
COPY --from=builder /opt/receipts /opt/receipts
ENV UV_PROJECT_ENVIRONMENT=/opt/receipts \
    UV_PYTHON=/usr/local/bin/python3.13 \
    UV_PYTHON_DOWNLOADS=never
WORKDIR /src
COPY pyproject.toml uv.lock README.md LICENSE ./
COPY receipts/ receipts/
COPY tests/ tests/
RUN uv sync --locked --no-editable --extra dev
USER 10001:10001
RUN python -m pytest -q -p no:cacheprovider

FROM runtime-base AS runtime
COPY --from=builder /opt/receipts /opt/receipts
ARG VERSION=dev
ARG REVISION=unknown
LABEL org.opencontainers.image.title="receipts" \
      org.opencontainers.image.description="Code license provenance and lineage forensics" \
      org.opencontainers.image.source="https://github.com/drkrillo/receipts" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}"
USER 10001:10001
WORKDIR /work
ENTRYPOINT ["receipts"]
CMD ["--help"]
