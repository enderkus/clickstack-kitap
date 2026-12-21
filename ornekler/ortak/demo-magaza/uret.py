#!/usr/bin/env python3
"""
Demo Mağaza veri üreteci.

Kurgusal bir e-ticaret uygulamasının son N dakikasına ait trace ve log'ları üretir ve
OTLP/HTTP (JSON) ile ClickStack Collector'ına gönderir. Yalnızca standart kütüphaneyi kullanır.

Servisler:
  magaza-web   (giriş noktası)  -> katalog-api, sepet-api, odeme-api
  katalog-api  -> PostgreSQL, Redis
  sepet-api    -> Redis
  odeme-api    -> dış ödeme sağlayıcısı

Senaryo: Şimdiden 25 dakika önce odeme-api'nin 1.9.0 sürümü devreye alınıyor. Bu sürümde
ödeme sağlayıcısına yapılan çağrılar yavaşlıyor ve hata oranı artıyor. 15 dakika önce
1.8.1'e geri dönülüyor ve sorun bitiyor.

Rastgelelik sabit bir tohumla (seed) üretilir: Aynı parametrelerle her çalıştırmada aynı
sayıda istek, hata ve log oluşur. Yalnızca zaman damgaları çalıştırma anına göre kayar.

Ortam değişkenleri:
  CLICKSTACK_API_KEY   Ingestion API anahtarı (zorunlu)
  OTLP_ENDPOINT        Varsayılan: http://clickstack:4318
  ISTEK_SAYISI         Varsayılan: 12000
  DAKIKA               Varsayılan: 60   (verinin yayılacağı süre)
  TOHUM                Varsayılan: 42
"""
import json
import math
import os
import random
import sys
import time
import urllib.request

API_KEY = os.environ.get("CLICKSTACK_API_KEY")
if not API_KEY:
    sys.exit("CLICKSTACK_API_KEY ortam değişkeni gerekli.")
ENDPOINT = os.environ.get("OTLP_ENDPOINT", "http://clickstack:4318").rstrip("/")
ISTEK_SAYISI = int(os.environ.get("ISTEK_SAYISI", "12000"))
DAKIKA = int(os.environ.get("DAKIKA", "60"))
rnd = random.Random(int(os.environ.get("TOHUM", "42")))

NS = 1_000_000_000
MS = 1_000_000
SIMDI = time.time_ns()
BASLANGIC = SIMDI - DAKIKA * 60 * NS
ARIZA_BASLA = SIMDI - 25 * 60 * NS   # odeme-api 1.9.0 devreye alındı
ARIZA_BITIS = SIMDI - 15 * 60 * NS   # 1.8.1'e geri dönüldü

SURUMLER = {"magaza-web": "2.3.0", "katalog-api": "3.1.4", "sepet-api": "1.2.0"}
ULKELER = [("TR", 70), ("DE", 10), ("NL", 6), ("GB", 5), ("AZ", 5), ("FR", 4)]
PLATFORMLAR = [("web", 60), ("ios", 22), ("android", 18)]
ODEME_YONTEMLERI = [("kredi-karti", 75), ("havale", 15), ("kapida-odeme", 10)]
KAMPANYALAR = ["YILBASI25", "KARGO0", "HOSGELDIN10"]


def secim(liste):
    toplam = sum(a for _, a in liste)
    r = rnd.uniform(0, toplam)
    for deger, agirlik in liste:
        r -= agirlik
        if r <= 0:
            return deger
    return liste[-1][0]


def sure_ms(ortanca, yayilim=0.5):
    """Log-normal dağılımlı süre: çoğu istek ortancaya yakın, birkaçı çok yavaş."""
    return max(1.0, rnd.lognormvariate(math.log(ortanca), yayilim))


def kimlik(bayt):
    return "%0*x" % (bayt * 2, rnd.getrandbits(bayt * 8))


def attr(anahtar, deger):
    if isinstance(deger, bool):
        v = {"boolValue": deger}
    elif isinstance(deger, int):
        v = {"intValue": str(deger)}
    elif isinstance(deger, float):
        v = {"doubleValue": deger}
    else:
        v = {"stringValue": str(deger)}
    return {"key": anahtar, "value": v}


