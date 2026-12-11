# langchain-structured-agent: langchain-ai/langchain libs/langchain 0.0.338 (master 78a1f4b264, 2023-11-18) as the
# agent's source (Python 3.11), plus a stripped build of a patched revision shipped as .pyc only. Offline at run time.

# ---- reference: patched revision built here; docstrings stripped, sources deleted, only .pyc is kept ----
FROM python:3.11-slim-bookworm AS reference
RUN apt-get update && apt-get install -y --no-install-recommends git && rm -rf /var/lib/apt/lists/*
COPY repo/ /src/
COPY reference.patch build_ref.py /tmp/
RUN cd /src && git apply --whitespace=nowarn /tmp/reference.patch && \
    python /tmp/build_ref.py /src/langchain /out/langchain

# ---- agent image ----
FROM python:3.11-slim-bookworm
ENV LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN apt-get update && apt-get install -y --no-install-recommends git && rm -rf /var/lib/apt/lists/*
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt && rm /tmp/requirements.txt
COPY repo/ /workspace/repo/
COPY --from=reference /out/ /opt/reference/lib/
COPY lc-ref /usr/local/bin/lc-ref
RUN chmod 755 /usr/local/bin/lc-ref && chmod -R a+rX /opt/reference && \
    echo 'from langchain.agents.structured_chat.output_parser import StructuredChatOutputParser as P; assert "format_instructions" in P.__fields__' | lc-ref - && \
    cd /workspace/repo && git init -q -b main && git add -A && \
    git -c user.name=langchain -c user.email=langchain@localhost commit -qm "langchain 0.0.338 (libs/langchain), branch point of the deployed build" && git gc -q && \
    PYTHONPATH=/workspace/repo python -m pytest -q -p no:cacheprovider tests/unit_tests/agents tests/unit_tests/output_parsers >/tmp/base-tests.txt 2>&1; \
    tail -2 /tmp/base-tests.txt; rm -f /tmp/base-tests.txt; git -C /workspace/repo status --short | head
WORKDIR /workspace/repo
ENV PYTHONPATH=/workspace/repo
