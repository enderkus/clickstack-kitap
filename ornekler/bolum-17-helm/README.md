# Bölüm 17 — Kubernetes'e Helm ile Kurulum

ClickStack'i yerel bir Kubernetes kümesine (kind) resmi Helm şablonuyla kurar ve güvenlik açısından sıkılaştırır.

| Dosya | Ne işe yarar? |
|---|---|
| `kind.yaml` | Tek düğümlü yerel deneme kümesi. |
| `hazirla.sh` | Rastgele parolalarla `gizli-degerler.yaml` dosyasını ve `clickhouse-yonetici` Secret'ını oluşturur. |
| `degerler.yaml` | Bizim ayarlarımız: sürüm, kullanım istatistiği, saklama süresi, ClickHouse `default` parolası, Collector yetkisi. |
| `veri-gonder.yaml` | Küme içinden Collector'a bir OTLP log kaydı gönderen Job. |
| `ag-politikasi.yaml` | ClickHouse ve MongoDB'ye yalnızca ClickStack bileşenlerinin bağlanmasına izin veren NetworkPolicy'ler. |
| `operator-secret-yedekle.sh` | `helm uninstall` öncesinde ClickHouse operatörünün Secret'ını yedekler. |

`gizli-degerler.yaml`, `clickhouse-yonetici-parolasi.txt` ve `operator-secret-*.json` parola içerir. Paylaşmayın.

## Adımlar

```bash
# 1) Küme
kind create cluster --config kind.yaml

# 2) Operatörler (CRD'ler)
helm repo add clickstack https://clickhouse.github.io/ClickStack-helm-charts
helm repo update
helm install clickstack-operators clickstack/clickstack-operators --version 1.1.1 --wait

# 3) Parolalar
./hazirla.sh

# 4) ClickStack
helm install clickstack clickstack/clickstack --version 3.9.1 \
  -f degerler.yaml -f gizli-degerler.yaml --wait --timeout 15m

# 5) Arayüz: http://localhost:3000 (hesabınızı oluşturun)
kubectl port-forward svc/clickstack-app 3000:3000

# 6) Küme içinden veri gönderin (anahtar: Team Settings > API Keys)
kubectl create secret generic kitap-api-anahtari --from-literal=anahtar='<API anahtarınız>'
kubectl apply -f veri-gonder.yaml
kubectl logs job/veri-gonder

# 7) Ağ politikaları
kubectl apply -f ag-politikasi.yaml
```

## Kaldırmak

```bash
./operator-secret-yedekle.sh            # verileri koruyarak yeniden kuracaksanız ŞART
helm uninstall clickstack
# Yeniden kurarken: kubectl apply -f operator-secret-clickstack-clickhouse-clickhouse.json && helm install ...
helm uninstall clickstack-operators
kind delete cluster --name clickstack   # bütün kümeyi ve verileri siler
```

## Test edilen sürümler

kind 0.33.0 (Kubernetes 1.37.0), kubectl 1.38.0, Helm 4.3.3, `clickstack-operators` 1.1.1,
`clickstack` 3.9.1 (ClickStack 2.49.0 imajlarıyla), ClickHouse 26.8.64.6, MongoDB 5.0.32, curl 8.24.0.
