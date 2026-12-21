FROM python:3.12-slim
WORKDIR /uygulama

COPY requirements.txt .
# 1) Uygulamanın kendi paketleri ve OpenTelemetry'nin temel paketleri
RUN pip install --no-cache-dir -r requirements.txt
# 2) Yüklü kütüphaneler için (Flask, psycopg, ...) otomatik enstrümantasyon paketleri
RUN opentelemetry-bootstrap -a install

COPY . .
EXPOSE 5000
# opentelemetry-instrument, uygulamayı OpenTelemetry etkinleştirilmiş olarak başlatır
CMD ["opentelemetry-instrument", "gunicorn", "--workers", "2", "--bind", "0.0.0.0:5000", "app:app"]
