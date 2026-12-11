# SWE-EVO-50 task w-tabulate-v0.8.10-to-v0.10.0: astanin/python-tabulate at v0.8.10; the agent evolves it to v0.10.0.
# The shared SWE-EVO-50 base (Python 3.12, git, common test tooling) is inlined here so the task
# builds from public images only. PIP_UPLOADED_PRIOR_TO freezes every pip install (here and in
# install.sh) to the packages that existed when the task was built and run, so later releases of
# test plugins cannot break the grader.
FROM python:3.12-slim
RUN apt-get update && apt-get install -y --no-install-recommends git && rm -rf /var/lib/apt/lists/*
RUN python -m pip install --no-cache-dir -q pip==26.3
ENV PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_UPLOADED_PRIOR_TO=2026-10-16T00:00:00Z
RUN python -m pip install --no-cache-dir -q pytest pytest-cov hypothesis pytest-asyncio freezegun pytest-mock     typing_extensions anyio pytest-benchmark time-machine pytest-timeout setuptools wheel hatchling hatch-vcs     flit_core setuptools_scm poetry-core pdm-backend
ENV PYTHONPATH=/workspace/repo/.
COPY repo/ /workspace/repo/
COPY requirements-extra.txt install.sh /tmp/
RUN bash /tmp/install.sh && rm -rf /root/.cache
RUN cd /workspace/repo && git init -q -b main && git add -A && \
    git -c user.name=swe-evo -c user.email=swe-evo@localhost commit -qm "astanin/python-tabulate v0.8.10" && git gc -q
WORKDIR /workspace/repo
