"""
Elle (manuel) enstrümantasyon örnekleri: özel span, span attribute'u, olay (event) ve metrik.
"""
import logging

from opentelemetry import metrics, trace

log = logging.getLogger("katalog.satis")

# "Tracer" ve "Meter", span ve metrik üreten nesnelerdir. Adları, hangi kodun ürettiğini gösterir (scope).
tracer = trace.get_tracer("katalog.satis")
meter = metrics.get_meter("katalog.satis")

satis_sayaci = meter.create_counter(
    "kitapci.satis", unit="{kitap}", description="Satılan kitap sayısı")


class StokYok(Exception):
    pass


def satin_al(sorgu, kitap_id):
    # Otomatik enstrümantasyonun oluşturduğu HTTP span'inin içinde kendi span'imizi açıyoruz
    with tracer.start_as_current_span("stok düş") as span:
        span.set_attribute("kitap.id", kitap_id)
        satirlar = sorgu(
            "UPDATE kitaplar SET stok = stok - 1 WHERE id = %s AND stok > 0 RETURNING ad, stok",
            kitap_id)
        if not satirlar:
            span.add_event("stok tükendi")
            log.warning("Stokta kalmadı: kitap %s", kitap_id)
            raise StokYok(f"Kitap {kitap_id} stokta yok")
        ad, kalan = satirlar[0]
        span.set_attribute("kitap.kalan_stok", kalan)
        satis_sayaci.add(1, {"kitap.ad": ad})
        log.info("Satış yapıldı: %s (kalan stok: %d)", ad, kalan)
        return {"kitap": ad, "kalan_stok": kalan}
