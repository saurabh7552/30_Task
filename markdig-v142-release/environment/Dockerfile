# markdig-v142-release: xoofx/markdig at 1.2.0 as the agent source and a terse 1.3 / 1.4 changelog as the specification.
# The .NET SDK and the NuGet packages for both the 1.2.0 and the 1.4.2 builds are cached in the image; offline at run time.
FROM mcr.microsoft.com/dotnet/sdk:10.0
ENV DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1 DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq && apt-get install -y -qq python3 git patch >/dev/null 2>&1
# warm the NuGet cache with third-party packages for the target build (no markdig sources are kept)
RUN git clone -q --depth 1 --branch 1.4.2 https://github.com/xoofx/markdig.git /tmp/ref && \
    cd /tmp/ref/src && (dotnet restore Markdig.Tests/Markdig.Tests.csproj >/dev/null 2>&1; dotnet build Markdig.Tests/Markdig.Tests.csproj -f net10.0 --no-restore >/dev/null 2>&1; true) && \
    cd / && rm -rf /tmp/ref
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
RUN cd src && (dotnet restore Markdig.Tests/Markdig.Tests.csproj >/dev/null 2>&1; dotnet build Markdig.Tests/Markdig.Tests.csproj -f net10.0 --no-restore >/dev/null 2>&1; true) && \
    find /workspace/repo -name bin -o -name obj | xargs rm -rf
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=m -c user.email=m@localhost commit -qm "markdig 1.2.0 (branch point)" && git gc -q
