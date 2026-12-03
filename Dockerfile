FROM debian:bookworm-slim AS web
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils zip libglu1-mesa libgtk-3-0 libasound2 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch 3.50.1 https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:$PATH"
WORKDIR /src
COPY brasa_caja/ ./
ENV TAR_OPTIONS=--no-same-owner
RUN flutter pub get --enforce-lockfile && flutter test && flutter build web --release --no-web-resources-cdn

FROM php:8.3-apache
RUN apt-get update && apt-get install -y --no-install-recommends libpq-dev ca-certificates && docker-php-ext-install pdo_pgsql && rm -rf /var/lib/apt/lists/*
COPY deploy/supabase-ca.crt /usr/local/share/ca-certificates/supabase.crt
RUN update-ca-certificates
COPY --from=web /src/build/web/ /var/www/html/
COPY deploy/retire-flutter-worker.js /var/www/html/flutter_service_worker.js
COPY deploy/web-cache.conf /etc/apache2/conf-available/brasa-web.conf
RUN a2enmod headers && a2enconf brasa-web
COPY brasa_api/ /var/www/html/brasa_api/
COPY deploy/start.sh /usr/local/bin/brasa-start
RUN sed -i 's/\r$//' /usr/local/bin/brasa-start && chmod +x /usr/local/bin/brasa-start
CMD ["brasa-start"]