class Toplayici:
    """Span ve log'ları servise (resource) göre gruplar."""

    def __init__(self):
        self.spanlar = {}   # (servis, surum) -> [span]
        self.loglar = {}    # (servis, surum) -> [log]

    def span(self, servis, surum, **s):
        self.spanlar.setdefault((servis, surum), []).append(s)

    def log(self, servis, surum, **l):
        self.loglar.setdefault((servis, surum), []).append(l)

    @staticmethod
    def kaynak(servis, surum):
        return {"attributes": [attr("service.name", servis), attr("service.version", surum),
                               attr("deployment.environment.name", "uretim")]}

    def govdeler(self):
        traces = {"resourceSpans": [
            {"resource": self.kaynak(s, v),
             "scopeSpans": [{"scope": {"name": "demo-magaza"}, "spans": spans}]}
            for (s, v), spans in self.spanlar.items()]}
        logs = {"resourceLogs": [
            {"resource": self.kaynak(s, v),
             "scopeLogs": [{"scope": {"name": "demo-magaza"}, "logRecords": logs}]}
            for (s, v), logs in self.loglar.items()]}
        return traces, logs


def gonder(yol, govde):
    veri = json.dumps(govde).encode()
    istek = urllib.request.Request(f"{ENDPOINT}/v1/{yol}", data=veri, method="POST",
                                   headers={"Content-Type": "application/json",
                                            "authorization": API_KEY})
    for deneme in range(5):
        try:
            with urllib.request.urlopen(istek, timeout=30) as cevap:
                if cevap.status == 200:
                    return
        except Exception as hata:  # noqa: BLE001
            if deneme == 4:
                sys.exit(f"/v1/{yol} gönderilemedi: {hata}")
            time.sleep(2)


def span(t, trace_id, span_id, ebeveyn, ad, tur, bas, sure, nitelikler, hata=False, mesaj=""):
    s = {"traceId": trace_id, "spanId": span_id, "parentSpanId": ebeveyn, "name": ad, "kind": tur,
         "startTimeUnixNano": str(bas), "endTimeUnixNano": str(bas + int(sure * MS)),
         "attributes": nitelikler, "status": {"code": 2 if hata else 0}}
    if hata and mesaj:
        s["status"]["message"] = mesaj
    return s


def log(zaman, seviye, govde, trace_id, span_id, nitelikler):
    numara = {"DEBUG": 5, "INFO": 9, "WARN": 13, "ERROR": 17}[seviye]
    return {"timeUnixNano": str(zaman), "observedTimeUnixNano": str(zaman),
            "severityNumber": numara, "severityText": seviye,
            "body": {"stringValue": govde}, "traceId": trace_id, "spanId": span_id,
            "attributes": nitelikler}


