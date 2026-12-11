# jsonargparse-v452-release: mauvilsa/jsonargparse at v4.51.0 (2026-08-20) as the agent source and the
# 4.52.0 release notes as the specification. Dependencies of the test suite are installed; jsonargparse itself
# is NOT installed (the repo is imported from its working directory). Offline at run time.
FROM python:3.12-bookworm
ENV PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1
COPY requirements.txt /tmp/requirements.txt
RUN pip install -q -r /tmp/requirements.txt && pip list 2>/dev/null | grep -i -c jsonargparse | grep -q '^0$'
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
WORKDIR /workspace/repo
RUN git init -q -b main && git add -A && \
    git -c user.name=ja -c user.email=ja@localhost commit -qm "jsonargparse v4.51.0 (branch point)" && git gc -q
