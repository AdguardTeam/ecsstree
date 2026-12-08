FROM adguard/node-ssh:22.23--1 AS base
SHELL ["/bin/bash", "-lc"]

RUN npm install -g pnpm@12.26.0

WORKDIR /ecsstree

ENV pnpm_config_store_dir=/pnpm-store

# ============================================================================
# Stage: deps
# Cached until package.json/pnpm-lock.yaml/pnpm-workspace.yaml changes
# ============================================================================
FROM base AS deps

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./

# --ignore-scripts: package.json has "prepare": "node .husky/install.js" which
# must not run in CI (requires git hooks setup).
RUN --mount=type=cache,target=/pnpm-store,id=ecsstree-pnpm \
    pnpm install --frozen-lockfile --ignore-scripts

# ============================================================================
# Stage: source
# Full source copy — parent for all lint/test/build stages
# ============================================================================
FROM deps AS source

COPY . /ecsstree

# ============================================================================
# Stage: test
# Runs ESLint and vitest, fails the build on error
# ============================================================================
FROM source AS test

ARG BUILD_RUN_ID=""

RUN --mount=type=cache,target=/pnpm-store,id=ecsstree-pnpm \
    echo "${BUILD_RUN_ID}" > /tmp/.build-run-id && \
    pnpm lint && \
    pnpm test && \
    pnpm build && \
    # Smoke tests call pnpm pack, which requires a version field.
    # Use a placeholder; the real version is injected at release time.
    npm pkg set version="0.0.0" && \
    pnpm test:smoke && \
    mkdir -p /out && \
    touch /out/test-passed.txt

FROM scratch AS test-output
COPY --from=test /out/ /

# ============================================================================
# Stage: build
# Creates the library build, runs smoke tests, and packs .tgz for npm publish
# ============================================================================
FROM source AS build

ARG BUILD_RUN_ID=""

RUN --mount=type=cache,target=/pnpm-store,id=ecsstree-pnpm \
    echo "${BUILD_RUN_ID}" > /tmp/.build-run-id && \
    pnpm build && \
    pnpm test:smoke && \
    pnpm pack --out ecsstree.tgz && \
    mkdir -p /out/artifacts && \
    mv ecsstree.tgz /out/artifacts/

FROM scratch AS build-output
COPY --from=build /out/artifacts/ /
