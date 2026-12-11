# Foreman with the plugins whose APIs the foremanapi_* types use.
#
# The upstream image loads gems through Gemfile.in and bundler.d (no lock
# file), so a plugin only needs to be installed as a gem and listed in
# bundler.d. FOREMAN_ENABLED_PLUGINS selects which of the bundled plugins load;
# Katello is left out because it needs Candlepin and Pulp.
ARG FOREMAN_VERSION=3.19.1
FROM quay.io/foreman/foreman:${FOREMAN_VERSION}

# name:version pairs, see scripts/integration-test.sh
# Dependencies are listed explicitly and installed without resolution, so
# gem never replaces the Rails gems of the image. git 1.x is pure Ruby.
ARG PLUGINS="foreman_puppet:10.1.3 foreman_discovery:26.2.0 rchardet:1.10.2 process_executer:1.1.2 git:1.19.1 diffy:3.4.3 foreman_templates:11.0.4 foreman_webhooks:5.1.0"

USER root
RUN set -e; for plugin in $PLUGINS; do \
      name=${plugin%%:*}; version=${plugin##*:}; \
      gem install --no-document --ignore-dependencies "$name" -v "$version"; \
      case "$name" in foreman_*) echo "gem '$name'" > "bundler.d/$name.local.rb";; esac; \
    done
USER foreman

ENV FOREMAN_ENABLED_PLUGINS="foreman-tasks foreman_remote_execution foreman_ansible" \
    FOREMAN_APIPIE_LANGS=en \
    SEED_ADMIN_PASSWORD=changeme \
    SEED_ORGANIZATION="Default Organization" \
    SEED_LOCATION="Default Location"
