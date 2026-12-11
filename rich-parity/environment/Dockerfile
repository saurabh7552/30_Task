# rich-parity: Textualize/rich v10.12.0 as the agent's source (Python 3.10), plus a stripped
# build of a later rich (v11.0.0) shipped as .pyc only. Offline at run time.

# ---- reference: later revision built here; docstrings stripped, sources deleted, only .pyc is kept ----
FROM python:3.10-slim-bookworm AS reference
RUN apt-get update && apt-get install -y --no-install-recommends git && rm -rf /var/lib/apt/lists/*
COPY repo/ /src/
COPY reference.patch build_ref.py /tmp/
RUN cd /src && git apply --whitespace=nowarn /tmp/reference.patch && \
    python /tmp/build_ref.py /src/rich /out/rich

# ---- agent image ----
FROM python:3.10-slim-bookworm
ENV LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1
RUN apt-get update && apt-get install -y --no-install-recommends git && rm -rf /var/lib/apt/lists/* && \
    pip install --no-cache-dir pytest==6.2.5 attrs==21.4.0 commonmark==0.9.1 colorama==0.4.4 pygments==2.10.0 && \
    python -m pip uninstall -y -q pip && rm -rf /usr/local/lib/python3.10/ensurepip/_bundled /root/.cache && \
    test -z "$(find / -xdev \( -type d -o -name '*.whl' \) \( -name rich -o -name 'pip-*.whl' \) 2>/dev/null)"
COPY repo/ /workspace/repo/
COPY --from=reference /out/ /opt/reference/lib/
COPY rich-ref /usr/local/bin/rich-ref
RUN chmod 755 /usr/local/bin/rich-ref && chmod -R a+rX /opt/reference && \
    echo 'from rich.tree import Tree; assert "hide_root" in Tree.__init__.__code__.co_varnames' | rich-ref - && \
    cd /workspace/repo && git init -q -b main && git add -A && \
    git -c user.name=rich -c user.email=rich@localhost commit -qm "rich 10.12.0 (branch point of the deployed build)" && git gc -q && \
    python -m pytest -q -x -p no:cacheprovider tests >/tmp/base-tests.txt 2>&1; tail -3 /tmp/base-tests.txt; rm -f /tmp/base-tests.txt; git -C /workspace/repo status --short | head
WORKDIR /workspace/repo
ENV PYTHONPATH=/workspace/repo
