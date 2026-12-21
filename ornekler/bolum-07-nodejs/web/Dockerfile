FROM node:24.12-alpine
WORKDIR /uygulama
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY otel.mjs app.mjs ./
EXPOSE 3000
# --import ile OpenTelemetry, uygulama kodundan önce yüklenir
CMD ["node", "--import", "./otel.mjs", "app.mjs"]