def istek_uret(top, bas):
    """Tek bir kullanıcı isteğinin bütün span ve log'larını üretir."""
    trace_id = kimlik(16)
    kok = kimlik(8)
    rota = secim([("GET /urunler", 45), ("GET /urunler/{id}", 30), ("POST /sepet", 15), ("POST /odeme", 10)])
    yontem, yol_sablonu = rota.split(" ")
    urun_id = rnd.randint(1, 500)
    yol = yol_sablonu.replace("{id}", str(urun_id))
    musteri = f"M-{rnd.randint(1, 5000):04d}"
    ulke = secim(ULKELER)
    platform = secim(PLATFORMLAR)
    arizada = ARIZA_BASLA <= bas < ARIZA_BITIS
    web = SURUMLER["magaza-web"]

    t = bas + int(sure_ms(2, 0.3) * MS)   # magaza-web'in kendi işi
    durum = 200
    hata_var = False

    if rota in ("GET /urunler", "GET /urunler/{id}"):
        servis, surum = "katalog-api", SURUMLER["katalog-api"]
        istemci, sunucu = kimlik(8), kimlik(8)
        ic_bas = t + int(1 * MS)
        cocuklar, ic_t = [], ic_bas + int(0.5 * MS)
        if rota == "GET /urunler/{id}":
            onbellek_isabet = rnd.random() < 0.7
            d = sure_ms(1.2, 0.3)
            cocuklar.append(span(None, trace_id, kimlik(8), sunucu, "GET urun:" + str(urun_id), 3, ic_t, d,
                                 [attr("db.system.name", "redis"), attr("db.operation.name", "GET")]))
            ic_t += int(d * MS)
            if not onbellek_isabet:
                top.log(servis, surum, **log(ic_t, "WARN", f"Önbellekte bulunamadı: urun:{urun_id}",
                                             trace_id, sunucu, [attr("urun.id", urun_id)]))
        else:
            onbellek_isabet = False
        if not onbellek_isabet:
            d = sure_ms(18 if rota == "GET /urunler" else 6, 0.6)
            sorgu = ("SELECT id, ad, fiyat FROM urunler ORDER BY populerlik DESC LIMIT 50"
                     if rota == "GET /urunler" else "SELECT * FROM urunler WHERE id = $1")
            cocuklar.append(span(None, trace_id, kimlik(8), sunucu, "SELECT urunler", 3, ic_t, d,
                                 [attr("db.system.name", "postgresql"), attr("db.query.text", sorgu)]))
            ic_t += int(d * MS)
        ic_bitis = ic_t + int(sure_ms(1.5, 0.3) * MS)
        sunucu_sure = (ic_bitis - ic_bas) / MS
        for c in cocuklar:
            top.span(servis, surum, **c)
        top.span(servis, surum, **span(None, trace_id, sunucu, istemci, rota, 2, ic_bas, sunucu_sure,
                                       [attr("http.request.method", yontem), attr("http.route", yol_sablonu),
                                        attr("http.response.status_code", 200)]))
        top.span("magaza-web", web, **span(None, trace_id, istemci, kok, f"{yontem} {servis}", 3,
                                           t, sunucu_sure + 1.0, [attr("server.address", servis)]))
        t = ic_bitis + int(1 * MS)

    elif rota == "POST /sepet":
        servis, surum = "sepet-api", SURUMLER["sepet-api"]
        istemci, sunucu = kimlik(8), kimlik(8)
        ic_bas = t + int(1 * MS)
        d = sure_ms(1.5, 0.3)
        top.span(servis, surum, **span(None, trace_id, kimlik(8), sunucu, "HSET sepet", 3, ic_bas + int(0.5 * MS), d,
                                       [attr("db.system.name", "redis"), attr("db.operation.name", "HSET")]))
        ic_bitis = ic_bas + int((d + 2.5) * MS)
        sunucu_sure = (ic_bitis - ic_bas) / MS
        top.span(servis, surum, **span(None, trace_id, sunucu, istemci, rota, 2, ic_bas, sunucu_sure,
                                       [attr("http.request.method", yontem), attr("http.route", yol_sablonu),
                                        attr("http.response.status_code", 201), attr("sepet.urun_sayisi", rnd.randint(1, 6))]))
        top.span("magaza-web", web, **span(None, trace_id, istemci, kok, f"{yontem} {servis}", 3,
                                           t, sunucu_sure + 1.0, [attr("server.address", servis)]))
        durum = 201
        t = ic_bitis + int(1 * MS)

    else:  # POST /odeme
        servis = "odeme-api"
        surum = "1.9.0" if arizada else "1.8.1"
        istemci, sunucu, disari = kimlik(8), kimlik(8), kimlik(8)
        yontem_odeme = secim(ODEME_YONTEMLERI)
        tutar = round(rnd.uniform(49, 2500), 2)
        ic_bas = t + int(1 * MS)
        if arizada:
            d = sure_ms(1400, 0.7)
            hata_var = rnd.random() < 0.30 or d > 5000
        else:
            d = sure_ms(220, 0.4)
            hata_var = rnd.random() < 0.02
        zaman_asimi = hata_var and d > 2500
        if zaman_asimi:
            d = 5000.0
        dis_t = ic_bas + int(2 * MS)
        top.span(servis, surum, **span(None, trace_id, disari, sunucu, "POST odeme-saglayici", 3, dis_t, d,
                                       [attr("http.request.method", "POST"), attr("server.address", "odeme-saglayici.example"),
                                        attr("http.response.status_code", 504 if zaman_asimi else (502 if hata_var else 200))],
                                       hata=hata_var, mesaj="zaman aşımı" if zaman_asimi else ("hatalı cevap" if hata_var else "")))
        ic_bitis = dis_t + int((d + sure_ms(3, 0.3)) * MS)
        sunucu_sure = (ic_bitis - ic_bas) / MS
        durum = 502 if hata_var else 201
        ortak = [attr("odeme.yontemi", yontem_odeme), attr("odeme.tutar", tutar), attr("musteri.id", musteri)]
        if hata_var:
            mesaj = ("Ödeme sağlayıcısı zaman aşımı (5000 ms)" if zaman_asimi
                     else "Ödeme sağlayıcısı hatalı cevap döndü (502)")
            top.log(servis, surum, **log(ic_bitis - int(1 * MS), "ERROR", mesaj, trace_id, sunucu, ortak))
        else:
            top.log(servis, surum, **log(ic_bitis - int(1 * MS), "INFO", f"Ödeme alındı: {tutar} TL",
                                         trace_id, sunucu, ortak))
        top.span(servis, surum, **span(None, trace_id, sunucu, istemci, rota, 2, ic_bas, sunucu_sure,
                                       [attr("http.request.method", yontem), attr("http.route", yol_sablonu),
                                        attr("http.response.status_code", durum)] + ortak[:2],
                                       hata=hata_var))
        top.span("magaza-web", web, **span(None, trace_id, istemci, kok, f"{yontem} {servis}", 3,
                                           t, sunucu_sure + 1.0, [attr("server.address", servis)], hata=hata_var))
        t = ic_bitis + int(1 * MS)

    bitis = t + int(sure_ms(1, 0.3) * MS)
    toplam_ms = (bitis - bas) / MS
    kok_nitelikler = [attr("http.request.method", yontem), attr("http.route", yol_sablonu), attr("url.path", yol),
                      attr("http.response.status_code", durum), attr("musteri.id", musteri),
                      attr("musteri.ulke", ulke), attr("app.platform", platform)]
    if rnd.random() < 0.12:
        kok_nitelikler.append(attr("kampanya.kodu", rnd.choice(KAMPANYALAR)))
    top.span("magaza-web", web, **span(None, trace_id, kok, "", rota, 2, bas, toplam_ms, kok_nitelikler,
                                       hata=durum >= 500))
    seviye = "ERROR" if durum >= 500 else "INFO"
    top.log("magaza-web", web, **log(bitis, seviye, f"{yontem} {yol} {durum} {toplam_ms:.0f}ms", trace_id, kok,
                                     [attr("http.request.method", yontem), attr("url.path", yol),
                                      attr("http.response.status_code", durum), attr("musteri.id", musteri)]))
    return durum


def main():
    baslar = sorted(rnd.randint(BASLANGIC, SIMDI - 2 * NS) for _ in range(ISTEK_SAYISI))
    paket = 400
    sayac = {"istek": 0, "hata": 0, "span": 0, "log": 0}
    for i in range(0, len(baslar), paket):
        top = Toplayici()
        for bas in baslar[i:i + paket]:
            if istek_uret(top, bas) >= 500:
                sayac["hata"] += 1
            sayac["istek"] += 1
        traces, logs = top.govdeler()
        sayac["span"] += sum(len(v) for v in top.spanlar.values())
        sayac["log"] += sum(len(v) for v in top.loglar.values())
        gonder("traces", traces)
        gonder("logs", logs)
        print(f"\r  {sayac['istek']:>6}/{ISTEK_SAYISI} istek gönderildi", end="", flush=True)
    print()
    print(f"Bitti: {sayac['istek']} istek, {sayac['span']} span, {sayac['log']} log, "
          f"{sayac['hata']} hatalı istek (son {DAKIKA} dakikaya yayıldı).")


if __name__ == "__main__":
    main()
