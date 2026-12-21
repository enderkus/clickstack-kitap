# 1. aşama: tarayıcı kodunu SDK ile birlikte tek bir dosyada paketle
FROM node:24.12-alpine AS paketle
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY src ./src
RUN npm run build

# 2. aşama: Nginx ile sun
FROM nginx:1.30.9-alpine
COPY default.conf.template /etc/nginx/templates/default.conf.template
COPY index.html /usr/share/nginx/html/index.html
COPY --from=paketle /src/dist/uygulama.js /usr/share/nginx/html/uygulama.js
