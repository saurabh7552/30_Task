# jsoup-v123-release: jhy/jsoup at jsoup-1.21.2 as the agent source and a terse 1.22/1.23 changelog as the specification.
# Maven artifacts for both the 1.21.2 and the 1.23.2 build files are cached in the image; offline at run time.
FROM maven:3.9-eclipse-temurin-21
ENV MAVEN_OPTS="-Xmx1g" LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq python3 git >/dev/null 2>&1
# warm the local repository with third-party artifacts for the target build (no jsoup sources are kept)
RUN git clone -q --depth 1 --branch jsoup-1.23.2 https://github.com/jhy/jsoup /tmp/ref && \
    cd /tmp/ref && (mvn -B -q dependency:go-offline >/dev/null 2>&1; mvn -B -q test -Dmaven.test.failure.ignore=true >/dev/null 2>&1; true) && \
    cd / && rm -rf /tmp/ref
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
RUN (mvn -B -q dependency:go-offline >/dev/null 2>&1; mvn -B -q test -Dmaven.test.failure.ignore=true >/dev/null 2>&1; true) && rm -rf target
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=j -c user.email=j@localhost commit -qm "jsoup 1.21.2 (branch point)" && git gc -q
