# syntax=docker/dockerfile:1

FROM ubuntu:26.04
LABEL org.opencontainers.image.source=https://github.com/Qumulo/phorge

RUN set -eux; \
    export DEBIAN_FRONTEND=noninteractive; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates diffutils dumb-init git imagemagick mercurial openssh-client procps \
      python3-pygments \
      php8.5-apcu php8.5-cli php8.5-curl php8.5-fpm php8.5-gd php8.5-ldap php8.5-mbstring \
      php8.5-mysql php8.5-xml php8.5-zip; \
    rm -rf /var/lib/apt/lists/*; \
    # Repositories are on a volume and may belong to another user.
    git config --system --add safe.directory '*'; \
    mkdir -p /etc/mercurial; \
    printf '[trusted]\nusers = *\ngroups = *\n' > /etc/mercurial/hgrc; \
    install -d -o www-data -g www-data /run/phorge /var/repo /var/phorge/files

COPY container/php.ini /etc/php/8.5/fpm/conf.d/99-phorge.ini
COPY container/php-fpm.conf /etc/php/8.5/fpm/php-fpm.conf
COPY --chmod=755 container/phd.sh /usr/local/bin/phorge-phd

# Phorge loads Arcanist from the directory next to its own.
ARG ARCANIST_REF=3ab00b3d18e2892258601fb4a8c6ffca2bdf71b4
ADD https://github.com/Qumulo/arcanist.git#${ARCANIST_REF} /phorge/arcanist
COPY . /phorge/phorge
COPY container/phorge.conf.php /phorge/phorge/conf/container.conf.php
RUN echo container > /phorge/phorge/conf/local/ENVIRONMENT

ENV PHP_FPM_MAX_CHILDREN=20
WORKDIR /phorge/phorge
USER www-data

# Fail the build if an extension can't load.
RUN php -r 'foreach (["apcu","curl","gd","ldap","mbstring","mysqli","pcntl","posix","zip"] as $e) { if (!extension_loaded($e)) { fwrite(STDERR, "missing $e\n"); exit(1); } }' \
    && php-fpm8.5 -t

# PHP-FPM finishes open requests on SIGQUIT.
STOPSIGNAL SIGQUIT
CMD ["php-fpm8.5"]
