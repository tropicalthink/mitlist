# The one image a self-host runs: the app's web server and the API together,
# taken from the same two images the hosted service is made of (contexts "api"
# and "web", see docker-bake.hcl), so there is nothing here to keep in step.
FROM nginx:1.29-alpine
# The same packages as backend/Dockerfile.prod, which says what each is for.
RUN apk add --no-cache ca-certificates tzdata libwebp-tools postgresql16-client
COPY --from=api /app/ /app/
RUN ln -s /app/mitlist-api /usr/local/bin/mitlist \
    && mkdir -p /app/data/uploads /app/data/keys && chown -R nobody:nobody /app/data \
    # What the container says is what the server says: "./mitlist start" reads
    # it to tell why a start failed.
    && sed -i -e 's#^\( *access_log\) .*#\1 off;#' -e 's#^\(error_log .*\) [a-z]*;#\1 crit;#' /etc/nginx/nginx.conf
COPY --from=web /etc/nginx/templates/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=web /usr/share/nginx/html /usr/share/nginx/html
COPY entrypoint.sh /entrypoint.sh
ENV MIGRATIONS_PATH=/app/migrations \
    KEYS_PATH=/app/data/keys \
    MITLIST_API_UPSTREAM=http://127.0.0.1:8000 \
    NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1 \
    NGINX_ENTRYPOINT_QUIET_LOGS=1
WORKDIR /app
# nginx's image asks Docker for SIGQUIT, on which the API would drop everything.
STOPSIGNAL SIGTERM
EXPOSE 80
ENTRYPOINT ["/entrypoint.sh"]
CMD []
