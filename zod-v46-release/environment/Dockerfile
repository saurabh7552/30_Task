# zod-v46-release: colinhacks/zod at v4.5.1 as the agent source and a terse 4.6 changelog as the specification.
# Dependencies are installed; offline at run time.
FROM node:22-bookworm
ENV CI=1 COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN corepack enable && corepack prepare pnpm@10 --activate
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
WORKDIR /workspace/repo
RUN pnpm install --frozen-lockfile --filter zod... --ignore-scripts >/dev/null 2>&1
RUN git init -q -b main && git add -A && \
    git -c user.name=z -c user.email=z@localhost commit -qm "zod v4.5.1 (branch point)" && git gc -q
