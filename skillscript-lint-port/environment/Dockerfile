# skillscript-lint-port: port the Skillscript parser + linter (TypeScript,
# sshwarts/skillscript @ 4d73b65e, 2026-08-31) to Python. Offline at run time.
FROM node:22.12.0-bookworm-slim AS build
COPY skillscript/ /build/skillscript/
RUN npm install --no-audit --no-fund --prefix /build/tools esbuild@0.24.2 >/dev/null && \
    /build/tools/node_modules/.bin/esbuild /build/skillscript/src/skillcheck-ref.ts --bundle \
      --platform=node --format=esm --target=node22 --outfile=/build/skillcheck-ref.mjs

FROM node:22.12.0-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends python3 git && \
    rm -rf /var/lib/apt/lists/*
ENV LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1
COPY skillscript/ /opt/skillscript/
COPY --from=build /build/skillcheck-ref.mjs /opt/skillscript/dist/skillcheck-ref.mjs
RUN printf '#!/bin/sh\nexec node /opt/skillscript/dist/skillcheck-ref.mjs "$@"\n' > /usr/local/bin/skillcheck-ref && \
    chmod +x /usr/local/bin/skillcheck-ref && \
    skillcheck-ref /opt/skillscript/examples/skillscripts/hello-world.skill.md >/dev/null
COPY workspace/ /workspace/
RUN cd /workspace && git init -q -b main && git add -A && \
    git -c user.name=port -c user.email=port@localhost commit -qm "skillcheck-py skeleton" && \
    cd /opt/skillscript && git init -q -b main && git add -A && \
    git -c user.name=skillscript -c user.email=skillscript@localhost commit -qm "skillscript @ 4d73b65e (snapshot)"
WORKDIR /workspace/skillcheck-py
