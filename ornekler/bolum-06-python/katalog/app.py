"""
Kitapçı uygulamasının katalog servisi.

Bu dosyada OpenTelemetry'ye dair tek satır yok: Trace'ler, HTTP ve veritabanı span'leri
ve log'lar "opentelemetry-instrument" ile otomatik olarak üretilir (bkz. Dockerfile).
Elle eklediğimiz span ve metrikler ayrı bir dosyada: ozel.py
"""
import logging
import os
import random
import time

import psycopg
from flask import Flask, abort, jsonify

import ozel

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("katalog")

app = Flask(__name__)
app.json.ensure_ascii = False  # Türkçe karakterleri \u kaçışları olmadan döndür
DB = os.environ.get("DATABASE_URL", "postgresql://kitapci:kitapci@postgres:5432/kitapci")


def sorgu(sql, *parametreler):
    with psycopg.connect(DB) as baglanti:
        return baglanti.execute(sql, parametreler).fetchall()


@app.get("/kitaplar")
def kitaplar():
    satirlar = sorgu("SELECT id, ad, yazar, fiyat FROM kitaplar ORDER BY id")
    log.info("Kitap listesi istendi, %d kitap döndü", len(satirlar))
    return jsonify([{"id": i, "ad": a, "yazar": y, "fiyat": float(f)} for i, a, y, f in satirlar])


@app.get("/kitaplar/<int:kitap_id>")
def kitap(kitap_id):
    satirlar = sorgu("SELECT id, ad, yazar, fiyat, stok FROM kitaplar WHERE id = %s", kitap_id)
    if not satirlar:
        log.warning("Kitap bulunamadı: %s", kitap_id)
        abort(404)
    i, a, y, f, s = satirlar[0]
    return jsonify({"id": i, "ad": a, "yazar": y, "fiyat": float(f), "stok": s})


@app.post("/kitaplar/<int:kitap_id>/satin-al")
def satin_al(kitap_id):
    try:
        return jsonify(ozel.satin_al(sorgu, kitap_id))
    except ozel.StokYok as e:
        return jsonify({"hata": str(e)}), 409


@app.get("/yavas")
def yavas():
    # Ağır bir rapor sorgusunu taklit eder
    sorgu("SELECT pg_sleep(%s)", random.uniform(0.5, 1.5))
    return jsonify({"durum": "tamam"})


@app.get("/hata")
def hata():
    log.error("Bu uç nokta her zaman hata verir")
    raise RuntimeError("Bilerek oluşturulmuş bir hata")


@app.get("/saglik")
def saglik():
    return "ok"


if __name__ == "__main__":
    # Yerelde denemek için Flask'ın geliştirme sunucusu. Container'da Gunicorn kullanılır (bkz. Dockerfile).
    app.run(host="0.0.0.0", port=5000)
