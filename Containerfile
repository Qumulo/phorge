# syntax=docker/dockerfile:1

ARG PHP_IMAGE=php:8.5.14-fpm-trixie

FROM ${PHP_IMAGE} AS extensions
ARG APCU_VERSION=5.1.28
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      libfreetype-dev libjpeg62-turbo-dev libldap-dev libpng-dev libwebp-dev libzip-dev; \
    docker-php-ext-configure gd --with-freetype --with-jpeg --with-webp; \
    docker-php-ext-install -j"$(nproc)" gd ldap mysqli pcntl zip; \
    pecl install "apcu-${APCU_VERSION}"; \
    docker-php-ext-enable apcu

FROM ${PHP_IMAGE}
LABEL org.opencontainers.image.source=https://github.com/Qumulo/phorge

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates diffutils dumb-init git imagemagick mercurial openssh-client procps \
      python3-pygments \
      libfreetype6 libjpeg62-turbo libldap2 libpng16-16t64 libwebp7 libzip5; \
    rm -rf /var/lib/apt/lists/*; \
    # Repositories are on a volume and may belong to another user.
    git config --system --add safe.directory '*'; \
    mkdir -p /etc/mercurial; \
    printf '[trusted]\nusers = *\ngroups = *\n' > /etc/mercurial/hgrc; \
    mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"; \
    install -d -o www-data -g www-data /run/phorge /var/repo /var/phorge/files

COPY --from=extensions /usr/local/lib/php/extensions/ /usr/local/lib/php/extensions/
COPY --from=extensions /usr/local/etc/php/conf.d/ /usr/local/etc/php/conf.d/
COPY container/php.ini /usr/local/etc/php/conf.d/zz-phorge.ini
COPY container/php-fpm.conf /usr/local/etc/php-fpm.d/zzz-phorge.conf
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
    && php-fpm -t
