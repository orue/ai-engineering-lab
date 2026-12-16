# Dashboard: the React app (dashboard/, the build context) built with Node, then
# served by Caddy. The lab's JSON files come from a volume at /lab.
ARG BASE=docker.io/library/caddy:2.11.2-alpine
ARG NODE=docker.io/library/node:24.14.1-alpine

FROM ${NODE} AS build
WORKDIR /app
COPY package.json package-lock.json ./
# No install scripts: nothing here needs them.
RUN npm ci --ignore-scripts --no-audit --no-fund
COPY index.html tsconfig.json vite.config.ts ./
COPY src ./src
RUN npm run build

FROM ${BASE}
COPY Caddyfile /etc/caddy/Caddyfile
COPY --from=build /app/dist /srv
