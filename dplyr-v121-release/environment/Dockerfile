# dplyr-v121-release: tidyverse/dplyr at v1.1.4 as the agent source and a terse 1.2.x changelog as the specification.
# R, a compiler toolchain and every dependency of the 1.2.1 build and test suite are installed; offline at run time.
# dplyr 1.1.4 itself is the installed copy in the library (other packages import it); the 1.2 code is not present.
FROM rocker/r-ver:4.5.2
ENV LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq git python3 patch libcurl4-openssl-dev libssl-dev libxml2-dev \
      libfontconfig1-dev libharfbuzz-dev libfribidi-dev libfreetype6-dev libpng-dev libtiff5-dev libjpeg-dev \
      libsqlite3-dev libicu-dev libuv1 libuv1-dev pandoc >/dev/null 2>&1; true
ENV NOT_CRAN=true
ENV R_REPOS="https://packagemanager.posit.co/cran/__linux__/noble/latest"
RUN git clone -q --depth 1 --branch v1.2.1 https://github.com/tidyverse/dplyr.git /tmp/ref && \
    Rscript -e 'options(repos=c(CRAN=Sys.getenv("R_REPOS")), Ncpus=4); install.packages(c("remotes","pkgload","devtools","testthat","xml2")); remotes::install_version("dplyr", version="1.1.4", upgrade="never"); remotes::install_deps("/tmp/ref", dependencies=TRUE, upgrade="never"); cat("dplyr installed:", as.character(packageVersion("dplyr")), "\n")' 2>&1 | tail -8; \
    rm -rf /tmp/ref
WORKDIR /workspace/repo
COPY repo/ /workspace/repo/
COPY spec/ /workspace/spec/
RUN git init -q -b main && git add -A && \
    git -c user.name=d -c user.email=d@localhost commit -qm "dplyr v1.1.4 (branch point)" && git gc -q
