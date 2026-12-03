FROM php:8.3-apache
RUN apt-get update && apt-get install -y --no-install-recommends libpq-dev ca-certificates && docker-php-ext-install pdo_pgsql && rm -rf /var/lib/apt/lists/*
COPY deploy/supabase-ca.crt /usr/local/share/ca-certificates/supabase.crt
RUN update-ca-certificates
COPY public/ /var/www/html/
COPY brasa_api/ /var/www/html/brasa_api/
COPY deploy/start.sh /usr/local/bin/brasa-start
RUN sed -i 's/\r$//' /usr/local/bin/brasa-start && chmod +x /usr/local/bin/brasa-start
CMD ["brasa-start"]
