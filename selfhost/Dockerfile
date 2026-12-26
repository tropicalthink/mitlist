# The one image mitlist runs from, on a self-host and at app.mitlist.me: the
# app's web server and the API together, taken from backend/Dockerfile.prod and
# frontend/Dockerfile.prod (contexts "api" and "web", see docker-bake.hcl).
# Port 80 is the app, with the API under /api; port 8000 is the API alone.
FROM nginx:1.30-alpine
# The same packages as backend/Dockerfile.prod, which says what each is for.
RUN apk add --no-cache ca-certificates tzdata libwebp-tools postgresql16-client
COPY --from=api /app/ /app/
RUN ln -s /app/mitlist-api /usr/local/bin/mitlist \
    && mkdir -p /app/data/uploads /app/data/keys && chown -R nobody:nobody /app/data \
    # What the container says is what the server says: "./mitlist start" reads
    # it to tell why a start failed.
    && sed -i -e 's#^\( *access_log\) .*#\1 off;#' -e 's#^\(error_log .*\) [a-z]*;#\1 crit;#' \
    # An open app holds two connections here for as long as it is open, and
    # nginx stops at 1024 for each core: 512 open apps on a one-core machine.
    # Two workers carry any household server, however many cores it has.
    -e 's#^worker_processes .*#worker_processes 2; worker_rlimit_nofile 8192;#' -e 's#worker_connections .*#worker_connections 4096;#' /etc/nginx/nginx.conf
COPY --from=web /etc/nginx/templates/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=web /usr/share/nginx/html /usr/share/nginx/html
COPY entrypoint.sh /entrypoint.sh
ENV MIGRATIONS_PATH=/app/migrations \
    LEAVE_ROOT=1 \
    MITLIST_API_UPSTREAM=http://127.0.0.1:8000 \
    NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1 \
    MITLIST_WEB_OFFLINE=on \
    MITLIST_WEB_ENGINE=own \
    MITLIST_FRAME_ANCESTORS="'self'" \
    MITLIST_HSTS="" \
    NGINX_ENTRYPOINT_QUIET_LOGS=1
WORKDIR /app
# nginx's image asks Docker for SIGQUIT, on which the API would drop everything.
STOPSIGNAL SIGTERM
EXPOSE 80 8000
ENTRYPOINT ["/entrypoint.sh"]
CMD []
